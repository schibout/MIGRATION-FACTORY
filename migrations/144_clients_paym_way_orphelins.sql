-- =====================================================
-- 144 : cus_paym_way_per_ident sans client (2026-12-11)
--
-- Les 17 clients absents de customer_info deja retires par les migrations 142
-- et 143 (700210, 700260, ... 700480 ... 700850) avaient aussi une ligne dans
-- cus_paym_way_per_ident (178 lignes) : rejet a l'import IFS. Ces 17 lignes
-- sont supprimees.
--
-- Idempotent. Rollback : sauvegarde de cus_paym_way_per_ident prise avant execution.
-- =====================================================

BEGIN;

DELETE FROM clean_data.cus_paym_way_per_ident x
 WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info c
                    WHERE c.customer_id = x.identity);

COMMIT;
