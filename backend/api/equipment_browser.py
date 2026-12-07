"""Ecran Maintenance > Equipements (/maintenance/equipment) : liste filtrable des
equipements SAP (raw_data.equi, segment courant de equz, description eqkt F > N >
autre), enrichie de la structure IH02 (clean_data.maintenance_object), de l'article
(equi.matnr) et du type de construction (equz.submt) lus dans clean_data.article_sap,
des statuts systeme actifs (jest + tj02t), du poste de travail (ILOA-PPSID) et du
poste responsable (EQUZ-GEWRK), libelles crhd / crtx.
La fiche, la creation, la modification et la suppression restent dans
api/maintenance_hierarchy.py (/maintenance/equipment...).

  GET /api/v1/maintenance/equipment-browser                 liste paginee
  GET /api/v1/maintenance/equipment-browser/facettes        compteurs par valeur
                                                             (chaque facette ignore son filtre)
  GET /api/v1/maintenance/equipment-browser/export.xlsx     selection filtree
  GET /api/v1/maintenance/equipment-browser/<equnr>/structure  chemin dans l'arbre + fils
  PUT /api/v1/maintenance/equipment-browser/<equnr>/numero-serie  saisie (maintenance_object)
  PUT /api/v1/maintenance/equipment-browser/<equnr>/article       saisie (maintenance_object)
  POST /api/v1/maintenance/equipment-browser/import-liens       fichier Excel equipement / article / serie
  GET /api/v1/maintenance/equipment-browser/centres-couts       postes techniques et equipements actifs
                                                             avec centre de couts (search, sans_cc=1)
  GET /api/v1/maintenance/equipment-browser/centres-couts.xlsx  meme selection, pour le controle de gestion

Filtres : search, une cle par facette (valeurs separees par des virgules, VIDE =
valeur absente), anomalie (cle d'ANOMALIES ou 'toutes').
"""
from itertools import islice

from flask import Blueprint, jsonify, request
from flask_jwt_extended import jwt_required
from sqlalchemy import text

from models import db

equipment_browser_blueprint = Blueprint('equipment_browser', __name__)


@equipment_browser_blueprint.before_request
def _sans_jit():
    # La jointure sur ltrim(mara.matnr) gonfle le cout estime (~150 M) : PostgreSQL
    # declenche alors la compilation JIT, 4,5 s par requete pour 1 s d'execution.
    db.session.execute(text('SET LOCAL jit = off'))

VIDE = '__vide__'
MAX_LIGNES_IMPORT = 50000

