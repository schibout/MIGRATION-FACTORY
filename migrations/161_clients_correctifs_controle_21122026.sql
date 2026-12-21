-- =====================================================================
-- Migration 161 (one-shot, 2026-12-22) : correctifs de l'export clients IFS
-- suite au controle de Jean-Pierre du 21/12/2026 (export du 18/12).
--
-- CAUSE DU DECALAGE (bloquant) : raw_data.file_customer empile le fichier du
-- 01/09 et celui du 28/10, dans lequel 5 numeros IFS ont ete reattribues :
--   700700 BIC Clichy -> BIC IBERIA     700894 BIC IBERIA -> CARCANO
--   700895 SOGELEASE  -> AMAG (SOGELEASE = 750791)
--   700896 KONE       -> LAMINAZIONE SOTTILE (KONE = 750792)
--   700897 BASIS      -> ALTEO (BASIS = 750793)
-- customer_info suit le fichier du 28/10, mais cus_payment_address,
-- customer_del_tax_exempt et customer_tax_free_tax_code datent du run du
-- 02/09 (conserves tels quels le 10/12) : ils portaient l'ancien client.
-- Les procedures PHL recopient la ligne existante comme modele : corriger
-- ces lignes en place est durable.
--
-- Tables regenerees depuis les fichiers PHL (customer_info_address,
-- e-mails PHL de cus_comm_method) : la correction tient jusqu'au prochain
-- run PHL ; la corriger aussi dans le fichier PHL.
--
-- Transactionnel : un controle en echec annule tout. Relancable.
-- =====================================================================
BEGIN;

-- ---------------------------------------------------------------------
-- 1. Decalage 700700 / 700894-700897, et 750791-750793 absents
-- ---------------------------------------------------------------------

-- 1a. CARCANO (700894) : N° de TVA SAP (KNA1-STCEG de S0001976)
INSERT INTO clean_data.customer_addr_tax_number
       (customer_id, address_id, company, supply_country, delivery_country,
        tax_id_type, tax_id_number, default_tax_id_number_db)
SELECT ci.customer_id, '01', 'TRIMET', 'FR', '*', 'TVA_' || left(k.stceg, 2), k.stceg, 'FALSE'
  FROM clean_data.customer_info ci
  JOIN raw_data.kna1 k ON k.kunnr = ci.cf_legacy_customer_sap_id
 WHERE ci.customer_id = '700894' AND COALESCE(TRIM(k.stceg), '') <> ''
   AND NOT EXISTS (SELECT 1 FROM clean_data.customer_addr_tax_number t
                    WHERE t.customer_id = ci.customer_id AND t.tax_id_type LIKE 'TVA%');

-- 1b. Adresse de paiement : libelle du bon client, compte fictif du pays
UPDATE clean_data.cus_payment_address p
   SET description = concat_ws(' - ', ci.name, a.city),
       account = COALESCE((SELECT min(p2.account)
                             FROM clean_data.cus_payment_address p2
                             JOIN clean_data.customer_info c2 ON c2.customer_id = p2.identity
                            WHERE c2.country_db = ci.country_db
                              AND p2.identity NOT IN ('700700','700894','700895','700896','700897')
                              AND p2.account ~ '^[A-Z]{2}[0-9]{2}0+$'), p.account),
       updated_at = now()
  FROM clean_data.customer_info ci
  LEFT JOIN clean_data.customer_info_address a ON a.customer_id = ci.customer_id AND a.address_id = '01'
 WHERE p.identity = ci.customer_id
   AND p.identity IN ('700700','700894','700895','700896','700897');

-- 1c. Exoneration : reconstruite pour les 8 clients depuis leur N° de TVA
DELETE FROM clean_data.customer_del_tax_exempt
 WHERE customer_id IN ('700700','700894','700895','700896','700897','750791','750792','750793');

INSERT INTO clean_data.customer_del_tax_exempt
       (customer_id, address_id, company, supply_country, tax_exemption_cert_no,
        certification_jurisdiction, exempt_certificate_type_db, certificate_amount,
        id_client, mnemo_adresse)
