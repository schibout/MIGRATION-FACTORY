"""Extraction > Grosses tables (migration 155).

Tables SAP volumineuses extraites en tranches paralleles par l'extracteur
pyrfc_app (POST /extract/parallel : une connexion SAP par tranche), et selection
des champs extraits d'une table (public.extraction_champs, lue par l'extracteur
pour TOUTE extraction de la table).

  GET    /api/v1/extraction/grosses-tables                  tables, decoupage, dernier job et ses tranches
  PUT    /api/v1/extraction/grosses-tables/<t>              {champ_decoupage, bornes, workers, description} (creation ou modification)
  DELETE /api/v1/extraction/grosses-tables/<t>              retire la table de l'ecran (selection de champs conservee)
  GET    /api/v1/extraction/grosses-tables/<t>/bornes?champ=X&n=16  bornes proposees (quantiles de raw_data)
  GET    /api/v1/extraction/grosses-tables/<t>/champs       champs DDIC, cle, selection, remplissage actuel
  PUT    /api/v1/extraction/grosses-tables/<t>/champs       {champs: [...]} ; {champs: null} = retour a table_config
  POST   /api/v1/extraction/grosses-tables/<t>/lancer       {workers, rechargement_complet, tranches}
Arret et logs : routes existantes /api/v1/extraction/stop/<id> et /logs/<id>.
"""
import json
import re

import requests
from flask import Blueprint, jsonify, request
from flask_jwt_extended import get_jwt_identity, jwt_required
from sqlalchemy import text

from models import db
from services.extraction_service import SAP_API_URL

grosses_tables_blueprint = Blueprint('grosses_tables', __name__)

_NOM = re.compile(r'^[A-Z0-9_/]{1,30}$')


def _table(t):
    t = (t or '').strip().upper()
    if not _NOM.match(t):
        raise ValueError(f'Nom de table SAP invalide : {t!r}')
    return t


def _ddic(t):
    """Champs du dictionnaire SAP (sap_table_fields), dans l'ordre de la table."""
    return db.session.execute(text(
        'SELECT upper(field_name) AS champ, key_flag AS cle, field_text AS libelle, abap_type, length '
        'FROM public.sap_table_fields WHERE upper(table_name) = :t ORDER BY position'), {'t': t}).mappings().all()


def _bornes(valeurs):
    bornes = sorted({str(v).strip() for v in (valeurs or []) if str(v).strip()})
    if not bornes or len(bornes) > 200 or any("'" in b or len(b) > 40 for b in bornes):
        raise ValueError('Bornes : 1 à 200 valeurs, sans apostrophe')
    return bornes


@grosses_tables_blueprint.route('', methods=['GET'])
@jwt_required()
def lister():
    tables = db.session.execute(text(
        'SELECT g.table_name, g.champ_decoupage, g.bornes, g.workers, g.description, g.modifie_le, '
        'g.modifie_par, c.champs, (SELECT count(*) FROM public.sap_table_fields f '
        '  WHERE upper(f.table_name) = g.table_name) AS champs_ddic, '
        # reltuples = -1 tant que la table n'a jamais ete analysee
        "GREATEST((SELECT reltuples::bigint FROM pg_class WHERE oid = to_regclass('raw_data.' || lower(g.table_name))), 0) "
        '  AS lignes_estimees '
        'FROM public.extraction_grosse_table g '
        'LEFT JOIN public.extraction_champs c USING (table_name) ORDER BY g.table_name')).mappings().all()
    jobs = db.session.execute(text(
        "SELECT DISTINCT ON (t) t, h.job_id, h.status, h.started_at, h.completed_at, h.rows_extracted, "
        'h.duration_seconds, h.error_message, h.user_id '
        'FROM public.extraction_history h CROSS JOIN LATERAL jsonb_array_elements_text(h.tables) t '
        "WHERE h.extraction_mode = 'parallele' ORDER BY t, h.started_at DESC")).mappings().all()
    jobs = {j['t']: dict(j) for j in jobs}
    ids = [j['job_id'] for j in jobs.values()]
    tranches = db.session.execute(text(
        "SELECT job_id, table_name, (batch_info->>'tranche')::int AS tranche, batch_info->>'condition' AS condition, "
        'status, rows_extracted, start_time, end_time, error_message '
        "FROM public.extraction_details WHERE job_id = ANY(:ids) AND batch_info ? 'tranche' "
        'ORDER BY job_id, tranche'), {'ids': ids}).mappings().all() if ids else []
    par_job = {}
    for tr in tranches:
        par_job.setdefault(tr['job_id'], []).append({k: v for k, v in tr.items() if k != 'job_id'})
    out = []
    for t in tables:
        job = jobs.get(t['table_name'])
        if job:
            job.pop('t')
            job['tranches'] = par_job.get(job['job_id'], [])
        out.append({**t, 'nb_tranches': len(t['bornes']) + 1, 'dernier_job': job})
    return jsonify(out)


