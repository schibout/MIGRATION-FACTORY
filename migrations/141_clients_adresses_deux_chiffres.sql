-- =====================================================
-- 141 : adresses clients sur deux chiffres + export cus_comm_method (2026-12-11)
--
-- 1. Les clients hors PHL gardaient la numerotation 1, 2... alors que les
--    clients PHL sont en 01, 02... et que customer_tax_free_tax_code,
--    customer_del_tax_exempt et cus_payment_address portent deja '01' : leurs
--    lignes pointaient sur une adresse inexistante (rejet a l'import IFS).
--    Tout identifiant d'adresse a UN chiffre devient '0' || chiffre dans les
--    12 tables clients a adresse. Constat avant migration : adresses 1 a 8
--    seulement, aucun client portant a la fois '1' et '01'. Les identifiants
--    longs (ex. 2126720) ne sont pas touches.
-- 2. La liste de colonnes de l'export cus_comm_method (modifiee a l'ecran le
--    2026-12-08) contenait deux tabulations a la place de virgules : l'export
--    de la table echouait ("Identifiant SQL invalide").
--
-- Idempotent. Rollback : sauvegarde des 12 tables prise avant execution.
-- =====================================================

BEGIN;

DO $$
DECLARE
    t RECORD;
    n INTEGER;
BEGIN
    FOR t IN SELECT * FROM (VALUES
            ('customer_info_address', 'address_id'), ('customer_info_address_type', 'address_id'),
            ('customer_tax_info', 'address_id'), ('customer_delivery_tax_info', 'address_id'),
            ('customer_delivery_fee_code', 'address_id'), ('customer_tax_free_tax_code', 'address_id'),
            ('customer_del_tax_exempt', 'address_id'), ('customer_document_tax_info', 'address_id'),
            ('customer_addr_tax_number', 'address_id'), ('cus_payment_address', 'address_id'),
            ('cus_comm_method', 'address_id'), ('cust_ord_customer_address', 'addr_no')) x(nom, col)
    LOOP
        EXECUTE format('UPDATE clean_data.%1$I SET %2$I = ''0'' || %2$I WHERE %2$I ~ ''^[0-9]$''',
                       t.nom, t.col);
        GET DIAGNOSTICS n = ROW_COUNT;
        RAISE NOTICE '% : % ligne(s) renumerotee(s)', t.nom, n;
    END LOOP;
END $$;

UPDATE public.etl_export_queries
   SET column_list = regexp_replace(column_list, '[[:space:]]*\t[[:space:]]*', ',', 'g'),
       updated_at = NOW(), updated_by = 'migration_141'
 WHERE table_name = 'cus_comm_method'
   AND column_list ~ '\t';

COMMIT;