# MATERIALIZED : sans lui PostgreSQL deplie les CTE dans la requete et choisit des
# boucles imbriquees sur les tables SAP (liste 15 s, facettes 105 s).
BASE = """
WITH z AS MATERIALIZED (
    SELECT DISTINCT ON (equnr) equnr, NULLIF(TRIM(iwerk), '') AS iwerk, NULLIF(TRIM(gewrk), '') AS gewrk,
           NULLIF(LTRIM(TRIM(submt), '0'), '') AS construction, iloan
      FROM raw_data.equz WHERE mandt = '700'
     ORDER BY equnr, datbi DESC
), d AS MATERIALIZED (
    SELECT DISTINCT ON (equnr) equnr, TRIM(eqktx) AS eqktx, spras
      FROM raw_data.eqkt WHERE mandt = '700'
     ORDER BY equnr, CASE spras WHEN 'F' THEN 1 WHEN 'N' THEN 2 ELSE 3 END
), st AS MATERIALIZED (
    -- jest porte les statuts de TOUS les objets SAP (4,1 M lignes) : partir des equipements
    SELECT q.objnr, array_agg(j.stat ORDER BY j.stat) AS statuts
      FROM raw_data.equi q
      JOIN raw_data.jest j ON j.mandt = q.mandt AND j.objnr = q.objnr
     WHERE q.mandt = '700' AND j.stat LIKE 'I%' AND (j.inact IS NULL OR j.inact = '')
     GROUP BY q.objnr
), mo AS MATERIALIZED (
    SELECT e.sap_key, e.id AS mo_id, e.attributes->>'sernr' AS mo_sernr, e.attributes->>'matnr' AS mo_matnr,
           p.object_type AS parent_type, p.code AS parent_code,
           p.designation AS parent_designation
      FROM clean_data.maintenance_object e
      LEFT JOIN clean_data.maintenance_object p ON p.id = e.parent_id
     WHERE e.object_type = 'EQUIPMENT' AND e.is_active
), refs AS MATERIALIZED (
    -- Numeros d'article portes par les equipements (n° article + type de construction)
    SELECT NULLIF(LTRIM(TRIM(matnr), '0'), '') AS k FROM raw_data.equi
     WHERE mandt = '700' AND NULLIF(TRIM(matnr), '') IS NOT NULL
    UNION
    SELECT NULLIF(LTRIM(TRIM(mo_matnr), '0'), '') FROM mo WHERE NULLIF(TRIM(mo_matnr), '') IS NOT NULL
    UNION
    SELECT construction FROM z WHERE construction IS NOT NULL
), ref AS MATERIALIZED (
    -- Recherche elargie aux articles hors perimetre (supprimes, etc.) : designation
    -- SAP + statut expliquant pourquoi l'article n'est pas dans article_sap.
    SELECT DISTINCT ON (r.k) r.k,
           COALESCE(a."Description article", NULLIF(TRIM(mk.maktx), '')) AS description,
           COALESCE(a."Catégorie article", NULLIF(TRIM(m.mtart), '')) AS categorie,
           CASE WHEN a."N° article" IS NOT NULL THEN 'CATALOGUE'
                WHEN m.matnr IS NULL THEN 'INEXISTANT'
                WHEN COALESCE(m.lvorm, '') <> '' THEN 'SUPPRIME'
                WHEN EXISTS (SELECT 1 FROM raw_data.marc c WHERE c.mandt = '700' AND c.matnr = m.matnr
                                AND c.werks IN ('9200', '9000') AND COALESCE(c.lvorm, '') <> '')
                  OR (EXISTS (SELECT 1 FROM raw_data.marc c WHERE c.mandt = '700' AND c.matnr = m.matnr)
                      AND NOT EXISTS (SELECT 1 FROM raw_data.marc c WHERE c.mandt = '700' AND c.matnr = m.matnr
                                         AND COALESCE(c.lvorm, '') = ''))
                  THEN 'SUPPRIME_DIVISION'
                ELSE 'HORS_PERIMETRE' END AS statut,
           mp.part_no IS NOT NULL AS master_part
      FROM refs r
      -- Reference IFS des articles (extraction Master Part prod), comme Structure IFS et Finance
      LEFT JOIN (SELECT DISTINCT part_no FROM raw_data.mater_part_prod) mp ON mp.part_no = r.k
      LEFT JOIN clean_data.article_sap a ON a."N° article" = r.k
      -- egalite simple (jointure par hachage) : un IN (k, lpad(k)) faisait 10 s
      LEFT JOIN raw_data.mara m ON m.mandt = '700' AND ltrim(m.matnr, '0') = r.k
      LEFT JOIN raw_data.makt mk ON mk.mandt = '700' AND mk.matnr = m.matnr AND mk.spras = 'F'
     ORDER BY r.k, mk.maktx NULLS LAST
), base0 AS MATERIALIZED (
    SELECT e.equnr AS id,
           LTRIM(e.equnr, '0') AS numero,
           COALESCE(d.eqktx, 'Équipement ' || LTRIM(e.equnr, '0')) AS description,
           d.spras AS langue_description,
           NULLIF(TRIM(e.eqtyp), '') AS categorie,
           NULLIF(TRIM(e.eqart), '') AS type_objet,
           NULLIF(LTRIM(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '0'), '') AS article,
           -- N° article : saisie de l'ecran (maintenance_object.attributes.matnr), sinon SAP
           ra.description AS article_description,
           ra.categorie AS article_categorie,
           ra.statut AS article_statut,
           z.construction,
           rc.description AS construction_description,
           rc.categorie AS construction_categorie,
           rc.statut AS construction_statut,
           COALESCE(ra.statut, rc.statut, 'AUCUN') AS statut_article,
           -- Article affiche : n° article s'il est renseigne, sinon type de construction
           COALESCE(NULLIF(LTRIM(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '0'), ''), z.construction) AS article_lie,
           CASE WHEN NULLIF(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '') IS NOT NULL THEN ra.description ELSE rc.description END AS article_lie_description,
           CASE WHEN NULLIF(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '') IS NOT NULL THEN ra.statut ELSE rc.statut END AS article_lie_statut,
           CASE WHEN NULLIF(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '') IS NOT NULL THEN ra.master_part ELSE rc.master_part END AS article_lie_master_part,
           CASE WHEN NULLIF(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '') IS NOT NULL THEN 'ARTICLE'
                WHEN z.construction IS NOT NULL THEN 'ARTICLE'
                ELSE 'AUCUN' END AS lien_article,
           NULLIF(TRIM(e.herst), '') AS fabricant,
           NULLIF(TRIM(e.typbz), '') AS modele,
           -- N° de serie saisi dans l'ecran (maintenance_object.attributes.sernr), sinon SAP
           CASE WHEN mo.mo_sernr IS NOT NULL THEN NULLIF(TRIM(mo.mo_sernr), '')
                ELSE NULLIF(TRIM(e.sernr), '') END AS numero_serie,
           mo.sap_key IS NOT NULL AS serie_modifiable,
           'I0076' = ANY(COALESCE(st.statuts, '{}')) AS tsup,
           NULLIF(TRIM(e.invnr), '') AS numero_inventaire,
           z.iwerk AS division,
           w.name1 AS division_description,
           -- Poste de travail = ILOA-PPSID ; poste responsable = EQUZ-GEWRK (cf. IH02 work_center / resp_work_center)
           c.arbpl AS poste_travail,
           ct.ktext AS poste_travail_description,
           cr.arbpl AS poste_responsable,
           crt.ktext AS poste_responsable_description,
           NULLIF(TRIM(lo.eqfnr), '') AS zone_tri,
           COALESCE(st.statuts, '{}') AS statuts,
           CASE WHEN mo.sap_key IS NULL THEN 'HORS_STRUCTURE'
                WHEN mo.parent_type IS NULL THEN 'SANS_PARENT'
                ELSE mo.parent_type END AS position,
           mo.parent_code, mo.parent_designation
      FROM raw_data.equi e
      LEFT JOIN z ON z.equnr = e.equnr
      LEFT JOIN d ON d.equnr = e.equnr
      LEFT JOIN st ON st.objnr = e.objnr
      LEFT JOIN mo ON mo.sap_key = e.equnr
      LEFT JOIN ref ra ON ra.k = NULLIF(LTRIM(TRIM(COALESCE(mo.mo_matnr, e.matnr)), '0'), '')
      LEFT JOIN ref rc ON rc.k = z.construction
      LEFT JOIN raw_data.t001w w ON w.mandt = '700' AND w.werks = z.iwerk
      -- Zone de tri (onglet Localisation de IE03) : ILOA-EQFNR
      LEFT JOIN raw_data.iloa lo ON lo.mandt = '700' AND lo.iloan = z.iloan
      LEFT JOIN raw_data.crhd c ON c.mandt = '700' AND c.objty = 'A' AND c.objid = NULLIF(TRIM(lo.ppsid), '')
      LEFT JOIN raw_data.crtx ct ON ct.mandt = '700' AND ct.objty = 'A' AND ct.objid = NULLIF(TRIM(lo.ppsid), '') AND ct.spras = 'F'
      LEFT JOIN raw_data.crhd cr ON cr.mandt = '700' AND cr.objty = 'A' AND cr.objid = z.gewrk
      LEFT JOIN raw_data.crtx crt ON crt.mandt = '700' AND crt.objty = 'A' AND crt.objid = z.gewrk AND crt.spras = 'F'
     WHERE e.mandt = '700'
), base AS (
    -- Incoherences de l'article exporte vers IFS (n° article, sinon type de construction) :
    -- la valeur saisie ou importee est conservee, le commentaire la signale.
    SELECT b.*, 'Article ' || b.article_lie || ' : ' || NULLIF(concat_ws(', ',
               CASE b.article_lie_statut
                    WHEN 'INEXISTANT' THEN 'inexistant dans SAP'
                    WHEN 'SUPPRIME' THEN 'supprimé dans SAP'
                    WHEN 'SUPPRIME_DIVISION' THEN 'supprimé en division'
                    WHEN 'HORS_PERIMETRE' THEN 'hors périmètre' END,
               CASE WHEN NOT b.article_lie_master_part THEN 'absent de Master Part (prod IFS)' END), '') AS commentaire
      FROM base0 b
)
"""

