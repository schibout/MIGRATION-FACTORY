-- =====================================================
-- 145 : adresses de paiement manquantes (2026-12-11)
--
-- 3 clients de customer_info n'avaient pas de ligne dans cus_payment_address
-- (750791 SOGELEASE, 750792 KONE, 750793 BASIS : France, une adresse 01).
-- Ligne creee sur le modele des adresses de paiement existantes :
--   - adresse 01, description "nom - ville" de cette adresse ;
--   - company, moyen de paiement, indicateurs et compte repris de la ligne
--     modele du pays de l'adresse : compte FACTICE le plus frequent du pays
--     (ex. FR76000000000000000000000, porte par 105 clients francais).
-- Client sans adresse 01 ou pays sans modele : ignore.
--
-- Idempotent. Rollback : DELETE FROM clean_data.cus_payment_address
--   WHERE identity IN ('750791', '750792', '750793');
-- =====================================================

BEGIN;

WITH modele AS (
    SELECT DISTINCT ON (LEFT(account, 2)) LEFT(account, 2) AS pays, p.*
      FROM clean_data.cus_payment_address p
     WHERE account ~ '^[A-Z]{2}[0-9]{2}0+$'
     ORDER BY LEFT(account, 2),
              count(*) OVER (PARTITION BY account) DESC, account, identity
)
INSERT INTO clean_data.cus_payment_address (
    company, identity, party_type, party_type_db, way_id, address_id, description,
    default_address, account, bic_code, blocked_for_use,
    bank_account_validated, bank_account_validated_db, created_at, updated_at
)
SELECT m.company, c.customer_id, m.party_type, m.party_type_db, m.way_id, a.address_id,
       LEFT(CONCAT_WS(' - ', NULLIF(TRIM(c.name), ''), NULLIF(TRIM(a.city), '')), 2000),
       m.default_address, m.account, m.bic_code, m.blocked_for_use,
       m.bank_account_validated, m.bank_account_validated_db, NOW(), NOW()
  FROM clean_data.customer_info c
  JOIN clean_data.customer_info_address a
    ON a.customer_id = c.customer_id AND a.address_id = '01'
  JOIN modele m ON m.pays = COALESCE(a.country_db, c.country_db)
 WHERE NOT EXISTS (SELECT 1 FROM clean_data.cus_payment_address p
                    WHERE p.identity = c.customer_id);

COMMIT;
