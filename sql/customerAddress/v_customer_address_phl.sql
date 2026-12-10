-- =====================================================
-- Vue : clean_data.v_customer_address_phl  (2026-12-10)
-- Adresses PHL rapprochees des clients IFS : 1 ligne = 1 adresse a charger.
-- Sert de table de correspondance (mnemo_adresse, id_client) -> (customer_id,
-- address_id) pour TOUTES les tables clients portant un address_id.
--
-- Source  : raw_data.client_adresse_phl (rechargee le 2026-12-09)
--           mnemo = code client PHL, mnemo_adresse = mnemo || '-' || code
--           d'adresse ('01' = adresse principale, 1 seule par mnemo).
--           Le code est lu dans mnemo_adresse, pas dans la colonne dediee :
--           son nom change selon les chargements (id_adresse / id_client) et
--           le code 'NA' (ESSEX-NA) y est lu comme NULL a l'import.
-- Client  : clean_data.customer_info.cf_legacy_customer_as400_mn = mnemo.
--           4 mnemos portent 2 clients IFS : un seul client par mnemo, le plus
--           petit customer_id (decision du 2026-12-10 : ALUDIUM -> 700540,
--           750220 = ALUDIUM France SAS reste hors PHL).
-- Numero  : les adresses IFS sont numerotees 01, 02, 03... par client :
--           '01' reste 01, puis les autres codes PHL (AL, RO...) dans l'ordre
--           alphabetique. Le code PHL d'origine est garde dans id_client et
--           mnemo_adresse, colonnes stockees dans les tables clients IFS.
-- =====================================================

CREATE OR REPLACE VIEW clean_data.v_customer_address_phl AS
WITH p AS (
    SELECT p.*,
           NULLIF(substring(TRIM(p.mnemo_adresse) FROM length(TRIM(p.mnemo)) + 2), '') AS code
      FROM raw_data.client_adresse_phl p
),
q AS (
    SELECT p.*, ci.customer_id,
           ROW_NUMBER() OVER (PARTITION BY ci.customer_id
                              ORDER BY (p.code = '01') DESC, p.code, p.raw_id) AS num
      FROM p
      JOIN (SELECT DISTINCT ON (TRIM(cf_legacy_customer_as400_mn))
                   TRIM(cf_legacy_customer_as400_mn) AS mnemo, customer_id
              FROM clean_data.customer_info
             ORDER BY TRIM(cf_legacy_customer_as400_mn), customer_id) ci
        ON ci.mnemo = TRIM(p.mnemo)
)
SELECT
    p.customer_id,
    -- Au moins 2 chiffres, sans troncature : TRIMACH a 171 adresses (100, 101...).
    LPAD(p.num::TEXT, GREATEST(2, LENGTH(p.num::TEXT)), '0') AS address_id,
    TRIM(p.mnemo)                         AS mnemo,
    p.code                                AS id_client,      -- code d'adresse PHL
    COALESCE(p.code = '01', FALSE)        AS principale,
    NULLIF(TRIM(p.nom), '')               AS nom,
    NULLIF(TRIM(p.adresse), '')           AS adresse,
    NULLIF(TRIM(p.adresse_suite), '')     AS adresse_suite,
    NULLIF(TRIM(p.code_postal), '')       AS code_postal,
    NULLIF(TRIM(p.ville), '')             AS ville,
    NULLIF(TRIM(p.pays), '')              AS pays,
    -- id_ville porte le code pays ISO 2. Anomalies source corrigees :
    -- REPUBLIQUE TCHEQUE sans code, COTE D'IVOIRE codee FR.
    CASE UPPER(TRIM(p.pays))
        WHEN 'REPUBLIQUE TCHEQUE' THEN 'CZ'
        WHEN 'COTE D''IVOIRE'     THEN 'CI'
        ELSE NULLIF(UPPER(TRIM(p.id_ville)), '')
    END                                   AS country_db,
    p.raw_id,
    -- Cle commune aux tables PHL (client_mail_phl...) : mnemo || '-' || code.
    TRIM(p.mnemo_adresse)                 AS mnemo_adresse
FROM q p;

-- Controles
-- SELECT count(*), count(DISTINCT customer_id) FROM clean_data.v_customer_address_phl;
-- Une seule adresse 01 par client, et c'est le code PHL '01' :
-- SELECT * FROM clean_data.v_customer_address_phl WHERE (address_id = '01') <> principale;