POSITIONS = {
    'FUNC_LOC': 'Sous un poste technique',
    'EQUIPMENT': 'Sous un équipement',
    'SANS_PARENT': 'Sans parent',
    'HORS_STRUCTURE': 'Hors structure IH02',
}
# Statut de l'article lie (n° article, a defaut type de construction)
STATUTS_ARTICLE = {
    'CATALOGUE': 'Au catalogue',
    'SUPPRIME': 'Supprimé dans SAP',
    'SUPPRIME_DIVISION': 'Supprimé en division',
    'HORS_PERIMETRE': 'Hors périmètre',
    'INEXISTANT': 'Inexistant dans SAP',
    'AUCUN': 'Sans article',
}
LIENS = {
    'ARTICLE': 'Article / type de construction',
    'AUCUN': 'Sans lien article',
}

# cle -> (colonne, expression du libelle ou None, titre). 'statut' est un tableau.
FACETTES = {
    'position': ('position', None, 'Position dans la structure'),
    'categorie': ('categorie', None, "Catégorie d'équipement"),
    'division': ('division', 'division_description', 'Division'),
    'poste_travail': ('poste_travail', 'poste_travail_description', 'Poste de travail'),
    'poste_responsable': ('poste_responsable', 'poste_responsable_description', 'Poste responsable'),
    'statut': ('statuts', None, 'Statut SAP'),
    'type_objet': ('type_objet', None, "Type d'objet"),
    'lien_article': ('lien_article', None, 'Article'),
    'statut_article': ('statut_article', None, "Statut de l'article"),
}

ANOMALIES = {
    'sans_parent': ('Sans parent dans la structure', "position = 'SANS_PARENT'"),
    'hors_structure': ('Hors structure IH02', "position = 'HORS_STRUCTURE'"),
    'sans_article': ('Sans article ni type de construction', "lien_article = 'AUCUN'"),
    'article_inconnu': ('Article hors catalogue (supprimé, inexistant…)',
                        "(article IS NOT NULL AND article_statut <> 'CATALOGUE') "
                        "OR (construction IS NOT NULL AND construction_statut <> 'CATALOGUE')"),
    'absent_master_part': ('Article absent de Master Part (prod IFS)',
                           'article_lie IS NOT NULL AND NOT article_lie_master_part'),
    'sans_description_fr': ('Sans description FR', "langue_description IS DISTINCT FROM 'F'"),
    'inactif': ('Inactif ou marqué pour suppression', "statuts && ARRAY['I0320', 'I0076']::varchar[]"),
}

# TSUP (temoin de suppression) et sans parent toujours en fin de liste (demande du 2026-10-15)
EN_FIN = "(CASE WHEN tsup THEN 2 WHEN position = 'SANS_PARENT' THEN 1 ELSE 0 END)"

