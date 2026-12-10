-- =====================================================
-- 143 : customer_credit_info sans client (2026-12-11)
--
-- Les 17 clients absents de customer_info deja retires des tables d'adresse
-- par la migration 142 (700210, 700260, ... 700480 ... 700850) avaient aussi
-- une ligne dans customer_credit_info (196 lignes pour 182 clients) : rejet a
-- l'import IFS. Ces 17 lignes sont supprimees. Aucun parent_identity ne
-- pointe sur l'un d'eux.
--
-- Idempotent. Rollback : sauvegarde de customer_credit_info prise avant execution.
-- =====================================================

BEGIN;

DELETE FROM clean_data.customer_credit_info x
 WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info c
                    WHERE c.customer_id = x.identity);

COMMIT;
