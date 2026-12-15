-- =====================================================
-- 150 : ecran Finance > Clients, date d'arrete (2026-12-15)
--
-- Comme Fournisseurs et Articles : les clients crees dans SAP (KNA1-ERDAT) a
-- partir de la date d'arrete, absents du fichier des controleurs et non marques
-- pour suppression, sont ajoutes a clean_data.v_finance_client avec
-- source = 'SAP_NOUVEAU' (colonnes relues de KNA1 / KNB1 / KNVV, sans N° IFS).
-- Les clients du fichier ont source = 'FICHIER'.
-- Date : public.etl_default_values (clean_data.finance_client, date_arrete),
-- saisie dans l'ecran ; absente = aucun client SAP_NOUVEAU.
-- Rapprochement avec le fichier sur KNA1-KUNNR : numero SAP complete a 10
-- chiffres, ou numero S... / D... des clients AS400 (presents aussi dans KNA1).
--
-- Idempotent. Rollback : rejouer la vue de la migration 148.
-- =====================================================

BEGIN;

DROP VIEW IF EXISTS clean_data.v_finance_client;

CREATE VIEW clean_data.v_finance_client AS
SELECT
    CASE WHEN f.cle ~ '^[0-9]+$' THEN 'SAP' ELSE 'AS400' END AS origine,
    CASE WHEN f.source = 'FICHIER' AND f.cle !~ '^[0-9]+$' THEN NULL
         WHEN k.kunnr IS NULL THEN 'Absent de SAP'
         WHEN COALESCE(k.loevm, '') <> '' OR COALESCE(k.sperr, '') <> '' THEN 'Bloqué / supprimé'
         ELSE 'Trouvé' END AS statut_sap,
    f.source,
    f.ajout_en, f.type_presta,
    COALESCE(k.kunnr, f.kunnr) AS kunnr,
    f.cle, f.numero_ifs,
    CASE WHEN k.kunnr IS NULL THEN f.account_group ELSE NULLIF(k.ktokd, '') END AS account_group,
    f.vendor_number, f.code_tva_ifs, f.terme_reglement,
    CASE WHEN k.kunnr IS NULL THEN f.name_1 ELSE NULLIF(k.name1, '') END AS name_1,
    f.mnemonique,
    CASE WHEN k.kunnr IS NULL THEN f.name_2 ELSE NULLIF(k.name2, '') END AS name_2,
    CASE WHEN k.kunnr IS NULL THEN f.name_3 ELSE NULLIF(k.name3, '') END AS name_3,
    CASE WHEN k.kunnr IS NULL THEN f.name_4 ELSE NULLIF(k.name4, '') END AS name_4,
    CASE WHEN k.kunnr IS NULL THEN f.street ELSE NULLIF(k.stras, '') END AS street,
    CASE WHEN k.kunnr IS NULL THEN f.postal_code ELSE NULLIF(k.pstlz, '') END AS postal_code,
    CASE WHEN k.kunnr IS NULL THEN f.city ELSE NULLIF(k.ort01, '') END AS city,
    CASE WHEN k.kunnr IS NULL THEN f.country ELSE NULLIF(k.land1, '') END AS country,
    CASE WHEN k.kunnr IS NULL THEN f.region ELSE NULLIF(k.regio, '') END AS region,
    CASE WHEN k.kunnr IS NULL THEN f.search_term ELSE NULLIF(k.sortl, '') END AS search_term,
    CASE WHEN k.kunnr IS NULL THEN f.telephone ELSE NULLIF(k.telf1, '') END AS telephone,
    CASE WHEN k.kunnr IS NULL THEN f.fax ELSE NULLIF(k.telfx, '') END AS fax,
    CASE WHEN k.kunnr IS NULL THEN f.telephone_2 ELSE NULLIF(k.telf2, '') END AS telephone_2,
    CASE WHEN k.kunnr IS NULL THEN f.teletex ELSE NULLIF(k.teltx, '') END AS teletex,
    CASE WHEN k.kunnr IS NULL THEN f.telex ELSE NULLIF(k.telx1, '') END AS telex,
    CASE WHEN k.kunnr IS NULL THEN f.language ELSE NULLIF(k.spras, '') END AS language,
    CASE WHEN k.kunnr IS NULL THEN f.tax_number_1 ELSE NULLIF(k.stcd1, '') END AS tax_number_1,
    CASE WHEN k.kunnr IS NULL THEN f.tax_number_2 ELSE NULLIF(k.stcd2, '') END AS tax_number_2,
    CASE WHEN k.kunnr IS NULL THEN f.vat_number ELSE NULLIF(k.stceg, '') END AS vat_number,
    f.siren, f.email_demat, f.nom_plateforme, f.email_contact,
    CASE WHEN k.kunnr IS NULL THEN f.industry ELSE NULLIF(k.brsch, '') END AS industry,
    CASE WHEN k.kunnr IS NULL THEN f.created_on ELSE clean_data.finance_date_sap(k.erdat) END AS created_on,
    CASE WHEN k.kunnr IS NULL THEN f.created_by ELSE NULLIF(k.ernam, '') END AS created_by,
    CASE WHEN k.kunnr IS NULL THEN f.customer_classification ELSE NULLIF(k.kukla, '') END AS customer_classification,
    CASE WHEN k.kunnr IS NULL THEN f.order_block ELSE NULLIF(k.aufsd, '') END AS order_block,
    CASE WHEN k.kunnr IS NULL THEN f.delivery_block ELSE NULLIF(k.lifsd, '') END AS delivery_block,
    CASE WHEN k.kunnr IS NULL THEN f.billing_block ELSE NULLIF(k.faksd, '') END AS billing_block,
    CASE WHEN k.kunnr IS NULL THEN f.central_block ELSE NULLIF(k.sperr, '') END AS central_block,
    CASE WHEN k.kunnr IS NULL THEN f.deletion_flag ELSE NULLIF(k.loevm, '') END AS deletion_flag,
    CASE WHEN b.kunnr IS NULL THEN f.company_code ELSE b.bukrs END AS company_code,
    CASE WHEN b.kunnr IS NULL THEN f.reconciliation_account ELSE NULLIF(b.akont, '') END AS reconciliation_account,
    CASE WHEN b.kunnr IS NULL THEN f.payment_methods ELSE NULLIF(b.zwels, '') END AS payment_methods,
    CASE WHEN b.kunnr IS NULL THEN f.accounting_delete_flag ELSE NULLIF(b.loevm, '') END AS accounting_delete_flag,
    CASE WHEN b.kunnr IS NULL THEN f.accounting_created_on ELSE clean_data.finance_date_sap(b.erdat) END AS accounting_created_on,
    CASE WHEN b.kunnr IS NULL THEN f.accounting_created_by ELSE NULLIF(b.ernam, '') END AS accounting_created_by,
    CASE WHEN v.kunnr IS NULL THEN f.sales_organization ELSE v.vkorg END AS sales_organization,
    CASE WHEN v.kunnr IS NULL THEN f.distribution_channel ELSE NULLIF(v.vtweg, '') END AS distribution_channel,
    CASE WHEN v.kunnr IS NULL THEN f.division ELSE NULLIF(v.spart, '') END AS division,
    CASE WHEN v.kunnr IS NULL THEN f.customer_group ELSE NULLIF(v.kdgrp, '') END AS customer_group,
    CASE WHEN v.kunnr IS NULL THEN f.sales_district ELSE NULLIF(v.bzirk, '') END AS sales_district,
    CASE WHEN v.kunnr IS NULL THEN f.pricing_procedure ELSE NULLIF(v.kalks, '') END AS pricing_procedure,
    CASE WHEN v.kunnr IS NULL THEN f.incoterms_1 ELSE NULLIF(v.inco1, '') END AS incoterms_1,
    CASE WHEN v.kunnr IS NULL THEN f.incoterms_2 ELSE NULLIF(v.inco2, '') END AS incoterms_2,
    CASE WHEN v.kunnr IS NULL THEN f.sales_delivery_block ELSE NULLIF(v.lifsd, '') END AS sales_delivery_block,
    CASE WHEN v.kunnr IS NULL THEN f.sales_billing_block ELSE NULLIF(v.faksd, '') END AS sales_billing_block,
    CASE WHEN v.kunnr IS NULL THEN f.sales_order_block ELSE NULLIF(v.aufsd, '') END AS sales_order_block,
    CASE WHEN v.kunnr IS NULL THEN f.sales_delete_flag ELSE NULLIF(v.loevm, '') END AS sales_delete_flag,
    CASE WHEN v.kunnr IS NULL THEN f.sales_created_on ELSE clean_data.finance_date_sap(v.erdat) END AS sales_created_on,
    CASE WHEN v.kunnr IS NULL THEN f.sales_created_by ELSE NULLIF(v.ernam, '') END AS sales_created_by,
    f.numero_adresse, f.association_number