SELECT ci.customer_id, '01', 'TRIMET', 'FR', t.tax_id_number, ci.country_db,
       'BLANKET CERTIFICATE', 0, a.id_client, a.mnemo_adresse
  FROM clean_data.customer_info ci
  JOIN clean_data.customer_info_address a ON a.customer_id = ci.customer_id AND a.address_id = '01'
  JOIN LATERAL (SELECT tax_id_number FROM clean_data.customer_addr_tax_number t
                 WHERE t.customer_id = ci.customer_id AND t.tax_id_type LIKE 'TVA%'
                 ORDER BY t.address_id LIMIT 1) t ON TRUE
 WHERE ci.customer_id IN ('700700','700894','700895','700896','700897','750791','750792','750793');

-- 1d. Code d'exoneration TVA : 750791-750793 absents (copie du modele GOODS/SERVICE)
INSERT INTO clean_data.customer_tax_free_tax_code
       (customer_id, address_id, company, supply_country, delivery_type, vat_free_vat_code)
SELECT n.id, '01', m.company, 'FR', m.delivery_type, m.vat_free_vat_code
  FROM (VALUES ('750791'), ('750792'), ('750793')) n(id)
 CROSS JOIN clean_data.customer_tax_free_tax_code m
 WHERE m.customer_id = '700897'
   AND NOT EXISTS (SELECT 1 FROM clean_data.customer_tax_free_tax_code x WHERE x.customer_id = n.id);

-- 1e. Langue : code SAP 'E' (anglais) charge en 'es' -> 'en'
UPDATE clean_data.customer_info ci
   SET default_language_db = 'en'
  FROM (SELECT DISTINCT ON (nouveau_compte_ifs) nouveau_compte_ifs, language
          FROM raw_data.file_customer
         ORDER BY nouveau_compte_ifs, loaded_at DESC NULLS LAST, raw_id DESC) f
 WHERE f.nouveau_compte_ifs = ci.customer_id
   AND TRIM(f.language) = 'E' AND ci.default_language_db = 'es';

-- ---------------------------------------------------------------------
-- 2. Pays de fourniture = pays de TRIMET (FR), comme customer_delivery_tax_info
--    (505/505 lignes en FR). Sinon IFS rejette l'exoneration
--    (CustomerDeliveryTaxInfo.FND_RECORD_NOT_EXIST) : 70 lignes concernees.
-- ---------------------------------------------------------------------
UPDATE clean_data.customer_del_tax_exempt SET supply_country = 'FR' WHERE supply_country <> 'FR';
UPDATE clean_data.customer_del_tax_exempt SET certification_jurisdiction = 'CH'
 WHERE certification_jurisdiction = 'SZ';                       -- 700760 BRUGG
UPDATE clean_data.customer_tax_free_tax_code SET supply_country = 'FR' WHERE supply_country <> 'FR';

-- NO_CERT : N° de TVA du client s'il est du pays du client, sinon pas d'exoneration
UPDATE clean_data.customer_del_tax_exempt e
   SET tax_exemption_cert_no = t.tax_id_number
  FROM clean_data.customer_info ci,
       LATERAL (SELECT tax_id_number FROM clean_data.customer_addr_tax_number t
                 WHERE t.customer_id = ci.customer_id AND t.tax_id_type LIKE 'TVA%'
                 ORDER BY t.address_id LIMIT 1) t
 WHERE e.tax_exemption_cert_no = 'NO_CERT' AND ci.customer_id = e.customer_id
   AND left(t.tax_id_number, 2) = ci.country_db;                 -- 700460 CHE103953405
DELETE FROM clean_data.customer_del_tax_exempt WHERE tax_exemption_cert_no = 'NO_CERT';  -- 700470

-- ---------------------------------------------------------------------
-- 3. 700220 CONSTELLIUM MONTREUIL JUIGNE : France, caractere corrompu
-- ---------------------------------------------------------------------
UPDATE clean_data.customer_info SET country_db = 'FR' WHERE customer_id = '700220' AND country_db = 'CH';
UPDATE clean_data.customer_info_address
   SET country_db = 'FR',
       name = replace(name, 'Juign#', 'Juigné'),
       address = replace(address, 'Juign#', 'Juigné')
 WHERE customer_id = '700220' AND address_id = '01';

