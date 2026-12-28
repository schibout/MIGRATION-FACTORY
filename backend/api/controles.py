"""Ecran Finance > Contrôles (/finance/controles/<domaine>) : contrôle fournisseurs, contrôle clients.

Contradictions de la donnee a faire corriger en amont (SAP, fichiers valides) avant
chargement dans IFS, calculees en direct.
  - fournisseurs : perimetre de l'ecran Finance > Fournisseurs (clean_data.ifs_fournisseurs_perimetre),
    LFA1, fichier de selection et, apres « Charger les tables IFS », les tables clean_data chargees ;
  - clients : clients de l'ecran Finance > Clients (clean_data.v_finance_client), controles de
    l'onglet Contrôles (clean_data.v_finance_client_controle) et controles de validite.

  GET /api/v1/controles/<domaine>               synthese : un compteur par controle
  GET /api/v1/controles/<domaine>/<code>        detail : search, page, page_size
  GET /api/v1/controles/<domaine>/export.xlsx   Synthese + Anomalies (une ligne par
                                                element et controle) pour les fonctionnels

Lecture seule. Les noms de controles viennent des listes du module, jamais de la requete.
"""
import hashlib
from datetime import datetime

from flask import Blueprint, g, jsonify, request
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
def _tva_fr_fausse(siren):
    return (f"CASE WHEN b.tva ~ '^FR[0-9]{{11}}$' AND {siren} ~ '^[0-9]{{9}}$' THEN "
            f"substr(b.tva, 5, 9) <> {siren} OR substr(b.tva, 3, 2)::int <> "
            f"(12 + 3 * ({siren}::bigint % 97)) % 97 ELSE b.tva !~ '^FR[0-9A-Z]{{2}}[0-9]{{9}}$' END")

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
     f"b.cle_pays = 'FR' AND b.tva IS NOT NULL AND ({_tva_fr_fausse('b.numero_siren')})",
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
       -- Fichier valide importe : l'ancien fichier de selection n'est plus la reference
       -- (meme regle que alimenter_ifs_fournisseurs_perimetre, 2026-12-22)
       AND NOT EXISTS (SELECT 1 FROM clean_data.ifs_fournisseurs_validation)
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


def _definitions_fournisseurs():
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


def _anomalies_fournisseurs():
    branches = [f"SELECT '{c}' AS code, b.numero_compte_fournisseur AS n_sap, b.numero_compte_ifs AS n_ifs, "
                f"b.nom_1 AS nom, b.cle_pays AS pays, ({val})::text AS valeur FROM base b WHERE {cond}"
                for c, _, _, _, _, cond, val in CONTROLES]
    branches += [_branche_ifs(c) for c in _IFS]
    return f"{_BASE}, anomalies AS ({' UNION ALL '.join(branches)})"


# ---------------------------------------------------------------------------
# Clients : base = clients de l'ecran Finance > Clients (fichier des controleurs + SAP)
# ---------------------------------------------------------------------------
_CLI_BASE = """
WITH base AS MATERIALIZED (
    SELECT c.*, NULLIF(UPPER(REPLACE(c.vat_number, ' ', '')), '') AS tva,
           NULLIF(REGEXP_REPLACE(COALESCE(c.tax_number_1, ''), '[^0-9]', '', 'g'), '') AS sap_siren_siret,
           count(*) OVER (PARTITION BY NULLIF(UPPER(REPLACE(c.vat_number, ' ', '')), '')) AS nb_tva,
           count(*) OVER (PARTITION BY c.siren) AS nb_siren
      FROM clean_data.v_finance_client c
), vue AS MATERIALIZED (
    -- Vue couteuse (3 s) : calculee une seule fois pour tous ses controles
    SELECT * FROM clean_data.v_finance_client_controle
)"""

_CLI_BLOCAGES = (('deletion_flag', 'supprimé'), ('accounting_delete_flag', 'supprimé en comptabilité'),
                 ('sales_delete_flag', 'supprimé en vente'), ('central_block', 'blocage central'),
                 ('order_block', 'bloqué en commande'), ('billing_block', 'bloqué en facturation'),
                 ('delivery_block', 'bloqué en livraison'))

