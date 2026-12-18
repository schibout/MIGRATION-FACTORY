"""Ecran Finance > Contrôles > Contrôle fournisseurs (/finance/controles/fournisseurs).

Contradictions de la donnee fournisseur a faire corriger en amont (SAP, fichier valide)
avant chargement dans IFS. Calcule en direct sur le perimetre de l'ecran Finance >
Fournisseurs (clean_data.ifs_fournisseurs_perimetre), les tables SAP (LFA1), le fichier
de selection et, apres « Charger les tables IFS », les tables clean_data chargees.

  GET /api/v1/controles/fournisseurs               synthese : un compteur par controle
  GET /api/v1/controles/fournisseurs/<code>        detail : search, page, page_size
  GET /api/v1/controles/fournisseurs/export.xlsx   Synthese + Anomalies (une ligne par
                                                   fournisseur et controle) pour les fonctionnels

Lecture seule. Les noms de controles viennent de CONTROLES, jamais de la requete.
"""
from datetime import datetime

from flask import Blueprint, jsonify, request
from flask_jwt_extended import jwt_required
from sqlalchemy import text

from models import db

from .finance import _envoyer, _feuille_tableau
from .ifs_fournisseurs import CONTROLES as CONTROLES_IFS, _source_controle

controles_blueprint = Blueprint('controles', __name__)

UE = "('AT','BE','BG','CY','CZ','DE','DK','EE','ES','FI','FR','GR','HR','HU','IE','IT','LT','LU','LV','MT','NL','PL','PT','RO','SE','SI','SK')"


def _luhn_faux(expr, n):
    """Vrai si expr n'est pas une suite de n chiffres a cle de Luhn valide (SIRET 14, SIREN 9)."""
    return (f"CASE WHEN {expr} ~ '^[0-9]{{{n}}}$' THEN (SELECT sum(CASE WHEN ({n} + 1 - i) % 2 = 0 "
            f"THEN d * 2 - CASE WHEN d > 4 THEN 9 ELSE 0 END ELSE d END) % 10 <> 0 "
            f"FROM (SELECT i, substr({expr}, i, 1)::int AS d FROM generate_series(1, {n}) i) z) ELSE TRUE END")


# IBAN : format puis cle modulo 97 (lettres -> 10..35, 4 premiers caracteres places a la fin)
_IBAN_FAUX = ("CASE WHEN b.iban ~ '^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}$' THEN (SELECT string_agg(CASE WHEN c ~ '[A-Z]' "
              "THEN (ascii(c) - 55)::text ELSE c END, '' ORDER BY k)::numeric % 97 <> 1 FROM regexp_split_to_table("
              "substr(b.iban, 5) || substr(b.iban, 1, 4), '') WITH ORDINALITY t(c, k)) ELSE TRUE END")

# Cle de TVA francaise : FR + cle + SIREN, cle = (12 + 3 * (SIREN mod 97)) mod 97
_TVA_FR_FAUSSE = ("CASE WHEN b.tva ~ '^FR[0-9]{11}$' AND b.numero_siren ~ '^[0-9]{9}$' THEN "
                  "substr(b.tva, 5, 9) <> b.numero_siren OR substr(b.tva, 3, 2)::int <> "
                  "(12 + 3 * (b.numero_siren::bigint % 97)) % 97 ELSE b.tva !~ '^FR[0-9A-Z]{2}[0-9]{9}$' END")