COLONNES = ['numero', 'description', 'article_lie', 'article', 'construction', 'categorie', 'type_objet',
            'position', 'parent_code', 'division', 'poste_travail', 'poste_responsable', 'zone_tri', 'fabricant', 'modele',
            'numero_serie', 'numero_inventaire', 'commentaire']


def _statut_libelles():
    return {r[0]: f'{r[1]} — {r[2]}' for r in db.session.execute(text(
        "SELECT istat, txt04, txt30 FROM raw_data.tj02t WHERE spras = 'F' AND istat LIKE 'I%'"))}


def _filtres(sauf=None):
    where, params = [], {}
    search = (request.args.get('search') or '').strip()
    if search:
        where.append('(numero ILIKE :s OR description ILIKE :s OR article ILIKE :s '
                     'OR construction ILIKE :s OR modele ILIKE :s OR numero_serie ILIKE :s '
                     'OR numero_inventaire ILIKE :s OR parent_code ILIKE :s OR zone_tri ILIKE :s '
                     'OR poste_travail ILIKE :s OR poste_responsable ILIKE :s)')
        params['s'] = f'%{search}%'
    for cle, (col, _, _) in FACETTES.items():
        brut = request.args.get(cle)
        if cle == sauf or not brut:
            continue
        valeurs = [v for v in brut.split(',') if v]
        autres = [v for v in valeurs if v != VIDE]
        conds = []
        if cle == 'statut':
            if VIDE in valeurs:
                conds.append('cardinality(statuts) = 0')
            if autres:
                conds.append('statuts && CAST(:f_statut AS varchar[])')
                params['f_statut'] = autres
        else:
            if VIDE in valeurs:
                conds.append(f'{col} IS NULL')
            if autres:
                conds.append(f'{col} = ANY(:f_{cle})')
                params[f'f_{cle}'] = autres
        where.append('(' + ' OR '.join(conds) + ')')
    anomalie = request.args.get('anomalie')
    if anomalie == 'toutes':
        where.append('(' + ' OR '.join(f'({sql})' for _, sql in ANOMALIES.values()) + ')')
    elif anomalie in ANOMALIES:
        where.append(f'({ANOMALIES[anomalie][1]})')
    return ('WHERE ' + ' AND '.join(where)) if where else '', params


def _ligne(r, libelles):
    d = dict(r)
    d['statuts'] = [{'code': s, 'libelle': libelles.get(s, s)} for s in (d['statuts'] or [])]
    return d


def _flags():
    return ', '.join(f'({sql}) IS TRUE AS {k}' for k, (_, sql) in ANOMALIES.items())


@equipment_browser_blueprint.route('', methods=['GET'])
@jwt_required()
def liste():
    page = max(int(request.args.get('page', 1)), 1)
    page_size = min(max(int(request.args.get('page_size', 50)), 1), 500)
    clause, params = _filtres()
    tri = request.args.get('sort') if request.args.get('sort') in COLONNES else 'numero'
    sens = 'DESC' if request.args.get('dir') == 'desc' else 'ASC'
    # Numeros (equipement, article) : tri numerique quand la valeur est un nombre
    ordre = (f"(CASE WHEN {tri} ~ '^[0-9]+$' THEN lpad({tri}, 18, '0') ELSE {tri} END)"
             if tri in ('numero', 'article_lie', 'article', 'construction') else tri)
    # Total et page en une passe (la base coute ~1 s a calculer)
    rows = db.session.execute(text(
        f'{BASE} SELECT *, {_flags()}, count(*) OVER () AS total_lignes FROM base {clause} '
        f'ORDER BY {EN_FIN}, {ordre} {sens} NULLS LAST, id LIMIT :limit OFFSET :offset'),
        {**params, 'limit': page_size, 'offset': (page - 1) * page_size}).mappings().all()
    total = rows[0]['total_lignes'] if rows else db.session.execute(
        text(f'{BASE} SELECT count(*) FROM base {clause}'), params).scalar()
    libelles = _statut_libelles()
    out = []
    for r in rows:
        d = _ligne(r, libelles)
        d.pop('total_lignes', None)
        d['anomalies'] = [k for k in ANOMALIES if d.pop(k, False)]
        out.append(d)
    return jsonify({'rows': out, 'total': total})