-- Nom de toutes les adresses = nom du client (nom 1) ; aussi dans
-- sp_insert_customer_info_address_from_phl pour les prochains runs
UPDATE clean_data.customer_info_address a SET name = left(ci.name, 100)
  FROM clean_data.customer_info ci
 WHERE ci.customer_id = a.customer_id AND a.name IS DISTINCT FROM left(ci.name, 100);

-- ---------------------------------------------------------------------
-- 4. Moyens de communication
-- ---------------------------------------------------------------------
-- E-mails : points doubles, nom de l'expediteur avant l'adresse
UPDATE clean_data.cus_comm_method SET value = regexp_replace(value, '\.{2,}', '.', 'g'), updated_at = now()
 WHERE method_id_db = 'E_MAIL' AND value ~ '\.\.';
UPDATE clean_data.cus_comm_method SET value = substring(value FROM '<([^<>@ ]+@[^<> ]+)>'), updated_at = now()
 WHERE method_id_db = 'E_MAIL' AND value ~ '<[^<>@ ]+@[^<> ]+>';

-- Telephones tronques par SAP (KNA1-TELF1 '...') : numero complet de ADR2,
-- seulement s'il prolonge le debut tronque et reste un numero plausible (<= 15 chiffres)
UPDATE clean_data.cus_comm_method c
   SET value = a.tel_number, updated_at = now()
  FROM clean_data.customer_info ci
  JOIN raw_data.kna1 k ON k.kunnr = CASE WHEN ci.cf_legacy_customer_sap_id ~ '^[0-9]+$'
                                         THEN lpad(ci.cf_legacy_customer_sap_id, 10, '0')
                                         ELSE ci.cf_legacy_customer_sap_id END
  JOIN raw_data.adr2 a ON a.addrnumber = k.adrnr AND a.flgdefault = 'X'
 WHERE c.identity = ci.customer_id
   AND c.method_id_db = 'PHONE' AND c.value LIKE '%...'
   AND length(regexp_replace(a.tel_number, '\D', '', 'g')) <= 15
   AND regexp_replace(a.tel_number, '\D', '', 'g')
       LIKE regexp_replace(rtrim(c.value, '.'), '\D', '', 'g') || '%';

-- ---------------------------------------------------------------------
-- 5. Forme
-- ---------------------------------------------------------------------
-- Date de creation : KNA1-ERDAT du client SAP d'origine (50 clients)
UPDATE clean_data.customer_info ci
   SET creation_date = to_date(k.erdat, 'YYYYMMDD')
  FROM raw_data.kna1 k
 WHERE ci.creation_date IS NULL
   AND k.kunnr = CASE WHEN ci.cf_legacy_customer_sap_id ~ '^[0-9]+$'
                      THEN lpad(ci.cf_legacy_customer_sap_id, 10, '0')
                      ELSE ci.cf_legacy_customer_sap_id END
   AND k.erdat ~ '^[0-9]{8}$' AND k.erdat <> '00000000';

-- Code postal saisi dans la ville (700400/05 et /06, fichier PHL)
UPDATE clean_data.customer_info_address SET zip_code = TRIM(city)
 WHERE COALESCE(TRIM(zip_code), '') = '' AND TRIM(city) ~ '^[0-9]{4,5}$';

