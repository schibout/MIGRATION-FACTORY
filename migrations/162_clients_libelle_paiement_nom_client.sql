-- Migration 162 (one-shot, 2026-12-22) : libelle de l'adresse de paiement =
-- nom du client (nom 1) - ville de l'adresse, comme le nom des adresses
-- (migration 161). 43 libelles portaient le nom SAP (KNA1-NAME1) du meme client.
BEGIN;
UPDATE clean_data.cus_payment_address p
   SET description = concat_ws(' - ', ci.name, a.city), updated_at = now()
  FROM clean_data.customer_info ci
  LEFT JOIN clean_data.customer_info_address a ON a.customer_id = ci.customer_id AND a.address_id = '01'
 WHERE p.identity = ci.customer_id
   AND p.description IS DISTINCT FROM concat_ws(' - ', ci.name, a.city);
COMMIT;