@equipment_browser_blueprint.route('/facettes', methods=['GET'])
@jwt_required()
def facettes():
    libelles = _statut_libelles()
    # Une requete par facette sur la meme base : calculee une fois (table temporaire de la transaction)
    db.session.execute(text(f'CREATE TEMP TABLE base_tmp ON COMMIT DROP AS {BASE} SELECT * FROM base'))
    resultat = {}
    for cle, (col, lib, titre) in FACETTES.items():
        clause, params = _filtres(sauf=cle)
        if cle == 'statut':
            sql = ('SELECT s AS code, count(*) AS nb FROM base_tmp '
                   f'LEFT JOIN LATERAL unnest(statuts) s ON TRUE {clause} GROUP BY 1 ORDER BY 2 DESC')
        else:
            sql = (f'SELECT {col} AS code, {f"max({lib})" if lib else "NULL"} AS libelle, '
                   f'count(*) AS nb FROM base_tmp {clause} GROUP BY 1 ORDER BY 3 DESC')
        valeurs = []
        for r in db.session.execute(text(sql), params).mappings():
            code = r['code']
            libelle = (libelles.get(code) if cle == 'statut'
                       else POSITIONS.get(code) if cle == 'position'
                       else LIENS.get(code) if cle == 'lien_article'
                       else STATUTS_ARTICLE.get(code) if cle == 'statut_article'
                       else r.get('libelle'))
            valeurs.append({'code': code if code is not None else VIDE, 'libelle': libelle, 'nb': r['nb']})
        resultat[cle] = {'titre': titre, 'valeurs': valeurs}
    clause, params = _filtres()
    compteurs = db.session.execute(text(
        'SELECT count(*) AS total, '
        + ', '.join(f'count(*) FILTER (WHERE {sql}) AS {k}' for k, (_, sql) in ANOMALIES.items())
        + ', count(*) FILTER (WHERE ' + ' OR '.join(f'({s})' for _, s in ANOMALIES.values()) + ') AS toutes '
        f'FROM base_tmp {clause}'), params).mappings().one()
    total_general = db.session.execute(text('SELECT count(*) FROM base_tmp')).scalar()
    db.session.commit()
    return jsonify({
        'facettes': resultat,
        'total': compteurs['total'],
        'total_general': total_general,
        'anomalies': [{'cle': k, 'libelle': lib, 'nb': compteurs[k]} for k, (lib, _) in ANOMALIES.items()],
        'anomalies_total': compteurs['toutes'],
    })


@equipment_browser_blueprint.route('/export.xlsx', methods=['GET'])
@jwt_required()
def export_excel():
    from openpyxl import Workbook

    from api.finance import _envoyer, _feuille_tableau

    clause, params = _filtres()
    rows = db.session.execute(text(
        f"{BASE} SELECT *, {_flags()} FROM base {clause} "
        f"ORDER BY {EN_FIN}, lpad(numero, 18, '0')"), params).mappings().all()
    db.session.commit()
    libelles = _statut_libelles()
    entetes = [('numero', 'N° équipement'), ('description', 'Description'),
               ('article_lie', 'Article (n° article, sinon type de construction)'),
               ('article', 'N° article'), ('article_description', 'Désignation article'),
               ('article_categorie', 'Catégorie article'), ('article_statut', 'Statut article'),
               ('construction', 'Type de construction'), ('construction_description', 'Désignation type de construction'),
               ('construction_categorie', 'Catégorie type de construction'),
               ('construction_statut', 'Statut type de construction'),
               ('categorie', "Catégorie d'équipement"), ('type_objet', "Type d'objet"),
               ('position', 'Position dans la structure'), ('parent_code', 'Parent'),
               ('parent_designation', 'Désignation parent'), ('division', 'Division'),
               ('poste_travail', 'Poste de travail'), ('poste_travail_description', 'Libellé poste de travail'),
               ('poste_responsable', 'Poste responsable'),
               ('poste_responsable_description', 'Libellé poste responsable'),
               ('zone_tri', 'Zone de tri'),
               ('statuts', 'Statuts SAP'), ('fabricant', 'Fabricant'), ('modele', 'Modèle'),
               ('numero_serie', 'N° de série'), ('numero_inventaire', "N° d'inventaire"),
               ('anomalies', 'Anomalies'), ('commentaire', 'Commentaire')]
    lignes = []
    for r in rows:
        d = dict(r)
        d['position'] = POSITIONS.get(d['position'], d['position'])
        for c in ('article_statut', 'construction_statut'):
            d[c] = STATUTS_ARTICLE.get(d[c], d[c])
        d['statuts'] = ', '.join(libelles.get(s, s) for s in d['statuts'] or [])
        d['anomalies'] = ', '.join(lib for k, (lib, _) in ANOMALIES.items() if d[k])
        lignes.append([d[c] for c, _ in entetes])
    wb = Workbook()
    _feuille_tableau(wb.active, 'Equipements', entetes, lignes, set())
    return _envoyer(wb, 'equipements')


@equipment_browser_blueprint.route('/<equnr>/structure', methods=['GET'])
@jwt_required()
def structure(equnr):
    """Ligne de la liste + chemin depuis la racine + fils directs dans IH02."""
    cle = equnr.zfill(18) if equnr.isdigit() else equnr
    r = db.session.execute(text(f'{BASE} SELECT *, {_flags()} FROM base WHERE id = :id'),
                           {'id': cle}).mappings().first()
    if not r:
        return jsonify({'error': 'Équipement introuvable'}), 404
    ligne = _ligne(r, _statut_libelles())
    ligne['anomalies'] = [k for k in ANOMALIES if ligne.pop(k, False)]
    chemin = db.session.execute(text("""
        WITH RECURSIVE up AS (
            SELECT id, parent_id, object_type, code, designation, 0 AS niveau
              FROM clean_data.maintenance_object
             WHERE object_type = 'EQUIPMENT' AND is_active AND sap_key = :id
            UNION ALL
            SELECT p.id, p.parent_id, p.object_type, p.code, p.designation, up.niveau + 1
              FROM clean_data.maintenance_object p JOIN up ON p.id = up.parent_id
             WHERE up.niveau < 30
        )
        SELECT object_type, code, designation FROM up ORDER BY niveau DESC"""), {'id': cle}).mappings().all()
    fils = db.session.execute(text("""
        SELECT f.object_type, f.code, f.designation, f.quantity
          FROM clean_data.maintenance_object e
          JOIN clean_data.maintenance_object f ON f.parent_id = e.id AND f.is_active
         WHERE e.object_type = 'EQUIPMENT' AND e.is_active AND e.sap_key = :id
         ORDER BY f.object_type, f.sort_order, f.code LIMIT 200"""), {'id': cle}).mappings().all()
    return jsonify({'equipement': ligne,
                    'anomalies_libelles': {k: lib for k, (lib, _) in ANOMALIES.items()},
                    'positions': POSITIONS,
                    'statuts_article': STATUTS_ARTICLE,
                    'chemin': [dict(c) for c in chemin],
                    'fils': [dict(f) for f in fils]})