# Memes colonnes que CONTROLES ; les controles de l'onglet Contrôles (vue) s'y ajoutent
CONTROLES_CLIENTS = [
    ('bloque_supprime_sap', 'Bloquant', 'Client', 'Supprimé ou bloqué dans SAP',
     'Confirmer la reprise du client ou le retirer du fichier',
     ' OR '.join(f"COALESCE(TRIM(b.{c}), '') <> ''" for c, _ in _CLI_BLOCAGES),
     "concat_ws(', ', " + ', '.join(f"CASE WHEN COALESCE(TRIM(b.{c}), '') <> '' THEN '{lib}' END"
                                    for c, lib in _CLI_BLOCAGES) + ')'),
    ('fr_sans_siren', 'À corriger', 'Fiscalité', 'Client français sans SIREN',
     'Renseigner le SIREN dans le fichier des contrôleurs ou dans SAP (KNA1-STCD1)',
     "b.country = 'FR' AND b.siren IS NULL", 'b.tva'),
    ('siren_invalide', 'À corriger', 'Fiscalité', 'SIREN invalide (9 chiffres, clé de Luhn)',
     'Corriger le SIREN dans le fichier ou la fiche client',
     f"b.siren IS NOT NULL AND b.siren <> '356000000' AND {_luhn_faux('b.siren', 9)}", 'b.siren'),
    ('siren_fichier_sap', 'À vérifier', 'Fichier / SAP', 'SIREN du fichier différent de SAP (KNA1-STCD1)',
     'Aligner le SIREN du fichier et de SAP',
     "b.siren ~ '^[0-9]{9}$' AND b.sap_siren_siret ~ '^[0-9]{9}([0-9]{5})?$' AND left(b.sap_siren_siret, 9) <> b.siren",
     "'fichier ' || b.siren || ' / SAP ' || b.tax_number_1"),
    ('tva_fr_incoherente', 'À corriger', 'Fiscalité', 'N° de TVA français incohérent avec le SIREN',
     'Corriger le N° de TVA intracommunautaire ou le SIREN',
     f"b.country = 'FR' AND b.tva IS NOT NULL AND ({_tva_fr_fausse('b.siren')})",
     "b.tva || ' / SIREN ' || COALESCE(b.siren, '-')"),
    ('tva_ue_absente', 'À corriger', 'Fiscalité', 'Client de l\'UE sans N° de TVA',
     'Renseigner le N° de TVA intracommunautaire', f'b.country IN {UE} AND b.tva IS NULL', 'b.country'),
    ('tva_prefixe_pays', 'À corriger', 'Fiscalité', 'Préfixe du N° de TVA différent du pays',
     'Corriger le N° de TVA ou le pays',
     f"b.country IN {UE} AND b.tva IS NOT NULL AND left(b.tva, 2) <> CASE b.country WHEN 'GR' THEN 'EL' ELSE b.country END",
     "b.tva || ' / pays ' || b.country"),
    ('adresse_incomplete', 'À corriger', 'Adresse', 'Adresse incomplète (rue, code postal ou ville)',
     'Compléter l\'adresse du client',
     "COALESCE(TRIM(b.street), '') = '' OR COALESCE(TRIM(b.postal_code), '') = '' OR COALESCE(TRIM(b.city), '') = ''",
     "concat_ws(' / ', b.street, b.postal_code, b.city)"),
    ('cp_fr_invalide', 'À corriger', 'Adresse', 'Code postal français invalide (5 chiffres)',
     'Corriger le code postal', "b.country = 'FR' AND COALESCE(b.postal_code, '') !~ '^[0-9]{5}$'", 'b.postal_code'),
    ('sans_contact', 'À vérifier', 'Adresse', 'Sans e-mail ni téléphone',
     'Renseigner un e-mail (contact ou dématérialisation) ou un téléphone',
     'b.email_contact IS NULL AND b.email_demat IS NULL AND b.telephone IS NULL AND b.telephone_2 IS NULL', 'b.city'),
    ('doublon_tva', 'À vérifier', 'Doublons', 'Même N° de TVA pour plusieurs clients',
     'Vérifier s\'il s\'agit du même client ou corriger le N° de TVA', 'b.tva IS NOT NULL AND b.nb_tva > 1', 'b.tva'),
    ('doublon_siren', 'À vérifier', 'Doublons', 'Même SIREN pour plusieurs clients',
     'Vérifier s\'il s\'agit du même client ou corriger le SIREN', 'b.siren IS NOT NULL AND b.nb_siren > 1', 'b.siren'),
]