# (code, gravite, groupe, controle, correction attendue, condition sur b, valeur en cause)
CONTROLES = [
    ('sans_ifs', 'Bloquant', 'Identification', 'Sans N° IFS',
     'Renseigner le N° IFS dans le fichier validé : sans lui le fournisseur n\'est pas chargé',
     'b.numero_compte_ifs IS NULL', 'b.source'),
    ('ifs_double', 'Bloquant', 'Identification', 'N° IFS attribué à plusieurs fournisseurs',
     'Attribuer un N° IFS unique dans le fichier validé', 'b.numero_compte_ifs IS NOT NULL AND b.nb_ifs > 1',
     'b.numero_compte_ifs'),
    ('inconnu_sap', 'Bloquant', 'Identification', 'Inconnu de SAP (LFA1)',
     'Corriger le N° fournisseur SAP dans le fichier', 'b.sap_lifnr IS NULL', 'b.source'),
    ('supprime_bloque_sap', 'Bloquant', 'Identification', 'Supprimé ou bloqué dans SAP',
     'Confirmer la reprise ou retirer le fournisseur du fichier',
     "b.loevm = 'X' OR b.sperr = 'X' OR b.sperm = 'X'",
     "concat_ws(', ', CASE WHEN b.loevm = 'X' THEN 'marqué pour suppression' END, "
     "CASE WHEN b.sperr = 'X' THEN 'bloqué en comptabilisation' END, CASE WHEN b.sperm = 'X' THEN 'bloqué en achat' END)"),
    ('tva_ifs_vide', 'Bloquant', 'Fiscalité', 'Code TVA IFS vide',
     'Renseigner le code TVA IFS dans le fichier validé', 'b.code_tva_ifs IS NULL', 'b.code_tva_sap'),
    ('pays_sans_transco', 'Bloquant', 'Transcodification', 'Pays sans transco COUNTRY',
     'Ajouter le code pays SAP dans la transco COUNTRY',
     "NULLIF(TRIM(b.land1), '') IS NOT NULL AND public.get_transcodification('COUNTRY', b.land1) IS NULL", 'b.land1'),
    ('cond_paiement_sans_transco', 'Bloquant', 'Transcodification', 'Condition de paiement sans transco PAY_TERM',
     'Ajouter la condition SAP dans la transco PAY_TERM',
     'b.condition_paiement_sap IS NOT NULL AND b.conditions_paiement_compta IS NULL', 'b.condition_paiement_sap'),
    ('mode_paiement_sans_transco', 'Bloquant', 'Transcodification', 'Mode de paiement sans transco PAYMENT_MODE',
     'Ajouter le mode SAP dans la transco PAYMENT_MODE',
     'b.mode_paiement IS NOT NULL AND b.mode_paiement_ifs IS NULL', 'b.mode_paiement'),
    ('langue_sans_transco', 'Bloquant', 'Transcodification', 'Langue sans transco LANGUAGE',
     'Ajouter la langue SAP dans la transco LANGUAGE', 'b.langue IS NOT NULL AND b.language_sap IS NULL', 'b.langue'),
    ('cond_paiement_absente', 'À corriger', 'Paiement', 'Sans condition de paiement dans SAP',
     'Renseigner la condition de paiement (LFB1, société STJN) dans SAP', 'b.condition_paiement_sap IS NULL',
     'b.societe'),
    ('mode_paiement_absent', 'À corriger', 'Paiement', 'Sans mode de paiement dans SAP',
     'Renseigner le mode de paiement (LFB1) dans SAP : SEPA est chargé par défaut', 'b.mode_paiement IS NULL',
     'b.societe'),
    ('virement_sans_iban', 'À corriger', 'Banque', 'Paiement par virement sans IBAN',
     'Renseigner les coordonnées bancaires (LFBK) dans SAP',
     "b.mode_paiement_ifs IN ('SEPA', 'VI') AND b.iban IS NULL", 'b.mode_paiement_ifs'),
    ('iban_invalide', 'À corriger', 'Banque', 'IBAN invalide (format ou clé)',
     'Corriger l\'IBAN dans SAP', f'b.iban IS NOT NULL AND {_IBAN_FAUX}', 'b.iban_paiement'),
    ('iban_pays_banque', 'À vérifier', 'Banque', 'Pays de l\'IBAN différent du pays de la banque',
     'Vérifier la banque et l\'IBAN dans SAP',
     'b.iban IS NOT NULL AND b.pays_banque IS NOT NULL AND left(b.iban, 2) <> b.pays_banque',
     "b.iban_paiement || ' / banque ' || b.pays_banque"),
    ('bic_invalide', 'À corriger', 'Banque', 'BIC absent ou invalide',
     'Renseigner un BIC valide (8 ou 11 caractères) dans SAP',
     "b.iban IS NOT NULL AND COALESCE(b.swift_bic, '') !~ '^[A-Z]{6}[A-Z0-9]{2}([A-Z0-9]{3})?$'", 'b.swift_bic'),
    ('fr_sans_siret', 'À corriger', 'Fiscalité', 'Fournisseur français sans SIRET',
     'Renseigner le SIRET dans SAP (LFA1-STCD1) ou dans le fichier', "b.cle_pays = 'FR' AND b.siret IS NULL",
     'b.tva'),
    ('siret_invalide', 'À corriger', 'Fiscalité', 'SIRET invalide (14 chiffres, clé de Luhn)',
     'Corriger le SIRET dans SAP',
     # La Poste (SIREN 356000000) ne respecte pas la cle de Luhn
     f"b.cle_pays = 'FR' AND b.siret IS NOT NULL AND b.siret NOT LIKE '356000000%' AND {_luhn_faux('b.siret', 14)}",
     'b.siret'),
    ('tva_fr_incoherente', 'À corriger', 'Fiscalité', 'N° de TVA français incohérent avec le SIREN',
     'Corriger le N° de TVA intracommunautaire ou le SIRET dans SAP',
     f"b.cle_pays = 'FR' AND b.tva IS NOT NULL AND ({_TVA_FR_FAUSSE})",
     "b.tva || ' / SIREN ' || COALESCE(b.numero_siren, '-')"),
    ('tva_ue_absente', 'À corriger', 'Fiscalité', 'Fournisseur de l\'UE sans N° de TVA',
     'Renseigner le N° de TVA intracommunautaire (LFA1-STCEG) dans SAP', f'b.cle_pays IN {UE} AND b.tva IS NULL',
     'b.cle_pays'),
    ('tva_prefixe_pays', 'À corriger', 'Fiscalité', 'Préfixe du N° de TVA différent du pays',
     'Corriger le N° de TVA ou le pays dans SAP',
     f"b.cle_pays IN {UE} AND b.tva IS NOT NULL AND left(b.tva, 2) <> CASE b.cle_pays WHEN 'GR' THEN 'EL' ELSE b.cle_pays END",
     "b.tva || ' / pays ' || b.cle_pays"),
    ('adresse_incomplete', 'À corriger', 'Adresse', 'Adresse incomplète (rue, code postal ou ville)',
     'Compléter l\'adresse dans SAP',
     "COALESCE(TRIM(b.rue), '') = '' OR COALESCE(TRIM(b.code_postal), '') = '' OR COALESCE(TRIM(b.localite), '') = ''",
     "concat_ws(' / ', b.rue, b.code_postal, b.localite)"),
    ('cp_fr_invalide', 'À corriger', 'Adresse', 'Code postal français invalide (5 chiffres)',
     'Corriger le code postal dans SAP', "b.cle_pays = 'FR' AND COALESCE(b.code_postal, '') !~ '^[0-9]{5}$'",
     'b.code_postal'),
    ('sans_contact', 'À vérifier', 'Adresse', 'Sans e-mail ni téléphone',
     'Renseigner un e-mail ou un téléphone dans SAP',
     'b.email IS NULL AND b.telephone_1 IS NULL AND b.telephone_2 IS NULL', 'b.localite'),
    ('doublon_siret', 'À vérifier', 'Doublons', 'Même SIRET pour plusieurs fournisseurs',
     'Vérifier s\'il s\'agit du même fournisseur (fusion) ou corriger le SIRET', 'b.siret IS NOT NULL AND b.nb_siret > 1',
     'b.siret'),
    ('doublon_tva', 'À vérifier', 'Doublons', 'Même N° de TVA pour plusieurs fournisseurs',
     'Vérifier s\'il s\'agit du même fournisseur ou corriger le N° de TVA', 'b.tva IS NOT NULL AND b.nb_tva > 1', 'b.tva'),
    ('doublon_iban', 'À vérifier', 'Doublons', 'Même IBAN pour plusieurs fournisseurs',
     'Vérifier le bénéficiaire (affacturage, groupe) ou corriger l\'IBAN', 'b.iban IS NOT NULL AND b.nb_iban > 1',
     'b.iban_paiement'),
    ('siret_fichier_sap', 'À vérifier', 'Fichier / SAP', 'SIRET du fichier différent de SAP',
     'Aligner le SIRET du fichier et de SAP',
     "b.fic_siret ~ '^[0-9]{13,14}$' AND b.sap_siret IS NOT NULL AND lpad(b.fic_siret, 14, '0') <> b.sap_siret",
     "'fichier ' || b.fic_siret || ' / SAP ' || b.sap_siret"),
    ('tva_fichier_sap', 'À vérifier', 'Fichier / SAP', 'N° de TVA du fichier différent de SAP',
     'Aligner le N° de TVA du fichier et de SAP',
     'b.fic_tva IS NOT NULL AND b.sap_tva IS NOT NULL AND b.fic_tva <> b.sap_tva',
     "'fichier ' || b.fic_tva || ' / SAP ' || b.sap_tva"),
]