@grosses_tables_blueprint.route('/<t>', methods=['PUT'])
@jwt_required()
def enregistrer(t):
    data = request.get_json(silent=True) or {}
    try:
        t = _table(t)
        champ = (data.get('champ_decoupage') or '').strip().upper()
        if champ not in {f['champ'] for f in _ddic(t)}:
            raise ValueError(f'{champ or "Champ de découpage"} absent du dictionnaire SAP de {t} '
                             '(charger ses métadonnées d\'abord)')
        bornes = _bornes(data.get('bornes'))
        workers = int(data.get('workers') or 4)
        if not 1 <= workers <= 16:
            raise ValueError('Connexions parallèles : 1 à 16')
    except (TypeError, ValueError) as e:
        return jsonify({'error': str(e)}), 400
    db.session.execute(text(
        'INSERT INTO public.extraction_grosse_table AS g '
        '(table_name, champ_decoupage, bornes, workers, description, modifie_par) '
        'VALUES (:t, :c, :b, :w, :d, :u) ON CONFLICT (table_name) DO UPDATE SET '
        'champ_decoupage = EXCLUDED.champ_decoupage, bornes = EXCLUDED.bornes, workers = EXCLUDED.workers, '
        'description = COALESCE(EXCLUDED.description, g.description), modifie_le = now(), '
        'modifie_par = EXCLUDED.modifie_par'),
        {'t': t, 'c': champ, 'b': bornes, 'w': workers, 'd': data.get('description') or None,
         'u': str(get_jwt_identity() or '')})
    db.session.commit()
    return jsonify({'table_name': t, 'champ_decoupage': champ, 'bornes': bornes, 'workers': workers})


@grosses_tables_blueprint.route('/<t>', methods=['DELETE'])
@jwt_required()
def retirer(t):
    try:
        t = _table(t)
    except ValueError as e:
        return jsonify({'error': str(e)}), 400
    db.session.execute(text('DELETE FROM public.extraction_grosse_table WHERE table_name = :t'), {'t': t})
    db.session.commit()
    return '', 204


@grosses_tables_blueprint.route('/<t>/bornes', methods=['GET'])
@jwt_required()
def proposer_bornes(t):
    """n-1 quantiles des valeurs deja chargees : n tranches de volume voisin."""
    try:
        t = _table(t)
        champ = (request.args.get('champ') or '').strip().upper()
        if champ not in {f['champ'] for f in _ddic(t)}:
            raise ValueError(f'{champ} absent du dictionnaire SAP de {t}')
        n = min(max(int(request.args.get('n', 16)), 2), 64)
    except (TypeError, ValueError) as e:
        return jsonify({'error': str(e)}), 400
    existe = db.session.execute(text(
        "SELECT 1 FROM information_schema.columns WHERE table_schema = 'raw_data' "
        'AND table_name = lower(:t) AND column_name = lower(:c)'), {'t': t, 'c': champ}).first()
    if not existe:
        return jsonify({'bornes': [], 'info': f'raw_data.{t.lower()} ne contient pas encore {champ}'})
    db.session.execute(text("SET LOCAL statement_timeout = '60s'"))
    bornes = db.session.execute(text(
        f'SELECT percentile_disc(ARRAY(SELECT g::float / :n FROM generate_series(1, :n - 1) g)) '
        f'WITHIN GROUP (ORDER BY "{champ.lower()}")::text[] FROM raw_data."{t.lower()}" '
        f'WHERE NULLIF(trim("{champ.lower()}"), \'\') IS NOT NULL'), {'n': n}).scalar() or []
    db.session.commit()
    return jsonify({'bornes': sorted(set(bornes)),
                    'info': None if bornes else f'raw_data.{t.lower()} est vide : saisir les bornes'})