@equipment_browser_blueprint.route('/<equnr>/numero-serie', methods=['PUT'])
@jwt_required()
def modifier_numero_serie(equnr):
    """N° de serie saisi dans l'ecran : ecrit dans maintenance_object.attributes.sernr
    (raw_data reste intact) ; updated_by protege la saisie d'un rechargement en fusion."""
    from flask_jwt_extended import get_jwt_identity

    from api.maintenance_snapshots import active_job_conflict
    conflit = active_job_conflict()
    if conflit:
        return conflit
    valeur = ((request.get_json(silent=True) or {}).get('numero_serie') or '').strip()
    if len(valeur) > 18:
        return jsonify({'error': 'Le n° de série est limité à 18 caractères (SAP SERNR)'}), 400
    cle = equnr.zfill(18) if equnr.isdigit() else equnr
    n = db.session.execute(text("""
        UPDATE clean_data.maintenance_object
           SET attributes = COALESCE(attributes, '{}'::jsonb) || jsonb_build_object('sernr', CAST(:v AS text)),
               updated_by = :u, updated_at = now()
         WHERE object_type = 'EQUIPMENT' AND is_active AND sap_key = :id"""),
        {'v': valeur, 'u': str(get_jwt_identity()), 'id': cle}).rowcount
    if not n:
        db.session.rollback()
        return jsonify({'error': "Équipement absent de la structure IH02 : n° de série non modifiable"}), 404
    db.session.commit()
    return jsonify({'numero_serie': valeur or None})


@equipment_browser_blueprint.route('/<equnr>/article', methods=['PUT'])
@jwt_required()
def modifier_article(equnr):
    """N° article saisi dans l'ecran : ecrit dans maintenance_object.attributes.matnr
    (lu par alimenter_equipment_serial -> part_no IFS ; raw_data reste intact) ;
    updated_by protege la saisie d'un rechargement en fusion. Vide = sans article."""
    from flask_jwt_extended import get_jwt_identity

    from api.maintenance_snapshots import active_job_conflict
    conflit = active_job_conflict()
    if conflit:
        return conflit
    valeur = ((request.get_json(silent=True) or {}).get('article') or '').strip().upper()
    matnr = ''
    if valeur:
        # Numero SAP tel que stocke dans mara (numerique complete a 18 zeros)
        matnr = db.session.execute(text("""
            SELECT matnr FROM raw_data.mara
             WHERE mandt = '700' AND matnr IN (:v, :p) LIMIT 1"""),
            {'v': valeur, 'p': valeur.zfill(18) if valeur.isdigit() else valeur}).scalar()
        if not matnr:
            return jsonify({'error': f"Article {valeur} inexistant dans SAP (mara)"}), 400
    cle = equnr.zfill(18) if equnr.isdigit() else equnr
    n = db.session.execute(text("""
        UPDATE clean_data.maintenance_object
           SET attributes = COALESCE(attributes, '{}'::jsonb) || jsonb_build_object('matnr', CAST(:v AS text)),
               updated_by = :u, updated_at = now()
         WHERE object_type = 'EQUIPMENT' AND is_active AND sap_key = :id"""),
        {'v': matnr, 'u': str(get_jwt_identity()), 'id': cle}).rowcount
    if not n:
        db.session.rollback()
        return jsonify({'error': "Équipement absent de la structure IH02 : article non modifiable"}), 404
    db.session.commit()
    return jsonify({'article': matnr.lstrip('0') or None})


