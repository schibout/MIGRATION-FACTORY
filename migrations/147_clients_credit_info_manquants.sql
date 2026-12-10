-- =====================================================
-- 147 : informations de credit manquantes (2026-12-11)
--
-- 3 clients de customer_info n'avaient pas de ligne dans customer_credit_info
-- (750791 SOGELEASE, 750792 KONE, 750793 BASIS). Les 179 lignes existantes
-- ne portent que company = TRIMET et party_type_db = CUSTOMER (limite,
-- numero, blocage... vides), soit les valeurs d'ecran actives. Ligne creee
-- avec ces valeurs (public.get_default_value), pour rester parametrable.
--
-- Idempotent. Rollback : DELETE FROM clean_data.customer_credit_info
--   WHERE identity IN ('750791', '750792', '750793');
-- =====================================================

BEGIN;

INSERT INTO clean_data.customer_credit_info (
    company, identity, party_type, party_type_db, created_at, updated_at
)
SELECT public.get_default_value('clean_data.customer_credit_info', 'company'),
       c.customer_id,
       public.get_default_value('clean_data.customer_credit_info', 'party_type'),
       public.get_default_value('clean_data.customer_credit_info', 'party_type_db'),
       NOW(), NOW()
  FROM clean_data.customer_info c
 WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_credit_info x
                    WHERE x.identity = c.customer_id);

COMMIT;
