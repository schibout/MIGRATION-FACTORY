-- =====================================================
-- Procedure : clean_data.sp_insert_customer_info_address_type_from_phl()  (2026-12-10)
-- Alimente clean_data.customer_info_address_type pour les adresses PHL
-- (vue clean_data.v_customer_address_phl, meme numerotation que
-- sp_insert_customer_info_address_from_phl).
--
-- Regle (reprise des donnees en place) :
--   adresse 01         -> DELIVERY, INVOICE, PAY, PRIMARY, SECONDARY, VISIT
--                         def_address = TRUE
--   autres adresses    -> DELIVERY, INVOICE, def_address = FALSE
-- default_domain : valeur d'ecran (FALSE au 2026-12-10).
--
-- Perimetre : les types des clients presents dans PHL sont remplaces ; les
-- autres clients sont conserves. Relancable.
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_insert_customer_info_address_type_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_del INTEGER;
    v_ins INTEGER;
BEGIN
    DELETE FROM clean_data.customer_info_address_type t
     WHERE EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                    WHERE v.customer_id = t.customer_id);
    GET DIAGNOSTICS v_del = ROW_COUNT;

    INSERT INTO clean_data.customer_info_address_type (
        customer_id, address_id, address_type_code_db, party, def_address, default_domain,
        id_client, mnemo_adresse
    )
    SELECT
        v.customer_id,
        v.address_id,
        t.code,
        v.customer_id,
        CASE WHEN v.principale THEN 'TRUE' ELSE 'FALSE' END,
        public.get_default_value('clean_data.customer_info_address_type', 'default_domain'),
        v.id_client,
        v.mnemo_adresse
    FROM clean_data.v_customer_address_phl v
    JOIN (VALUES ('DELIVERY', FALSE), ('INVOICE', FALSE), ('PAY', TRUE),
                 ('PRIMARY', TRUE), ('SECONDARY', TRUE), ('VISIT', TRUE)) t(code, principale_seule)
      ON v.principale OR NOT t.principale_seule;
    GET DIAGNOSTICS v_ins = ROW_COUNT;

    RAISE NOTICE 'customer_info_address_type PHL : % supprimees, % inserees', v_del, v_ins;
END;
$procedure$;

-- Controles (apres CALL) :
-- Une seule adresse par defaut par client et par type :
-- SELECT customer_id, address_type_code_db FROM clean_data.customer_info_address_type
--  WHERE upper(def_address) = 'TRUE' GROUP BY 1, 2 HAVING count(*) > 1;
-- Toute adresse typee existe :
-- SELECT count(*) FROM clean_data.customer_info_address_type t WHERE NOT EXISTS (
--   SELECT 1 FROM clean_data.customer_info_address a
--    WHERE a.customer_id = t.customer_id AND a.address_id = t.address_id);