_BASE = """
WITH fichier AS (
    SELECT DISTINCT ON (LPAD(TRIM(s.numero_compte_sap), 10, '0'))
           LPAD(TRIM(s.numero_compte_sap), 10, '0') AS cle,
           REGEXP_REPLACE(TRIM(s.numero_siret), '\\.0$', '') AS siret,
           NULLIF(UPPER(REPLACE(TRIM(s.numero_tva_intra), ' ', '')), '') AS tva
      FROM raw_data.selection_fournisseurs_stg s
     WHERE NULLIF(TRIM(s.numero_compte_sap), '') IS NOT NULL
     ORDER BY 1, (NULLIF(TRIM(s.numero_compte_ifs), '') IS NULL), s.ctid DESC
), base AS MATERIALIZED (
    SELECT p.*, a.lifnr::text AS sap_lifnr, a.land1, a.loevm, a.sperr, a.sperm,
           NULLIF(TRIM(a.stcd1), '') AS sap_siret, NULLIF(UPPER(REPLACE(TRIM(a.stceg), ' ', '')), '') AS sap_tva,
           f.siret AS fic_siret, f.tva AS fic_tva,
           NULLIF(UPPER(REPLACE(p.iban_paiement, ' ', '')), '') AS iban,
           count(*) OVER (PARTITION BY p.numero_compte_ifs) AS nb_ifs,
           count(*) OVER (PARTITION BY p.siret) AS nb_siret,
           count(*) OVER (PARTITION BY p.tva) AS nb_tva,
           count(*) OVER (PARTITION BY NULLIF(UPPER(REPLACE(p.iban_paiement, ' ', '')), '')) AS nb_iban
      FROM clean_data.ifs_fournisseurs_perimetre p
      LEFT JOIN raw_data.lfa1 a ON a.lifnr::text = p.numero_compte_fournisseur
      LEFT JOIN fichier f ON f.cle = p.numero_compte_fournisseur
)"""