# Onglet Contrôles de Finance > Clients : gravite et correction ramenees a celles de l'ecran
_VUE_GRAVITE = {'Erreur': 'Bloquant', 'Alerte': 'À corriger', 'Info': 'À vérifier'}
_VUE_CORRECTION = {
    'Client': 'Corriger le fichier des contrôleurs ou la fiche client (Finance > Clients)',
    'Adresse': 'Corriger le fichier des adresses ou la fiche client (Finance > Clients)',
    'Mail': 'Corriger le fichier des mails ou la fiche client (Finance > Clients)',
    'SAP': 'Aligner le fichier des contrôleurs et SAP (KNA1)',
    'TVA': 'Corriger le code TVA du client ou l\'onglet Code TVA SAP',
    'Règlement': 'Corriger le terme de règlement ou compléter la table des termes',
}


def _vue_clients():
    """Controles de la vue presents aujourd'hui (une vue a zero ligne ne dit pas ses controles).
    Code = 'vue_' + md5 du libelle, calcule a l'identique en SQL (_anomalies_clients)."""
    if 'vue_clients' not in g:  # une lecture de la vue (3 s) par requete HTTP
        g.vue_clients = _lire_vue_clients()
    return g.vue_clients


def _lire_vue_clients():
    return [{'code': 'vue_' + hashlib.md5(r.controle.encode()).hexdigest()[:10],
             'gravite': _VUE_GRAVITE.get(r.gravite, 'À vérifier'), 'groupe': r.categorie, 'controle': r.controle,
             'correction': _VUE_CORRECTION.get(r.categorie, 'Corriger dans Finance > Clients')}
            for r in db.session.execute(text(
                "SELECT DISTINCT ON (controle) gravite, categorie, controle FROM clean_data.v_finance_client_controle "
                "ORDER BY controle"))]


def _definitions_clients():
    defs = [{'code': c, 'gravite': g, 'groupe': gr, 'controle': lib, 'correction': corr}
            for c, g, gr, lib, corr, _, _ in CONTROLES_CLIENTS] + _vue_clients()
    rang = {'Bloquant': 0, 'À corriger': 1, 'À vérifier': 2}
    return sorted(defs, key=lambda d: (rang[d['gravite']], d['groupe']))


def _anomalies_clients():
    branches = [f"SELECT '{c}' AS code, b.cle AS n_sap, b.numero_ifs AS n_ifs, b.name_1 AS nom, "
                f"b.country AS pays, ({val})::text AS valeur FROM base b WHERE {cond}"
                for c, _, _, _, _, cond, val in CONTROLES_CLIENTS]
    branches.append(
        "SELECT 'vue_' || left(md5(v.controle), 10), v.cle, v.numero_ifs, v.client, c.country, "
        "concat_ws(' ; ', v.element, v.detail) FROM vue v LEFT JOIN base c ON c.cle = v.cle")
    return f"{_CLI_BASE}, anomalies AS ({' UNION ALL '.join(branches)})"


# domaine -> definitions, requete des anomalies, nombre d'elements, libelles du rapport
DOMAINES = {
    'fournisseurs': {'definitions': _definitions_fournisseurs, 'anomalies': _anomalies_fournisseurs,
                     'total': 'SELECT count(*) FROM clean_data.ifs_fournisseurs_perimetre',
                     'numero': 'N° fournisseur SAP', 'unite': 'Fournisseurs', 'fichier': 'controle_fournisseurs'},
    'clients': {'definitions': _definitions_clients, 'anomalies': _anomalies_clients,
                'total': 'SELECT count(*) FROM clean_data.v_finance_client',
                'numero': 'N° client', 'unite': 'Clients', 'fichier': 'controle_clients'},
}


def _domaine(nom):
    return DOMAINES.get(nom)


