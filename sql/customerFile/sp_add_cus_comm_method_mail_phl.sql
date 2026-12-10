-- =====================================================
-- Procedure : clean_data.sp_add_cus_comm_method_mail_phl()
-- Ajoute les adresses e-mail PHL (raw_data.client_mail_phl) comme moyens de
-- communication E_MAIL dans clean_data.cus_comm_method (2026-12-10).
--
-- Source : client_mail_phl porte 2 colonnes adresse_mail_1 / adresse_mail_2 par
-- adresse PHL (mnemo = code client PHL, id_adresse = identifiant d'adresse PHL).
-- Les deux colonnes sont chargees, adresses @trimet.fr comprises (choix Samir).
--
-- Client : customer_info.cf_legacy_customer_as400_mn = mnemo.
-- Adresse : les adresses IFS sont numerotees 1, 2, 3... ; l'adresse PHL est
-- retrouvee par code postal + rue (sans ponctuation ni casse) parmi les
-- adresses du client dans customer_info_address, sinon adresse 1 (principale).
--
-- N'efface rien et n'ajoute que les e-mails absents (meme client, meme
-- adresse, meme valeur sans casse) : relancable sans doublon. A appeler apres
-- sp_insert_cus_comm_method_from_file_customer, qui vide la table.
-- method_default : TRUE pour le premier e-mail d'un client qui n'en a pas
-- encore par defaut, FALSE sinon (un seul e-mail par defaut par client).
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_add_cus_comm_method_mail_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_count INTEGER;
BEGIN
    INSERT INTO clean_data.cus_comm_method (
        party_type_db, identity, value, description, valid_to,
        method_default, address_default, method_id_db, address_id,
        created_at, updated_at
    )
    WITH mail AS (
        SELECT TRIM(m.mnemo) AS mnemo, TRIM(m.id_adresse) AS id_adresse,
               TRIM(x.v) AS value, m.raw_id, x.n
          FROM raw_data.client_mail_phl m
          CROSS JOIN LATERAL (VALUES (m.adresse_mail_1, 1), (m.adresse_mail_2, 2)) x(v, n)
         WHERE NULLIF(TRIM(x.v), '') IS NOT NULL
    ),
    client AS (
        SELECT DISTINCT ON (TRIM(cf_legacy_customer_as400_mn))
               TRIM(cf_legacy_customer_as400_mn) AS mnemo, customer_id
          FROM clean_data.customer_info
         WHERE NULLIF(TRIM(cf_legacy_customer_as400_mn), '') IS NOT NULL
         ORDER BY TRIM(cf_legacy_customer_as400_mn), customer_id
    ),
    cible AS (
        SELECT DISTINCT ON (c.customer_id, COALESCE(a.address_id, '1'), lower(m.value))
               c.customer_id, COALESCE(a.address_id, '1') AS address_id, m.value, m.raw_id, m.n
          FROM mail m
          JOIN client c ON c.mnemo = m.mnemo
          LEFT JOIN LATERAL (
              SELECT min(ia.address_id) AS address_id
                FROM raw_data.client_adresse_phl p
                JOIN clean_data.customer_info_address ia
                  ON ia.customer_id = c.customer_id
                 AND TRIM(ia.zip_code) = TRIM(p.code_postal)
                 AND upper(regexp_replace(ia.address1, '\W', '', 'g'))
                   = upper(regexp_replace(p.adresse, '\W', '', 'g'))
               WHERE TRIM(p.mnemo) = m.mnemo
                 AND TRIM(p.id_adresse) = m.id_adresse
          ) a ON TRUE
         WHERE NOT EXISTS (
              SELECT 1 FROM clean_data.cus_comm_method cm
               WHERE cm.identity = c.customer_id
                 AND cm.address_id = COALESCE(a.address_id, '1')
                 AND lower(cm.value) = lower(m.value))
         ORDER BY c.customer_id, COALESCE(a.address_id, '1'), lower(m.value), m.raw_id, m.n
    )
    SELECT
        public.get_default_value('clean_data.cus_comm_method', 'party_type_db'),
        t.customer_id,
        t.value,
        public.get_default_value('clean_data.cus_comm_method', 'description', 'EMAIL_PRINCIPAL'),
        public.get_default_value('clean_data.cus_comm_method', 'valid_to')::date,
        CASE WHEN ROW_NUMBER() OVER (PARTITION BY t.customer_id ORDER BY t.address_id::text, t.raw_id, t.n) = 1
              AND NOT EXISTS (SELECT 1 FROM clean_data.cus_comm_method cm
                               WHERE cm.identity = t.customer_id
                                 AND cm.method_id_db = 'E_MAIL'
                                 AND upper(cm.method_default) = 'TRUE')
             THEN 'TRUE' ELSE 'FALSE' END,
        public.get_default_value('clean_data.cus_comm_method', 'address_default', 'EMAIL_PRINCIPAL'),
        public.get_default_value('clean_data.cus_comm_method', 'method_id_db', 'EMAIL_PRINCIPAL'),
        t.address_id,
        NOW(), NOW()
    FROM cible t;

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RAISE NOTICE 'E-mails PHL ajoutes a cus_comm_method : %', v_count;
END;
$procedure$;

-- Controle (apres CALL) :
-- SELECT address_id, method_default, count(*) FROM clean_data.cus_comm_method
--  WHERE method_id_db = 'E_MAIL' GROUP BY 1, 2 ORDER BY 1, 2;