FROM (
    SELECT fc.*, 'FICHIER'::text AS source FROM clean_data.finance_client fc
    UNION ALL
    -- Clients crees dans SAP a partir de la date d'arrete, absents du fichier, non supprimes
    SELECT (jsonb_populate_record(NULL::clean_data.finance_client, jsonb_build_object(
               'cle', CASE WHEN n.kunnr ~ '^[0-9]+$' THEN ltrim(n.kunnr, '0') ELSE n.kunnr END,
               'kunnr', n.kunnr))).*,
           'SAP_NOUVEAU'
      FROM (SELECT DISTINCT ON (kunnr) kunnr, erdat, loevm FROM raw_data.kna1 ORDER BY kunnr, mandt) n
     WHERE n.erdat ~ '^[0-9]{8}$'
       AND n.erdat >= to_char(NULLIF(TRIM(public.get_default_value(
               'clean_data.finance_client', 'date_arrete')), '')::date, 'YYYYMMDD')
       AND COALESCE(n.loevm, '') = ''
       AND NOT EXISTS (SELECT 1 FROM clean_data.finance_client fc
                        WHERE n.kunnr IN (fc.kunnr, fc.cle, lpad(fc.cle, 10, '0')))
) f
-- KNA1 porte quelques doublons de mandant : une ligne par client
LEFT JOIN (SELECT DISTINCT ON (kunnr) * FROM raw_data.kna1 ORDER BY kunnr, mandt) k
       ON (f.cle ~ '^[0-9]+$' AND k.kunnr = lpad(f.cle, 10, '0'))
       OR (f.source = 'SAP_NOUVEAU' AND k.kunnr = f.kunnr)
-- Plusieurs societes / organisations commerciales par client : celle du fichier d'abord
LEFT JOIN LATERAL (SELECT * FROM raw_data.knb1 x WHERE x.kunnr = k.kunnr
                    ORDER BY (x.bukrs IS NOT DISTINCT FROM f.company_code) DESC, x.bukrs LIMIT 1) b ON TRUE
LEFT JOIN LATERAL (SELECT * FROM raw_data.knvv x WHERE x.kunnr = k.kunnr
                    ORDER BY (x.vkorg IS NOT DISTINCT FROM f.sales_organization) DESC,
                             (x.vtweg IS NOT DISTINCT FROM f.distribution_channel) DESC,
                             (x.spart IS NOT DISTINCT FROM f.division) DESC, x.vkorg LIMIT 1) v ON TRUE;

COMMENT ON VIEW clean_data.v_finance_client IS
'Ecran Finance > Clients : fichier des controleurs (FICHIER) + clients crees dans SAP depuis la date d''arrete (SAP_NOUVEAU) ; colonnes SAP relues de KNA1/KNB1/KNVV.';

COMMIT;