@controles_blueprint.route('/<domaine>', methods=['GET'])
@jwt_required()
def synthese(domaine):
    dom = _domaine(domaine)
    if not dom:
        return jsonify({'error': f'Domaine inconnu : {domaine}'}), 404
    sql = dom['anomalies']()
    stats = db.session.execute(text(
        f'{sql} SELECT code, count(*) AS n, (SELECT count(DISTINCT n_sap) FROM anomalies) AS distincts '
        'FROM anomalies GROUP BY code')).all()
    nombres = {r.code: r.n for r in stats}
    return jsonify({
        'controles': [{**d, 'nombre': nombres.get(d['code'], 0)} for d in dom['definitions']()],
        'total': db.session.execute(text(dom['total'])).scalar(),
        'en_anomalie': stats[0].distincts if stats else 0,
        'calcule_le': datetime.now().isoformat(timespec='seconds'),
    })


@controles_blueprint.route('/<domaine>/<code>', methods=['GET'])
@jwt_required()
def detail(domaine, code):
    dom = _domaine(domaine)
    if not dom or code not in {d['code'] for d in dom['definitions']()}:
        return jsonify({'error': f'Contrôle inconnu : {domaine}/{code}'}), 404
    page = max(int(request.args.get('page', 1)), 1)
    page_size = min(max(int(request.args.get('page_size', 50)), 1), 500)
    params = {'code': code}
    filtre = ''
    search = (request.args.get('search') or '').strip()
    if search:
        filtre = ' AND (n_sap ILIKE :s OR n_ifs ILIKE :s OR nom ILIKE :s OR valeur ILIKE :s)'
        params['s'] = f'%{search}%'
    sql = f"{dom['anomalies']()} SELECT n_sap, n_ifs, nom, pays, valeur FROM anomalies WHERE code = :code{filtre}"
    rows = db.session.execute(text(f'{sql} ORDER BY n_sap LIMIT :limit OFFSET :offset'),
                              {**params, 'limit': page_size, 'offset': (page - 1) * page_size}).mappings().all()
    total = db.session.execute(text(f'SELECT count(*) FROM ({sql}) x'), params).scalar()
    return jsonify({'rows': [dict(r) for r in rows], 'total': total, 'page': page, 'page_size': page_size})


@controles_blueprint.route('/<domaine>/export.xlsx', methods=['GET'])
@jwt_required()
def export(domaine):
    """Rapport pour les fonctionnels : Synthese (un controle par ligne) puis Anomalies
    (une ligne par element et controle, filtrable dans Excel)."""
    from openpyxl import Workbook

    dom = _domaine(domaine)
    if not dom:
        return jsonify({'error': f'Domaine inconnu : {domaine}'}), 404
    defs = {d['code']: d for d in dom['definitions']()}
    ordre = {c: i for i, c in enumerate(defs)}
    anomalies = db.session.execute(text(
        f"{dom['anomalies']()} SELECT code, n_sap, n_ifs, nom, pays, valeur FROM anomalies")).all()
    db.session.commit()  # liberer la transaction de lecture avant la generation
    nombres = {}
    for a in anomalies:
        nombres[a.code] = nombres.get(a.code, 0) + 1

    wb = Workbook()
    _feuille_tableau(wb.active, 'Synthèse',
                     [('gravite', 'Gravité'), ('groupe', 'Groupe'), ('controle', 'Contrôle'),
                      ('nombre', dom['unite']), ('libelle_correction', 'Correction attendue')],
                     [(d['gravite'], d['groupe'], d['controle'], nombres.get(c, 0), d['correction'])
                      for c, d in defs.items()], set())
    lignes = sorted((a for a in anomalies if a.code in defs), key=lambda a: (ordre[a.code], a.n_sap or ''))
    _feuille_tableau(wb.create_sheet(), 'Anomalies',
                     [('gravite', 'Gravité'), ('groupe', 'Groupe'), ('controle', 'Contrôle'),
                      ('n_sap', dom['numero']), ('n_ifs', 'N° IFS'), ('nom_element', 'Nom'),
                      ('pays', 'Pays'), ('valeur', 'Valeur en cause'), ('libelle_correction', 'Correction attendue')],
                     [(defs[a.code]['gravite'], defs[a.code]['groupe'], defs[a.code]['controle'], a.n_sap, a.n_ifs,
                       a.nom, a.pays, a.valeur, defs[a.code]['correction']) for a in lignes], set())
    return _envoyer(wb, dom['fichier'])