@equipment_browser_blueprint.route('/import-liens', methods=['POST'])
@jwt_required()
def importer_liens():
    """Fichier Excel « Lien équipement - article » (N° équipement, N° article, N° série) :
    meme ecriture que les saisies unitaires (attributes.matnr / sernr, updated_by).
    Cellule vide = valeur inchangee. Un article absent de SAP (a creer dans IFS) est
    accepte tel quel et signale."""
    from flask_jwt_extended import get_jwt_identity
    from openpyxl import load_workbook

    from api.maintenance_snapshots import active_job_conflict
    conflit = active_job_conflict()
    if conflit:
        return conflit
    fichier = request.files.get('file')
    if not fichier:
        return jsonify({'error': 'Fichier manquant'}), 400
    try:
        # Lecture bornee : un .xlsx compresse peut deplier un nombre de lignes demesure
        lignes = list(islice(load_workbook(fichier, read_only=True, data_only=True).active
                             .iter_rows(values_only=True), MAX_LIGNES_IMPORT + 2))
    except Exception:
        return jsonify({'error': 'Fichier Excel illisible (.xlsx attendu)'}), 400
    if len(lignes) > MAX_LIGNES_IMPORT + 1:
        return jsonify({'error': f'Fichier limité à {MAX_LIGNES_IMPORT} lignes'}), 400

    def cellule(v):
        if isinstance(v, float) and v.is_integer():
            v = int(v)
        return '' if v is None else str(v).strip()

    entete = [cellule(v).lower() for v in (lignes[0] if lignes else [])]
    # Une seule colonne par en-tete attendu : sinon refus plutot qu'une ecriture dans le mauvais champ
    trouves = {mot: [i for i, h in enumerate(entete) if mot in h] for mot in ('équipement', 'article', 'série')}
    if any(len(v) != 1 for v in trouves.values()):
        return jsonify({'error': 'En-têtes attendus, une fois chacun : N° équipement, N° article, N° série'}), 400
    i_eq, i_art, i_ser = (trouves[m][0] for m in ('équipement', 'article', 'série'))

    rejets, liens = [], {}
    for n, r in enumerate(lignes[1:], start=2):
        r = list(r) + [None] * 3
        eq, art, ser = cellule(r[i_eq]), cellule(r[i_art]).upper(), cellule(r[i_ser])
        if not eq and not art and not ser:
            continue
        if not eq:
            rejets.append({'ligne': n, 'equipement': '', 'motif': 'N° équipement vide'})
            continue
        if len(art) > 18:
            rejets.append({'ligne': n, 'equipement': eq, 'motif': f'N° article « {art} » > 18 caractères : ignoré'})
            art = ''
        if len(ser) > 18:
            rejets.append({'ligne': n, 'equipement': eq, 'motif': f'N° de série « {ser} » > 18 caractères : ignoré'})
            ser = ''
        liens[eq.zfill(18) if eq.isdigit() else eq] = (n, eq, art, ser)

    sap = {m.lstrip('0') for m in db.session.execute(text(
        "SELECT matnr FROM raw_data.mara WHERE mandt = '700' AND matnr = ANY(:a)"),
        {'a': sorted({a.zfill(18) if a.isdigit() else a for _, _, a, _ in liens.values() if a})}).scalars()}
    hors_sap = sorted({a for _, _, a, _ in liens.values() if a and a.lstrip('0') not in sap})
    cles = list(liens)
    maj = set(db.session.execute(text("""
        UPDATE clean_data.maintenance_object o
           SET attributes = COALESCE(o.attributes, '{}'::jsonb)
                 || CASE WHEN l.art <> '' THEN jsonb_build_object('matnr', CASE WHEN l.art ~ '^[0-9]+$'
                         THEN lpad(l.art, 18, '0') ELSE l.art END) ELSE '{}'::jsonb END
                 || CASE WHEN l.ser <> '' THEN jsonb_build_object('sernr', l.ser) ELSE '{}'::jsonb END,
               updated_by = :u, updated_at = now()
          FROM unnest(CAST(:k AS text[]), CAST(:a AS text[]), CAST(:s AS text[])) AS l(cle, art, ser)
         WHERE o.object_type = 'EQUIPMENT' AND o.is_active AND o.sap_key = l.cle
           AND (l.art <> '' OR l.ser <> '')
        RETURNING o.sap_key"""),
        {'u': str(get_jwt_identity()), 'k': cles, 'a': [liens[c][2] for c in cles],
         's': [liens[c][3] for c in cles]}).scalars())
    db.session.commit()
    rejets += [{'ligne': liens[c][0], 'equipement': liens[c][1],
                'motif': 'Équipement absent de la structure IH02' if liens[c][2] or liens[c][3]
                else 'Ni article ni n° de série'} for c in cles if c not in maj]
    return jsonify({'lignes': len(liens), 'mis_a_jour': len(maj), 'articles_hors_sap': hors_sap,
                    'rejets': sorted(rejets, key=lambda x: x['ligne'])})


