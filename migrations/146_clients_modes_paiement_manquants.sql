-- =====================================================
-- 146 : modes de paiement manquants (2026-12-11)
--
-- 21 clients de customer_info n'avaient pas de ligne dans
-- cus_paym_way_per_ident (161 lignes). Les 161 lignes existantes sont toutes
-- identiques et egales aux valeurs d'ecran : TRIMET / CUSTOMER / SEPA /
-- mode par defaut TRUE. Ligne creee avec ces valeurs d'ecran
-- (public.get_default_value), pour rester parametrable.
--
-- Idempotent. Rollback : DELETE FROM clean_data.cus_paym_way_per_ident
--   WHERE created_at::date = '2026-12-11' (21 lignes ; les 161 existantes
--   datent du 2026-09-02).
-- =====================================================

BEGIN;

INSERT INTO clean_data.cus_paym_way_per_ident (
    company, identity, party_type, way_id, party_type_db, default_payment_way,
    created_at, updated_at
)
SELECT public.get_default_value('clean_data.cus_paym_way_per_ident', 'company'),
       c.customer_id,
       public.get_default_value('clean_data.cus_paym_way_per_ident', 'party_type'),
       public.get_default_value('clean_data.cus_paym_way_per_ident', 'way_id'),
       public.get_default_value('clean_data.cus_paym_way_per_ident', 'party_type_db'),
       public.get_default_value('clean_data.cus_paym_way_per_ident', 'default_payment_way'),
       NOW(), NOW()
  FROM clean_data.customer_info c
 WHERE NOT EXISTS (SELECT 1 FROM clean_data.cus_paym_way_per_ident w
                    WHERE w.identity = c.customer_id);

COMMIT;
