-- =====================================================
-- Procedure : clean_data.sp_insert_cust_ord_customer_address_from_phl()  (2026-12-10)
-- Alimente clean_data.cust_ord_customer_address (parametres de commande par
-- adresse : incoterm, mode d'expedition...) pour les adresses PHL
-- (vue clean_data.v_customer_address_phl, addr_no = address_id 01, 02...).
--
-- Modele : la ligne deja chargee du client (adresse principale '1' / '01',
-- a defaut la premiere), recopiee sur chaque adresse PHL. L'adresse PHL
-- impose ensuite son incoterm (delivery_terms) et son code transport
-- (ship_via_code) ; a defaut, valeurs du modele.
--
-- Perimetre : clients presents dans PHL ; les autres sont conserves.
-- id_client / mnemo_adresse renseignes. Relancable.
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_insert_cust_ord_customer_address_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_del INTEGER;
    v_ins INTEGER;
BEGIN
    CREATE TEMP TABLE tmp_modele_coca ON COMMIT DROP AS
    SELECT DISTINCT ON (c.customer_no) c.*
      FROM clean_data.cust_ord_customer_address c
     WHERE EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                    WHERE v.customer_id = c.customer_no)
     ORDER BY c.customer_no, (c.addr_no IN ('1', '01')) DESC, length(c.addr_no), c.addr_no;

    DELETE FROM clean_data.cust_ord_customer_address c
     WHERE EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                    WHERE v.customer_id = c.customer_no);
    GET DIAGNOSTICS v_del = ROW_COUNT;

    INSERT INTO clean_data.cust_ord_customer_address (
        customer_no, addr_no, delivery_terms, district_code, region_code, ship_via_code,
        contact, route_id, delivery_time, intrastat_exempt, intrastat_exempt_db,
        shipment_uncon_struct, shipment_uncon_struct_db, del_terms_location,
        cust_calendar_id, shipment_type, created_at, updated_at,
        id_client, mnemo_adresse
    )
    SELECT
        m.customer_no,
        v.address_id,
        COALESCE(NULLIF(UPPER(TRIM(p.incoterm)), ''), m.delivery_terms),
        m.district_code,
        m.region_code,
        COALESCE(NULLIF(TRIM(p.code_transport), ''), m.ship_via_code),
        m.contact, m.route_id, m.delivery_time, m.intrastat_exempt, m.intrastat_exempt_db,
        m.shipment_uncon_struct, m.shipment_uncon_struct_db, m.del_terms_location,
        m.cust_calendar_id, m.shipment_type, NOW(), NOW(),
        v.id_client,
        v.mnemo_adresse
    FROM tmp_modele_coca m
    JOIN clean_data.v_customer_address_phl v ON v.customer_id = m.customer_no
    JOIN raw_data.client_adresse_phl p ON TRIM(p.mnemo_adresse) = v.mnemo_adresse;
    GET DIAGNOSTICS v_ins = ROW_COUNT;

    DROP TABLE tmp_modele_coca;
    RAISE NOTICE 'cust_ord_customer_address PHL : % supprimees, % inserees', v_del, v_ins;
END;
$procedure$;

-- Controle (apres CALL) : toute adresse de commande existe
-- SELECT count(*) FROM clean_data.cust_ord_customer_address c WHERE NOT EXISTS (
--   SELECT 1 FROM clean_data.customer_info_address a
--    WHERE a.customer_id = c.customer_no AND a.address_id = c.addr_no);