@grosses_tables_blueprint.route('/<t>/champs', methods=['GET'])
@jwt_required()
def champs(t):
    try:
        t = _table(t)
    except ValueError as e:
        return jsonify({'error': str(e)}), 400
    selection = db.session.execute(text(
        'SELECT champs, modifie_le, modifie_par FROM public.extraction_champs WHERE table_name = :t'),
        {'t': t}).mappings().first()
    # Remplissage d'apres les statistiques PostgreSQL (ANALYZE) : instantane, approche.
    stats = {r[0]: r[1] for r in db.session.execute(text(
        "SELECT upper(attname), 1 - null_frac FROM pg_stats WHERE schemaname = 'raw_data' "
        'AND tablename = lower(:t)'), {'t': t})}
    choisis = set(selection['champs']) if selection else None
    return jsonify({
        'table_name': t,
        'selection_personnalisee': selection is not None,
        'modifie_le': selection['modifie_le'].isoformat() if selection else None,
        'modifie_par': selection['modifie_par'] if selection else None,
        'champs': [{**f, 'selectionne': f['cle'] or choisis is None or f['champ'] in choisis,
                    'remplissage': float(stats[f['champ']]) if f['champ'] in stats else None}
                   for f in _ddic(t)],
    })


@grosses_tables_blueprint.route('/<t>/champs', methods=['PUT'])
@jwt_required()
def enregistrer_champs(t):
    data = request.get_json(silent=True) or {}
    try:
        t = _table(t)
        ddic = _ddic(t)
        if not ddic:
            raise ValueError(f'{t} absente du dictionnaire SAP : charger ses métadonnées d\'abord')
        if data.get('champs') is None:
            db.session.execute(text('DELETE FROM public.extraction_champs WHERE table_name = :t'), {'t': t})
            db.session.commit()
            return jsonify({'table_name': t, 'champs': None})
        demandes = {str(c).strip().upper() for c in data['champs']}
        inconnus = demandes - {f['champ'] for f in ddic}
        if inconnus:
            raise ValueError(f'Champs absents du dictionnaire SAP de {t} : {", ".join(sorted(inconnus))}')
    except (TypeError, ValueError) as e:
        return jsonify({'error': str(e)}), 400
    # Cle toujours extraite (fusion des lots de champs et upsert par cle), ordre DDIC
    retenus = [f['champ'] for f in ddic if f['cle'] or f['champ'] in demandes]
    db.session.execute(text(
        'INSERT INTO public.extraction_champs (table_name, champs, modifie_par) VALUES (:t, :c, :u) '
        'ON CONFLICT (table_name) DO UPDATE SET champs = EXCLUDED.champs, modifie_le = now(), '
        'modifie_par = EXCLUDED.modifie_par'),
        {'t': t, 'c': retenus, 'u': str(get_jwt_identity() or '')})
    db.session.commit()
    return jsonify({'table_name': t, 'champs': retenus})


@grosses_tables_blueprint.route('/<t>/lancer', methods=['POST'])
@jwt_required()
def lancer(t):
    data = request.get_json(silent=True) or {}
    try:
        t = _table(t)
        bornes = db.session.execute(text(
            'SELECT bornes FROM public.extraction_grosse_table WHERE table_name = :t'), {'t': t}).scalar()
        if bornes is None:
            raise ValueError(f'{t} n\'est pas déclarée dans les grosses tables')
        payload = {'table': t, 'user_id': str(get_jwt_identity() or 'grosses-tables'),
                   'rechargement_complet': bool(data.get('rechargement_complet', True))}
        if data.get('workers'):
            payload['workers'] = int(data['workers'])
            if not 1 <= payload['workers'] <= 16:
                raise ValueError('Connexions parallèles : 1 à 16')
        if data.get('tranches'):
            payload['tranches'] = sorted({int(n) for n in data['tranches']})
            if payload['tranches'][0] < 1 or payload['tranches'][-1] > len(bornes) + 1:
                raise ValueError(f'Tranches : 1 à {len(bornes) + 1}')
    except (TypeError, ValueError) as e:
        return jsonify({'error': str(e)}), 400
    db.session.commit()
    try:
        resp = requests.post(f'{SAP_API_URL}/extract/parallel', json=payload, timeout=30)
    except requests.RequestException as e:
        return jsonify({'error': f"Conteneur d'extraction SAP injoignable : {e}"}), 502
    try:
        corps = resp.json()
    except ValueError:
        corps = {'error': resp.text[:500]}
    if not resp.ok:
        # FastAPI : {"detail": "..."} ; 409 = extraction de la table deja en cours
        detail = corps.get('detail') or corps.get('error') or resp.reason
        if not isinstance(detail, str):  # 422 FastAPI : liste d'erreurs de validation
            detail = json.dumps(detail, ensure_ascii=False)[:500]
        return jsonify({'error': detail}), resp.status_code
    return jsonify(corps), 202