-- Booleens : TRUE / FALSE en majuscules (FndBoolean), dans les 19 tables exportees
DO $$
DECLARE r RECORD; n INTEGER;
BEGIN
    FOR r IN
        SELECT c.table_name, c.column_name
          FROM information_schema.columns c
          JOIN public.etl_export_queries q ON q.table_schema = c.table_schema AND q.table_name = c.table_name
         WHERE c.table_schema = 'clean_data' AND q.category = 'customer' AND q.is_active
           AND c.data_type IN ('character varying', 'text')
    LOOP
        EXECUTE format('UPDATE clean_data.%1$I SET %2$I = upper(%2$I)
                         WHERE upper(%2$I) IN (''TRUE'', ''FALSE'') AND %2$I <> upper(%2$I)
                           AND NOT EXISTS (SELECT 1 FROM clean_data.%1$I x
                                            WHERE x.%2$I IS NOT NULL AND x.%2$I <> ''''
                                              AND upper(x.%2$I) NOT IN (''TRUE'', ''FALSE''))',
                       r.table_name, r.column_name);
        GET DIAGNOSTICS n = ROW_COUNT;
        IF n > 0 THEN RAISE NOTICE 'booleens %.% : %', r.table_name, r.column_name, n; END IF;
    END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- 6. Controles : un echec annule toute la migration
-- ---------------------------------------------------------------------
DO $$
DECLARE v TEXT;
BEGIN
    -- Libelle de paiement et exoneration du bon client
    SELECT string_agg(p.identity, ',') INTO v
      FROM clean_data.cus_payment_address p JOIN clean_data.customer_info ci ON ci.customer_id = p.identity
     WHERE p.identity IN ('700700','700894','700895','700896','700897')
       AND p.description NOT LIKE ci.name || '%';
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Libelle de paiement d''un autre client : %', v; END IF;

    SELECT string_agg(e.customer_id, ',') INTO v
      FROM clean_data.customer_del_tax_exempt e
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_addr_tax_number t
                        WHERE t.customer_id = e.customer_id AND t.tax_id_number = e.tax_exemption_cert_no)
       AND e.customer_id IN ('700700','700894','700895','700896','700897','750791','750792','750793');
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Exoneration sans le N° de TVA du client : %', v; END IF;

    SELECT string_agg(id, ',') INTO v
      FROM unnest(ARRAY['700700','700894','700895','700896','700897','750791','750792','750793']) id
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_del_tax_exempt e WHERE e.customer_id = id)
        OR NOT EXISTS (SELECT 1 FROM clean_data.customer_tax_free_tax_code e WHERE e.customer_id = id);
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Client sans exoneration : %', v; END IF;

    -- Chaque exoneration a sa ligne customer_delivery_tax_info (meme pays de fourniture)
    SELECT string_agg(e.customer_id || '/' || e.address_id, ',') INTO v
      FROM clean_data.customer_del_tax_exempt e
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_delivery_tax_info d
                        WHERE d.customer_id = e.customer_id AND d.address_id = e.address_id
                          AND d.company = e.company AND d.supply_country_db = e.supply_country);
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Exoneration sans customer_delivery_tax_info : %', v; END IF;

    -- Pas de doublon de cle
    IF EXISTS (SELECT 1 FROM clean_data.customer_del_tax_exempt
                GROUP BY customer_id, address_id, company, supply_country HAVING count(*) > 1)
    OR EXISTS (SELECT 1 FROM clean_data.customer_tax_free_tax_code
                GROUP BY customer_id, address_id, company, supply_country, delivery_type HAVING count(*) > 1)
    THEN RAISE EXCEPTION 'Doublon de cle dans les tables d''exoneration'; END IF;

    -- Regle des adresses : 01 = premiere (code PHL 01), puis 02, 03... dans l'ordre alphabetique
    SELECT string_agg(DISTINCT customer_id, ',') INTO v FROM (
        SELECT customer_id, address_id,
               lpad(row_number() OVER (PARTITION BY customer_id
                       ORDER BY (COALESCE(id_client, '') IN ('1', '01')) DESC, id_client, address_id)::text, 2, '0') attendu
          FROM clean_data.customer_info_address) a
     WHERE length(address_id) <= 2 AND address_id <> attendu;
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Numerotation des adresses hors regle : %', v; END IF;

    -- 01 = adresse de facturation / document (INVOICE) par defaut de chaque client
    SELECT string_agg(ci.customer_id, ',') INTO v FROM clean_data.customer_info ci
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_address_type t
                        WHERE t.customer_id = ci.customer_id AND t.address_id = '01'
                          AND t.address_type_code_db = 'INVOICE' AND upper(t.def_address) = 'TRUE');
    IF v IS NOT NULL THEN RAISE EXCEPTION 'Client sans 01 en facturation par defaut : %', v; END IF;
END $$;

COMMIT;