# Controles apres chargement (Donnees IFS > Fournisseurs) ; perimetre_sans_ifs = sans_ifs ci-dessus
_IFS = [c for c in CONTROLES_IFS if c != 'perimetre_sans_ifs']
_CORRECTION_IFS = {
    'non_charge': 'Relancer « Charger les tables IFS » ; si l\'écart persiste, voir le journal du module ETL',
    'hors_perimetre': 'Relancer « Charger les tables IFS » pour retirer les fournisseurs sortis du périmètre',
    'articles_non_exportes': 'Ajouter le fournisseur au fichier validé ou supprimer la fiche info-achat (EINA/EINE) dans SAP',
}


def _definitions():
    defs = [{'code': c, 'gravite': g, 'groupe': gr, 'controle': lib, 'correction': corr}
            for c, g, gr, lib, corr, _, _ in CONTROLES]
    for code in _IFS:
        defs.append({'code': code, 'gravite': 'À vérifier', 'groupe': 'Tables IFS chargées',
                     'controle': _source_controle(code)['label'],
                     'correction': _CORRECTION_IFS.get(code, 'Relancer « Charger les tables IFS » et vérifier le '
                                                       'journal du module ETL pour ce fournisseur')})
    return defs


def _branche_ifs(code):
    """Controle de Donnees IFS > Fournisseurs ramene aux colonnes communes."""
    src = _source_controle(code)
    expr = {k: e for e, k, _ in src['colonnes']}
    # Python 3.11 : pas de guillemets imbriques dans une f-string
    autres = ["'" + lib.replace("'", "''") + f" : ' || COALESCE(({e})::text, '')" for e, k, lib in src['colonnes']
              if k not in ('supplier_id', 'fournisseur_sap', 'fournisseur_nom', 'pays')]
    valeur = f"concat_ws(' ; ', {', '.join(autres)})" if autres else 'NULL'
    where = f" WHERE {src['where']}" if src.get('where') else ''
    return (f"SELECT '{code}' AS code, ({expr.get('fournisseur_sap', 'NULL')})::text AS n_sap, "
            f"({expr.get('supplier_id', 'NULL')})::text AS n_ifs, ({expr.get('fournisseur_nom', 'NULL')})::text AS nom, "
            f"({expr.get('pays', 'NULL')})::text AS pays, {valeur} AS valeur FROM {src['from']}{where}")


def _anomalies_sql():
    branches = [f"SELECT '{c}' AS code, b.numero_compte_fournisseur AS n_sap, b.numero_compte_ifs AS n_ifs, "
                f"b.nom_1 AS nom, b.cle_pays AS pays, ({val})::text AS valeur FROM base b WHERE {cond}"
                for c, _, _, _, _, cond, val in CONTROLES]
    branches += [_branche_ifs(c) for c in _IFS]
    return f"{_BASE}, anomalies AS ({' UNION ALL '.join(branches)})"


