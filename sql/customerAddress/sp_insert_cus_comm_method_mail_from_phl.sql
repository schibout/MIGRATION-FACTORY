-- =====================================================
-- Procedure : clean_data.sp_insert_cus_comm_method_mail_from_phl()  (2026-12-10)
-- Charge les e-mails PHL (raw_data.client_mail_phl) comme moyens de
-- communication E_MAIL dans clean_data.cus_comm_method.
--
-- Adresse : client_mail_phl.mnemo_adresse = v_customer_address_phl.mnemo_adresse
--           -> (customer_id, address_id) IFS, meme numerotation que
--           sp_insert_customer_info_address_from_phl.
-- Valeurs : adresse_mail_1 et adresse_mail_2, @trimet.fr comprises ;
--           doublons (client, adresse, e-mail sans casse) elimines.
-- Defaut  : method_default TRUE sur le 1er e-mail du client (adresse 01 en
--           priorite), address_default TRUE sur le 1er e-mail de chaque adresse.
--
-- Perimetre : les E_MAIL des clients presents dans PHL sont remplaces ;
-- telephones, fax et e-mails des autres clients sont conserves. Relancable.
-- Les telephones / fax des clients PHL, charges du fichier sur l'adresse
-- principale '1', sont rattaches a l'adresse 01 (code PHL '01').
-- Remplace sp_add_cus_comm_method_mail_phl (rapprochement par rue/code postal).
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_insert_cus_comm_method_mail_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_del INTEGER;
    v_ins INTEGER;
BEGIN
    DELETE FROM clean_data.cus_comm_method cm
     WHERE cm.method_id_db = 'E_MAIL'
       AND EXISTS (SELECT 1 FROM clean_data.v_customer_address_phl v
                    WHERE v.customer_id = cm.identity);
    GET DIAGNOSTICS v_del = ROW_COUNT;

    UPDATE clean_data.cus_comm_method cm
       SET address_id = v.address_id, id_client = v.id_client, mnemo_adresse = v.mnemo_adresse
      FROM clean_data.v_customer_address_phl v
     WHERE v.customer_id = cm.identity
       AND v.principale
       AND cm.address_id = '1';

    INSERT INTO clean_data.cus_comm_method (
        party_type_db, identity, value, description, valid_to,
        method_default, address_default, method_id_db, address_id,
        created_at, updated_at, id_client, mnemo_adresse
    )
    WITH mail AS (
        SELECT DISTINCT ON (v.customer_id, v.address_id, lower(TRIM(x.val)))
               v.customer_id, v.address_id, v.id_client, v.mnemo_adresse,
               TRIM(x.val) AS value, m.raw_id, x.n
          FROM raw_data.client_mail_phl m
          JOIN clean_data.v_customer_address_phl v
            ON v.mnemo_adresse = TRIM(m.mnemo_adresse)
         CROSS JOIN LATERAL (VALUES (m.adresse_mail_1, 1), (m.adresse_mail_2, 2)) x(val, n)
         WHERE NULLIF(TRIM(x.val), '') IS NOT NULL
         ORDER BY v.customer_id, v.address_id, lower(TRIM(x.val)), m.raw_id, x.n
    )
    SELECT
        public.get_default_value('clean_data.cus_comm_method', 'party_type_db'),
        t.customer_id,
        LEFT(t.value, 200),
        public.get_default_value('clean_data.cus_comm_method', 'description', 'EMAIL_PRINCIPAL'),
        public.get_default_value('clean_data.cus_comm_method', 'valid_to')::date,
        CASE WHEN ROW_NUMBER() OVER (PARTITION BY t.customer_id
                                     ORDER BY t.address_id::int, t.raw_id, t.n) = 1
             THEN 'TRUE' ELSE 'FALSE' END,
        CASE WHEN ROW_NUMBER() OVER (PARTITION BY t.customer_id, t.address_id
                                     ORDER BY t.raw_id, t.n) = 1
             THEN 'TRUE' ELSE 'FALSE' END,
        public.get_default_value('clean_data.cus_comm_method', 'method_id_db', 'EMAIL_PRINCIPAL'),
        t.address_id,
        NOW(), NOW(),
        t.id_client,
        t.mnemo_adresse
    FROM mail t;
    GET DIAGNOSTICS v_ins = ROW_COUNT;

    RAISE NOTICE 'cus_comm_method E_MAIL PHL : % supprimees, % inserees', v_del, v_ins;
END;
$procedure$;

-- Controles (apres CALL) :
-- Un seul e-mail par defaut par client :
-- SELECT identity FROM clean_data.cus_comm_method WHERE method_id_db = 'E_MAIL'
--  AND upper(method_default) = 'TRUE' GROUP BY 1 HAVING count(*) > 1;
-- Toute adresse citee existe dans customer_info_address :
-- SELECT count(*) FROM clean_data.cus_comm_method cm WHERE NOT EXISTS (
--   SELECT 1 FROM clean_data.customer_info_address a
--    WHERE a.customer_id = cm.identity AND a.address_id = cm.address_id);