# ---------------------------------------------------------------------------
# Fournisseurs manquants : fournisseurs NON exportes (absents du perimetre ou sans N° IFS)
# dont IFS aura besoin, une ligne par fournisseur avec la ou les causes :
#   - seul fournisseur (fiche info-achat EINA/EINE) d'articles exportes (purchase_part)
#     qu'aucun fournisseur exporte ne couvre (article a plusieurs fournisseurs : ignore) ;
#   - fournisseur ou fournisseur de facturation de commandes d'achat ouvertes exportees
#     (clean_data.commande_achat_ifs).
# ---------------------------------------------------------------------------
_MANQUANTS_SQL = r"""
WITH exporte AS (
    SELECT LTRIM(numero_compte_fournisseur, '0') AS lifnr FROM clean_data.ifs_fournisseurs_perimetre
     WHERE numero_compte_ifs IS NOT NULL
), liens AS (
    -- Memes filtres que alimenter_purchase_part_supplier (cf. ifs_fournisseurs._ARTICLES_NON_EXPORTES)
    SELECT DISTINCT LTRIM(TRIM(eina.lifnr), '0') AS lifnr,
           CASE WHEN eine.ekorg = '9000' THEN 'CS' ELSE 'SJ' END AS contract,
           SUBSTRING(TRIM(LTRIM(a.numero_article, '0')), 1, 25) AS part_no
      FROM raw_data.eina eina
      JOIN raw_data.eine eine ON eine.infnr = eina.infnr AND eine.mandt = '700'
      JOIN clean_data.v_article_perimetre_sap a ON a.numero_article = eina.matnr::text
     WHERE eine.ekorg IN ('9200', '9000')
       AND COALESCE(eina.loekz, '') = '' AND COALESCE(eine.loekz, '') = ''
       AND TRIM(eina.matnr) <> '' AND TRIM(eina.lifnr) <> ''
), liens_exportes AS (
    -- Articles exportes vers IFS seulement
    SELECT l.* FROM liens l JOIN (SELECT DISTINCT part_no, contract FROM clean_data.purchase_part) pp USING (part_no, contract)
), couverts AS (
    -- Article (site) ayant deja un fournisseur exporte : dans les liens ou dans purchase_part_supplier
    SELECT part_no, contract FROM liens_exportes WHERE lifnr IN (SELECT lifnr FROM exporte)
    UNION
    SELECT part_no, contract FROM clean_data.purchase_part_supplier WHERE part_no IS NOT NULL AND contract IS NOT NULL
), articles AS (
    SELECT l.lifnr, count(*) AS nb_articles,
           string_agg(l.part_no || ' (' || l.contract || ')', ', ' ORDER BY l.part_no) AS liste
      FROM liens_exportes l
     WHERE l.lifnr NOT IN (SELECT lifnr FROM exporte)
       AND (l.part_no, l.contract) NOT IN (SELECT part_no, contract FROM couverts)
       -- Seul fournisseur de l'article : un article a plusieurs fournisseurs n'en signale aucun
       AND (l.part_no, l.contract) IN (SELECT part_no, contract FROM liens_exportes
                                        GROUP BY 1, 2 HAVING count(DISTINCT lifnr) = 1)
     GROUP BY l.lifnr
), cdes AS (
    SELECT LTRIM(fournisseur_sap, '0') AS lifnr, count(DISTINCT num_commande_sap) AS nb_commandes,
           count(*) AS nb_lignes, string_agg(DISTINCT num_commande_sap, ', ') AS liste,
           max(CASE WHEN date_creation ~ '^[0-9]{2}/[0-9]{2}/[0-9]{4}$' THEN to_date(date_creation, 'DD/MM/YYYY') END) AS derniere
      FROM clean_data.commande_achat_ifs WHERE COALESCE(fournisseur_sap, '') <> ''
     GROUP BY 1
), factu AS (
    SELECT LTRIM(fournisseur_facturation_sap, '0') AS lifnr, count(DISTINCT num_commande_sap) AS nb_commandes
      FROM clean_data.commande_achat_ifs
     WHERE COALESCE(fournisseur_facturation_sap, '') <> '' AND fournisseur_facturation_sap <> fournisseur_sap
     GROUP BY 1
), candidats AS (
    SELECT lifnr FROM articles
    UNION SELECT lifnr FROM cdes WHERE lifnr NOT IN (SELECT lifnr FROM exporte)
    UNION SELECT lifnr FROM factu WHERE lifnr NOT IN (SELECT lifnr FROM exporte)
)
SELECT LPAD(c.lifnr, 10, '0') AS numero_sap, s.name1 AS nom, clean_data.fn_date_sap(s.erdat) AS date_creation,
       s.land1 AS pays, s.ort01 AS ville, s.ktokk AS groupe_comptes,
       NULLIF(TRIM(s.stcd1), '') AS siret,
       CASE WHEN TRIM(s.stcd1) ~ '^[0-9]{14}$' THEN LEFT(TRIM(s.stcd1), 9)
            ELSE NULLIF(TRIM(s.stcd2), '') END AS siren,
       NULLIF(UPPER(REPLACE(TRIM(s.stceg), ' ', '')), '') AS tva,
       NULLIF(concat_ws(', ', CASE WHEN s.loevm = 'X' THEN 'marqué pour suppression' END,
                        CASE WHEN s.sperr = 'X' THEN 'bloqué en comptabilisation' END,
                        CASE WHEN s.sperm = 'X' THEN 'bloqué en achat' END), '') AS statut_sap,
       CASE WHEN s.lifnr IS NULL THEN 'Inconnu de SAP (LFA1)'
            WHEN p.numero_compte_fournisseur IS NOT NULL THEN 'Dans le périmètre, sans N° IFS'
            ELSE 'Absent du périmètre fournisseurs' END AS situation,
       d.liste AS meme_identifiant,
       COALESCE(a.nb_articles, 0) AS nb_articles, a.liste AS articles,
       COALESCE(o.nb_commandes, 0) AS nb_commandes, COALESCE(o.nb_lignes, 0) AS nb_lignes_commande,
       o.derniere AS derniere_commande, o.liste AS commandes,
       COALESCE(f.nb_commandes, 0) AS nb_commandes_facturation,
       concat_ws(' ; ',
           CASE WHEN a.nb_articles > 0 THEN 'Absent du lien article fournisseur : seul fournisseur de '
                || a.nb_articles || ' article(s) exporté(s)' END,
           CASE WHEN o.nb_commandes > 0 THEN 'Absent des commandes d''achat : ' || o.nb_commandes
                || ' commande(s) ouverte(s) exportée(s)' END,
           CASE WHEN f.nb_commandes > 0 THEN 'Fournisseur de facturation de ' || f.nb_commandes
                || ' commande(s) ouverte(s) exportée(s)' END) AS cause,
       CASE WHEN d.ifs IS NOT NULL THEN 'Utiliser le fournisseur IFS existant ' || d.ifs
            WHEN s.loevm = 'X' OR s.sperr = 'X' OR s.sperm = 'X'
            THEN 'Fournisseur supprimé ou bloqué dans SAP : clôturer ses commandes, supprimer ses fiches info-achat '
                 'ou le débloquer et l''ajouter au fichier validé'
            WHEN p.numero_compte_fournisseur IS NOT NULL THEN 'Attribuer un N° IFS dans le fichier validé'
            ELSE 'Ajouter le fournisseur au fichier validé avec un N° IFS' END AS correction
  FROM candidats c
  LEFT JOIN LATERAL (SELECT * FROM raw_data.lfa1 x WHERE LTRIM(x.lifnr, '0') = c.lifnr LIMIT 1) s ON TRUE
  LEFT JOIN clean_data.ifs_fournisseurs_perimetre p ON LTRIM(p.numero_compte_fournisseur, '0') = c.lifnr
  LEFT JOIN articles a ON a.lifnr = c.lifnr
  LEFT JOIN cdes o ON o.lifnr = c.lifnr
  LEFT JOIN factu f ON f.lifnr = c.lifnr
  -- Fournisseur du perimetre valide (avec N° IFS) partageant le SIRET, le SIREN ou le N° de TVA
  LEFT JOIN LATERAL (
      SELECT string_agg(v.numero_compte_ifs || ' ' || COALESCE(v.nom_1, '') || ' (SAP '
                        || v.numero_compte_fournisseur || ', ' || v.critere || ')', ' ; '
                        ORDER BY v.numero_compte_ifs) AS liste,
             string_agg(DISTINCT v.numero_compte_ifs, ', ') AS ifs
        FROM (SELECT v.*, concat_ws(' + ',
                     CASE WHEN v.siret = NULLIF(TRIM(s.stcd1), '') THEN 'même SIRET' END,
                     CASE WHEN v.numero_siren = CASE WHEN TRIM(s.stcd1) ~ '^[0-9]{14}$' THEN LEFT(TRIM(s.stcd1), 9)
                                                     ELSE NULLIF(TRIM(s.stcd2), '') END THEN 'même SIREN' END,
                     CASE WHEN UPPER(REPLACE(v.tva, ' ', '')) = NULLIF(UPPER(REPLACE(TRIM(s.stceg), ' ', '')), '')
                          THEN 'même TVA' END) AS critere
                FROM clean_data.ifs_fournisseurs_perimetre v
               WHERE v.numero_compte_ifs IS NOT NULL
                 AND LTRIM(v.numero_compte_fournisseur, '0') <> c.lifnr) v
       WHERE v.critere <> '') d ON TRUE
 ORDER BY COALESCE(a.nb_articles, 0) + COALESCE(o.nb_commandes, 0) DESC, 1
"""

