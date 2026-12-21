-- =====================================================
-- Procedure : clean_data.sp_insert_customer_info_address_from_phl()  (2026-12-10)
-- Alimente clean_data.customer_info_address depuis les adresses PHL
-- (vue clean_data.v_customer_address_phl = client_adresse_phl x customer_info).
--
-- Perimetre : seuls les clients ayant des adresses PHL sont remplaces
-- (DELETE puis INSERT) ; les autres clients gardent leurs adresses actuelles.
-- Nom de l'adresse = nom du client (customer_info.name, nom 1), pas le nom PHL
-- du site (decision 2026-12-22). Relancable.
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_insert_customer_info_address_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_del INTEGER;
    v_ins INTEGER;
BEGIN
    DELETE FROM clean_data.customer_info_address a
     WHERE EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                    WHERE v.customer_id = a.customer_id);
    GET DIAGNOSTICS v_del = ROW_COUNT;

    INSERT INTO clean_data.customer_info_address (
        customer_id, address_id, name, address, ean_location,
        valid_from, valid_to, party, address_lov, default_domain,
        country_db, party_type, party_type_db, secondary_contact, primary_contact,
        address1, address2, zip_code, city, state, county, jurisdiction_code,
        id_client, mnemo_adresse
    )
    SELECT
        v.customer_id,
        v.address_id,
        -- Nom = nom du client (nom 1) sur toutes les adresses (decision Samir 2026-12-22)
        LEFT(COALESCE(ci.name, v.nom), 100),
        CONCAT_WS(' ', v.adresse, v.adresse_suite, v.code_postal, v.ville),
        public.get_default_value('clean_data.customer_info_address', 'ean_location'),
        COALESCE(public.get_default_value('clean_data.customer_info_address', 'valid_from')::date,
                 ci.creation_date),
        public.get_default_value('clean_data.customer_info_address', 'valid_to')::date,
        v.customer_id,
        CONCAT_WS(', ', v.adresse, v.ville, v.code_postal),
        -- Adresse principale ('01') = adresse par defaut.
        COALESCE(public.get_default_value('clean_data.customer_info_address', 'default_domain'),
                 CASE WHEN v.principale THEN 'TRUE' ELSE 'FALSE' END),
        v.country_db,
        public.get_default_value('clean_data.customer_info_address', 'party_type'),
        public.get_default_value('clean_data.customer_info_address', 'party_type_db'),
        public.get_default_value('clean_data.customer_info_address', 'secondary_contact'),
        public.get_default_value('clean_data.customer_info_address', 'primary_contact'),
        LEFT(v.adresse, 35),
        LEFT(v.adresse_suite, 35),
        LEFT(v.code_postal, 35),
        LEFT(v.ville, 35),
        -- Departement francais reconstitue depuis le code postal.
        CASE WHEN v.country_db = 'FR' AND v.code_postal ~ '^[0-9]{5}$' THEN LEFT(v.code_postal, 2) END,
        CASE WHEN v.country_db = 'FR' AND v.code_postal ~ '^[0-9]{5}$' THEN LEFT(v.code_postal, 2) END,
        public.get_default_value('clean_data.customer_info_address', 'jurisdiction_code'),
        v.id_client,
        v.mnemo_adresse
    FROM clean_data.v_customer_address_phl v
    JOIN clean_data.customer_info ci ON ci.customer_id = v.customer_id;
    GET DIAGNOSTICS v_ins = ROW_COUNT;

    RAISE NOTICE 'customer_info_address PHL : % supprimees, % inserees', v_del, v_ins;
END;
$procedure$;

-- Controles (apres CALL) :
-- SELECT count(*), count(DISTINCT customer_id) FROM clean_data.customer_info_address;
-- SELECT a.* FROM clean_data.customer_info_address a
--   JOIN clean_data.customer_info c USING (customer_id)
--  WHERE TRIM(c.cf_legacy_customer_as400_mn) = 'ALFATRA' ORDER BY address_id;
