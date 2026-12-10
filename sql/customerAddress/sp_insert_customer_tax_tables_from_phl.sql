-- =====================================================
-- Procedure : clean_data.sp_insert_customer_tax_tables_from_phl()  (2026-12-10)
-- Aligne les 7 tables fiscales clients sur les adresses PHL
-- (vue clean_data.v_customer_address_phl : address_id 01, 02...).
-- A lancer apres sp_insert_customer_info_address_from_phl.
--
-- Dans PHL, SIREN / SIRET / TVA sont identiques sur toutes les adresses d'un
-- client : la fiscalite est celle du CLIENT. La ligne de l'adresse principale
-- deja chargee (address_id '1' ou '01', a defaut la premiere adresse chargee
-- du client) sert donc de modele :
--   par adresse       customer_tax_info, customer_delivery_tax_info,
--                     customer_document_tax_info
--                     -> modele recopie sur chaque adresse PHL
--   adresse 01 seule  customer_delivery_fee_code, customer_tax_free_tax_code,
--                     customer_del_tax_exempt
--                     -> modele rattache a l'adresse 01
-- customer_addr_tax_number est reconstruite depuis client_adresse_phl, pour
-- chaque adresse : SIREN, SIRET (SIREN + NIC, numeriques), TVA_<prefixe>
-- (EL -> GR) ; company, pays et indicateur repris du modele.
--
-- Perimetre : clients presents dans PHL et ayant une ligne modele ; les autres
-- clients sont conserves. id_client / mnemo_adresse renseignes. Relancable.
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_insert_customer_tax_tables_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    t        RECORD;
    v_cols   TEXT;
    v_del    INTEGER;
    v_ins    INTEGER;
BEGIN
    FOR t IN SELECT * FROM (VALUES
            ('customer_tax_info', FALSE), ('customer_delivery_tax_info', FALSE),
            ('customer_document_tax_info', FALSE), ('customer_addr_tax_number', FALSE),
            ('customer_delivery_fee_code', TRUE), ('customer_tax_free_tax_code', TRUE),
            ('customer_del_tax_exempt', TRUE)) x(nom, principale_seule)
    LOOP
        SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position)
          INTO v_cols
          FROM information_schema.columns
         WHERE table_schema = 'clean_data' AND table_name = t.nom
           AND column_name NOT IN ('address_id', 'id_client', 'mnemo_adresse');

        -- Modele : toutes les lignes de l'adresse principale ('1' ou '01') des
        -- clients PHL ; a defaut, celles de leur premiere adresse chargee.
        DROP TABLE IF EXISTS tmp_modele;
        EXECUTE format(
            'CREATE TEMP TABLE tmp_modele ON COMMIT DROP AS
             SELECT m.* FROM clean_data.%1$I m
              WHERE m.address_id = (
                    SELECT x.address_id FROM clean_data.%1$I x
                     WHERE x.customer_id = m.customer_id
                     ORDER BY (x.address_id IN (''1'', ''01'')) DESC,
                              length(x.address_id), x.address_id
                     LIMIT 1)
                AND EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                             WHERE v.customer_id = m.customer_id)', t.nom);

        EXECUTE format(
            'DELETE FROM clean_data.%I d
              WHERE EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                             WHERE v.customer_id = d.customer_id)', t.nom);
        GET DIAGNOSTICS v_del = ROW_COUNT;

        IF t.nom = 'customer_addr_tax_number' THEN
            INSERT INTO clean_data.customer_addr_tax_number (
                customer_id, address_id, company, supply_country, delivery_country,
                tax_id_type, tax_id_number, default_tax_id_number, default_tax_id_number_db,
                id_client, mnemo_adresse)
            SELECT v.customer_id, v.address_id, m.company, m.supply_country, m.delivery_country,
                   n.tax_id_type, n.tax_id_number, m.default_tax_id_number, m.default_tax_id_number_db,
                   v.id_client, v.mnemo_adresse
              FROM clean_data.v_customer_address_phl v
              JOIN raw_data.client_adresse_phl p ON TRIM(p.mnemo_adresse) = v.mnemo_adresse
              JOIN LATERAL (SELECT * FROM tmp_modele mm
                             WHERE mm.customer_id = v.customer_id LIMIT 1) m ON TRUE
             CROSS JOIN LATERAL (VALUES
                    ('SIREN', NULLIF(TRIM(p.siren), '')),
                    ('SIRET', CASE WHEN TRIM(p.siren) ~ '^[0-9]{9}$' AND TRIM(p.siret) ~ '^[0-9]{5}$' AND TRIM(p.siret) <> '00000'
                                   THEN TRIM(p.siren) || TRIM(p.siret) END),
                    ('TVA_' || REPLACE(UPPER(LEFT(TRIM(p.tva), 2)), 'EL', 'GR'),
                     NULLIF(UPPER(REPLACE(TRIM(p.tva), ' ', '')), ''))
             ) n(tax_id_type, tax_id_number)
             WHERE n.tax_id_number IS NOT NULL;
        ELSE
            EXECUTE format(
                'INSERT INTO clean_data.%1$I (%2$s, address_id, id_client, mnemo_adresse)
                 SELECT %3$s, v.address_id, v.id_client, v.mnemo_adresse
                   FROM tmp_modele m
                   JOIN clean_data.v_customer_address_phl v
                     ON v.customer_id = m.customer_id
                    AND (v.principale OR NOT %4$L::boolean)',
                t.nom, v_cols,
                (SELECT string_agg('m.' || c, ', ') FROM unnest(string_to_array(v_cols, ', ')) c),
                t.principale_seule);
        END IF;
        GET DIAGNOSTICS v_ins = ROW_COUNT;

        RAISE NOTICE '% : % supprimees, % inserees', t.nom, v_del, v_ins;
    END LOOP;
END;
$procedure$;

-- Controles (apres CALL) : aucune ligne fiscale sur une adresse inexistante
-- SELECT 'customer_tax_info', count(*) FROM clean_data.customer_tax_info t
--  WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_address a
--                     WHERE a.customer_id = t.customer_id AND a.address_id = t.address_id);