# Controle Maintenance > Centres de couts : postes techniques et equipements actifs de la
# structure envoyee a IFS (equipment_functional / equipment_serial), donnees IH02 (maintenance_object, saisie comprise) et libelle du centre de couts (cskt F).
CENTRES_COUTS = """
-- objets de la structure envoyee a IFS et leur parent dans cette structure (sup_mch_code) ;
-- un objet present a plusieurs endroits (ex. poste T095) : le premier (equipment_object_seq)
WITH struct AS (
    (SELECT DISTINCT ON (mch_code) 'FUNC_LOC' AS object_type, mch_code AS code, sup_mch_code AS parent_code
       FROM clean_data.equipment_functional ORDER BY mch_code, equipment_object_seq)
    UNION ALL
    (SELECT DISTINCT ON (mch_code) 'EQUIPMENT', mch_code, sup_mch_code
       FROM clean_data.equipment_serial ORDER BY mch_code, equipment_object_seq)
),
-- donnees IH02 (saisie comprise) : un seul objet par code, la saisie manuelle d'abord
mo AS (
    SELECT DISTINCT ON (object_type, code) object_type, code, designation, plant,
           NULLIF(trim(cost_center), '') AS centre_couts
      FROM clean_data.maintenance_object
     WHERE object_type IN ('FUNC_LOC', 'EQUIPMENT') AND is_active
     ORDER BY object_type, code, (updated_by IS NULL), id DESC
),
-- parent : poste technique ou equipement (poste d'abord si un code existe dans les deux)
parent AS (
    SELECT DISTINCT ON (code) code, designation, centre_couts FROM mo ORDER BY code, object_type DESC
),
cc AS (
    SELECT s.object_type, s.code, o.designation, s.parent_code, p.designation AS parent_designation,
           o.plant, o.centre_couts,
           p.centre_couts AS parent_centre_couts
      FROM struct s
      JOIN mo o ON o.object_type = s.object_type AND o.code = s.code
      LEFT JOIN parent p ON p.code = s.parent_code
),
-- libelle le plus recent par centre de couts, calcule une fois (LATERAL par ligne : 7 s)
lib AS (
    SELECT DISTINCT ON (kostl) kostl, ktext
      FROM raw_data.cskt
     WHERE mandt = '700' AND spras = 'F'
     ORDER BY kostl, datbi DESC
)
SELECT cc.*, lib.ktext AS centre_couts_libelle, tr.target_value AS centre_couts_ifs,
       plib.ktext AS parent_centre_couts_libelle
  FROM cc
  LEFT JOIN lib ON lib.kostl = cc.centre_couts
  -- centre de couts IFS = Transco COST_CENTER SAP -> IFS (migration 105, un code IFS par code SAP)
  LEFT JOIN public."TranscodificationTable" tr
         ON tr.category = 'COST_CENTER' AND tr.source_system = 'SAP' AND tr.target_system = 'IFS'
        AND tr.is_active AND tr.source_value = cc.centre_couts
  LEFT JOIN lib plib ON plib.kostl = cc.parent_centre_couts
"""
TYPES_OBJET = {'FUNC_LOC': 'Poste technique', 'EQUIPMENT': 'Équipement'}


def _filtres_cc():
    where, params = [], {}
    if request.args.get('sans_cc') == '1':
        where.append('centre_couts IS NULL')
    if request.args.get('type') in TYPES_OBJET:
        where.append('object_type = :type')
        params['type'] = request.args['type']
    search = (request.args.get('search') or '').strip()
    if search:
        where.append('(code ILIKE :s OR designation ILIKE :s OR parent_code ILIKE :s '
                     'OR centre_couts ILIKE :s OR centre_couts_libelle ILIKE :s)')
        params['s'] = f'%{search}%'
    return ('WHERE ' + ' AND '.join(where)) if where else '', params


@equipment_browser_blueprint.route('/centres-couts', methods=['GET'])
@jwt_required()
def centres_couts():
    page = max(int(request.args.get('page', 1)), 1)
    page_size = min(max(int(request.args.get('page_size', 50)), 1), 500)
    clause, params = _filtres_cc()
    rows = db.session.execute(text(
        f'SELECT *, count(*) OVER () AS total_lignes FROM ({CENTRES_COUTS}) x {clause} '
        'ORDER BY object_type DESC, code LIMIT :limit OFFSET :offset'),
        {**params, 'limit': page_size, 'offset': (page - 1) * page_size}).mappings().all()
    compteurs = db.session.execute(text(
        f"SELECT count(*) FILTER (WHERE object_type = 'FUNC_LOC') AS postes, "
        f"count(*) FILTER (WHERE object_type = 'EQUIPMENT') AS equipements, "
        f"count(*) FILTER (WHERE object_type = 'FUNC_LOC' AND centre_couts IS NULL) AS postes_sans_cc, "
        f"count(*) FILTER (WHERE object_type = 'EQUIPMENT' AND centre_couts IS NULL) AS equipements_sans_cc "
        f"FROM ({CENTRES_COUTS}) x")).mappings().one()
    out = [{k: v for k, v in r.items() if k != 'total_lignes'} for r in rows]
    return jsonify({'rows': out, 'total': rows[0]['total_lignes'] if rows else 0,
                    'compteurs': dict(compteurs)})


@equipment_browser_blueprint.route('/centres-couts.xlsx', methods=['GET'])
@jwt_required()
def centres_couts_excel():
    from openpyxl import Workbook

    from api.finance import _envoyer, _feuille_tableau

    clause, params = _filtres_cc()
    rows = db.session.execute(text(
        f'SELECT * FROM ({CENTRES_COUTS}) x {clause} ORDER BY object_type DESC, code'),
        params).mappings().all()
    entetes = [('object_type', 'Type'), ('code', 'Code'), ('designation', 'Désignation'),
               ('parent_code', 'Parent dans la structure'), ('parent_designation', 'Désignation du parent'),
               ('plant', 'Division'),
               ('centre_couts', 'Centre de coûts'), ('centre_couts_libelle', 'Libellé centre de coûts'),
               ('centre_couts_ifs', 'Centre de coûts IFS (Transco)'),
               ('parent_centre_couts', 'Centre de coûts du parent'),
               ('parent_centre_couts_libelle', 'Libellé centre de coûts du parent')]
    lignes = [[TYPES_OBJET.get(r[c], r[c]) if c == 'object_type' else r[c] for c, _ in entetes] for r in rows]
    wb = Workbook()
    _feuille_tableau(wb.active, 'Centres de couts', entetes, lignes, set())
    return _envoyer(wb, 'sans_centre_couts' if request.args.get('sans_cc') == '1' else 'centres_couts')