# (colonne, libelle) : ordre de l'ecran et du rapport Excel
MANQUANTS_COLONNES = [
    ('numero_sap', 'N° fournisseur SAP'), ('nom', 'Nom'), ('date_creation', 'Date de création SAP'),
    ('pays', 'Pays'), ('ville', 'Ville'), ('siret', 'SIRET'), ('siren', 'SIREN'), ('tva', 'N° de TVA'),
    ('groupe_comptes', 'Groupe de comptes'), ('statut_sap', 'Statut SAP'),
    ('situation', 'Situation'),
    ('meme_identifiant', 'Même SIRET / SIREN / TVA dans le périmètre validé'),
    ('nb_articles', 'Articles sans autre fournisseur'), ('articles', 'Articles (site)'),
    ('nb_commandes', "Commandes d'achat ouvertes"), ('nb_lignes_commande', 'Lignes de commande'),
    ('derniere_commande', 'Dernière commande'), ('commandes', 'N° de commande'),
    ('nb_commandes_facturation', 'Commandes en facturation'), ('cause', 'Cause'),
    ('correction', 'Correction attendue'),
]


def _manquants():
    return db.session.execute(text(_MANQUANTS_SQL)).mappings().all()


@controles_blueprint.route('/fournisseurs-manquants', methods=['GET'])
@jwt_required()
def fournisseurs_manquants():
    """Bouton Generer : une ligne par fournisseur non exporte dont IFS aura besoin."""
    rows = _manquants()
    return jsonify({
        'rows': [{k: (v.isoformat() if hasattr(v, 'isoformat') else v) for k, v in r.items()} for r in rows],
        'colonnes': [{'key': k, 'label': lib} for k, lib in MANQUANTS_COLONNES],
        'stats': {'fournisseurs': len(rows), 'articles': sum(1 for r in rows if r['nb_articles']),
                  'meme_identifiant': sum(1 for r in rows if r['meme_identifiant']),
                  'commandes': sum(1 for r in rows if r['nb_commandes'] or r['nb_commandes_facturation'])},
        'calcule_le': datetime.now().isoformat(timespec='seconds'),
    })


@controles_blueprint.route('/fournisseurs-manquants/export.xlsx', methods=['GET'])
@jwt_required()
def export_fournisseurs_manquants():
    from openpyxl import Workbook

    rows = _manquants()
    db.session.commit()  # liberer la transaction de lecture avant la generation
    wb = Workbook()
    _feuille_tableau(wb.active, 'Fournisseurs manquants', MANQUANTS_COLONNES,
                     [tuple(r[k] for k, _ in MANQUANTS_COLONNES) for r in rows], set())
    return _envoyer(wb, 'fournisseurs_manquants')
