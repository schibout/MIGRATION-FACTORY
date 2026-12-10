-- =====================================================
-- Procedure : clean_data.sp_update_cus_payment_address_from_phl()  (2026-12-10)
-- Rattache l'adresse de paiement (compte bancaire, 1 ligne par client) des
-- clients PHL a leur adresse 01 = siege (vue clean_data.v_customer_address_phl).
-- Avant : 65 lignes deja sur '01', 6 sur '1', 1 sur un identifiant SAP long.
-- Compte, moyen de paiement et description sont conserves ; seuls address_id,
-- id_client et mnemo_adresse changent. Relancable.
-- =====================================================

CREATE OR REPLACE PROCEDURE clean_data.sp_update_cus_payment_address_from_phl()
LANGUAGE plpgsql
AS $procedure$
DECLARE
    v_upd INTEGER;
BEGIN
    UPDATE clean_data.cus_payment_address c
       SET address_id = v.address_id, id_client = v.id_client, mnemo_adresse = v.mnemo_adresse
      FROM clean_data.v_customer_address_phl v
     WHERE v.customer_id = c.identity
       AND v.principale;
    GET DIAGNOSTICS v_upd = ROW_COUNT;

    RAISE NOTICE 'cus_payment_address PHL : % lignes rattachees a l''adresse 01', v_upd;
END;
$procedure$;

-- Controle (apres CALL) : une seule adresse de paiement par defaut par client
-- SELECT identity FROM clean_data.cus_payment_address
--  WHERE upper(default_address) = 'TRUE' GROUP BY 1 HAVING count(*) > 1;
