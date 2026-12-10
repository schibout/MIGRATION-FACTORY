-- =====================================================
-- Procedure : clean_data.sp_insert_customer_info_address_type_from_phl()  (2026-12-10)
-- Alimente clean_data.customer_info_address_type pour les adresses PHL
-- (vue clean_data.v_customer_address_phl, meme numerotation que
-- sp_insert_customer_info_address_from_phl).
--
-- Source des types : raw_data."client_adresseType_phl"
--   customer_id = mnemo, address_id = code d'adresse PHL,
--   address_type_code_db = DELIVERY ('Delivery') ou INVOICE ('Document').
--   Constat 2026-12-10 : INVOICE toujours sur '01', DELIVERY jamais sur '01'.
-- Repli (adresse absente de la table des types : ACOME, CORALIU, NKT,
--   MANFISA-M2, TRIMACH-VS, ESSEX-NA dont le code 'NA' est lu comme NULL) :
--   meme schema que PHL, 01 -> INVOICE, autres adresses -> DELIVERY.
-- Adresse 01 : recoit en plus PAY, PRIMARY, SECONDARY, VISIT (absents de PHL),
--   et DELIVERY si le client n'a aucune adresse de livraison.
--
-- Adresse par defaut : PHL met def_address = TRUE partout, il ne departage
-- rien. Une seule adresse par defaut par client et par type : la plus petite
-- (01 pour la facturation = siege, premiere adresse de livraison sinon).
-- default_domain : valeur d'ecran.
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
    WITH phl AS (
        -- Types fournis par PHL
        SELECT v.customer_id, v.address_id, UPPER(TRIM(t.address_type_code_db)) AS code
          FROM clean_data.v_customer_address_phl v
          JOIN raw_data."client_adresseType_phl" t
            ON TRIM(t.customer_id) || '-' || TRIM(t.address_id) = v.mnemo_adresse
    ),
    types AS (
        SELECT customer_id, address_id, code FROM phl
        UNION
        -- Repli : adresse sans type PHL
        SELECT v.customer_id, v.address_id,
               CASE WHEN v.principale THEN 'INVOICE' ELSE 'DELIVERY' END
          FROM clean_data.v_customer_address_phl v
         WHERE NOT EXISTS (SELECT 1 FROM phl WHERE phl.customer_id = v.customer_id
                                               AND phl.address_id = v.address_id)
        UNION
        -- Types absents de PHL, portes par le siege
        SELECT v.customer_id, v.address_id, x.code
          FROM clean_data.v_customer_address_phl v
         CROSS JOIN (VALUES ('PAY'), ('PRIMARY'), ('SECONDARY'), ('VISIT')) x(code)
         WHERE v.principale
    ),
    complet AS (
        SELECT * FROM types
        UNION
        -- Client sans aucune adresse de livraison : le siege livre
        SELECT v.customer_id, v.address_id, 'DELIVERY'
          FROM clean_data.v_customer_address_phl v
         WHERE v.principale
           AND NOT EXISTS (SELECT 1 FROM types t WHERE t.customer_id = v.customer_id
                                                   AND t.code = 'DELIVERY')
    )
    SELECT
        c.customer_id,
        c.address_id,
        c.code,
        c.customer_id,
        CASE WHEN ROW_NUMBER() OVER (PARTITION BY c.customer_id, c.code
                                     ORDER BY length(c.address_id), c.address_id) = 1
             THEN 'TRUE' ELSE 'FALSE' END,
        public.get_default_value('clean_data.customer_info_address_type', 'default_domain'),
        v.id_client,
        v.mnemo_adresse
    FROM complet c
    JOIN clean_data.v_customer_address_phl v
      ON v.customer_id = c.customer_id AND v.address_id = c.address_id;
    GET DIAGNOSTICS v_ins = ROW_COUNT;

    RAISE NOTICE 'customer_info_address_type PHL : % supprimees, % inserees', v_del, v_ins;
END;
$procedure$;

-- Controles (apres CALL) :
-- Une seule adresse par defaut par client et par type :
-- SELECT customer_id, address_type_code_db FROM clean_data.customer_info_address_type
--  WHERE upper(def_address) = 'TRUE' GROUP BY 1, 2 HAVING count(*) > 1;
-- Chaque client PHL a une livraison :
-- SELECT v.customer_id FROM (SELECT DISTINCT customer_id FROM clean_data.v_customer_address_phl) v
--  WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_address_type t
--                     WHERE t.customer_id = v.customer_id AND t.address_type_code_db = 'DELIVERY');