@controles_blueprint.route('/fournisseurs', methods=['GET'])
@jwt_required()
def synthese_fournisseurs():
    nombres = {r[0]: r[1] for r in db.session.execute(text(
        f'{_anomalies_sql()} SELECT code, count(*) FROM anomalies GROUP BY code'))}
    total = db.session.execute(text('SELECT count(*) FROM clean_data.ifs_fournisseurs_perimetre')).scalar()
    controles = [{**d, 'nombre': nombres.get(d['code'], 0)} for d in _definitions()]
    return jsonify({
        'controles': controles,
        'total_fournisseurs': total,
        'fournisseurs_en_anomalie': db.session.execute(text(
            f"{_anomalies_sql()} SELECT count(DISTINCT n_sap) FROM anomalies")).scalar(),
        'calcule_le': datetime.now().isoformat(timespec='seconds'),
    })


@controles_blueprint.route('/fournisseurs/<code>', methods=['GET'])
@jwt_required()
def detail_fournisseurs(code):
    if code not in {d['code'] for d in _definitions()}:
        return jsonify({'error': f'Contrôle inconnu : {code}'}), 404
    page = max(int(request.args.get('page', 1)), 1)
    page_size = min(max(int(request.args.get('page_size', 50)), 1), 500)
    params = {'code': code}
    filtre = ''
    search = (request.args.get('search') or '').strip()
    if search:
        filtre = ' AND (n_sap ILIKE :s OR n_ifs ILIKE :s OR nom ILIKE :s OR valeur ILIKE :s)'
        params['s'] = f'%{search}%'
    sql = f'{_anomalies_sql()} SELECT n_sap, n_ifs, nom, pays, valeur FROM anomalies WHERE code = :code{filtre}'
    rows = db.session.execute(text(f'{sql} ORDER BY n_sap LIMIT :limit OFFSET :offset'),
                              {**params, 'limit': page_size, 'offset': (page - 1) * page_size}).mappings().all()
    total = db.session.execute(text(f'SELECT count(*) FROM ({sql}) x'), params).scalar()
    return jsonify({'rows': [dict(r) for r in rows], 'total': total, 'page': page, 'page_size': page_size})


@controles_blueprint.route('/fournisseurs/export.xlsx', methods=['GET'])
@jwt_required()
def export_fournisseurs():
    """Rapport pour les fonctionnels : Synthese (un controle par ligne) puis Anomalies
    (une ligne par fournisseur et controle, filtrable dans Excel)."""
    from openpyxl import Workbook

    defs = {d['code']: d for d in _definitions()}
    ordre = {c: i for i, c in enumerate(defs)}
    anomalies = db.session.execute(text(
        f'{_anomalies_sql()} SELECT code, n_sap, n_ifs, nom, pays, valeur FROM anomalies')).all()
    db.session.commit()  # liberer la transaction de lecture avant la generation
    nombres = {}
    for a in anomalies:
        nombres[a.code] = nombres.get(a.code, 0) + 1

    wb = Workbook()
    _feuille_tableau(wb.active, 'Synthèse',
                     [('gravite', 'Gravité'), ('groupe', 'Groupe'), ('controle', 'Contrôle'),
                      ('nombre', 'Fournisseurs'), ('libelle_correction', 'Correction attendue')],
                     [(d['gravite'], d['groupe'], d['controle'], nombres.get(c, 0), d['correction'])
                      for c, d in defs.items()], set())
    lignes = sorted(anomalies, key=lambda a: (ordre[a.code], a.n_sap or ''))
    _feuille_tableau(wb.create_sheet(), 'Anomalies',
                     [('gravite', 'Gravité'), ('groupe', 'Groupe'), ('controle', 'Contrôle'),
                      ('n_sap', 'N° fournisseur SAP'), ('n_ifs', 'N° IFS'), ('nom_fournisseur', 'Nom'),
                      ('pays', 'Pays'), ('valeur', 'Valeur en cause'), ('libelle_correction', 'Correction attendue')],
                     [(defs[a.code]['gravite'], defs[a.code]['groupe'], defs[a.code]['controle'], a.n_sap, a.n_ifs,
                       a.nom, a.pays, a.valeur, defs[a.code]['correction']) for a in lignes], set())
    return _envoyer(wb, 'controle_fournisseurs')
