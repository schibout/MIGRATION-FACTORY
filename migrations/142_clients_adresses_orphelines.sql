-- =====================================================
-- 142 : lignes clients orphelines des tables d'adresse (2026-12-11)
--
-- Constat (export du 2026-12-11, apres migration 141) : lignes pointant sur
-- une adresse absente de customer_info_address, rejetees a l'import IFS.
--
-- 1. Identifiant d'adresse long (numero SAP, ex. 2126720) dans
--    customer_tax_free_tax_code (122 lignes), customer_del_tax_exempt (61) et
--    cus_payment_address (61) : 61 clients, un seul identifiant long chacun,
--    tous avec une adresse 01 et sans ligne deja sur 01 -> rattaches a 01.
-- 2. Clients absents de customer_info (17 clients, dont 700480) : leurs lignes
--    sont supprimees des 12 tables d'adresse (72 lignes).
--
-- Idempotent. Rollback : sauvegarde des 12 tables prise avant execution.
-- =====================================================

BEGIN;

DO $$
DECLARE
    t RECORD;
    n INTEGER;
BEGIN
    -- 1. Identifiants longs -> 01 (seulement si le client a une adresse 01 et
    --    aucune ligne deja sur 01 dans la table, pour ne pas creer de doublon)
    FOR t IN SELECT * FROM (VALUES
            ('customer_tax_free_tax_code', 'customer_id'),
            ('customer_del_tax_exempt', 'customer_id'),
            ('cus_payment_address', 'identity')) x(nom, cli)
    LOOP
        EXECUTE format(
            'UPDATE clean_data.%1$I x SET address_id = ''01''
              WHERE length(x.address_id) > 3
                AND EXISTS (SELECT 1 FROM clean_data.customer_info_address a
                             WHERE a.customer_id = x.%2$I AND a.address_id = ''01'')
                AND NOT EXISTS (SELECT 1 FROM clean_data.%1$I y
                                 WHERE y.%2$I = x.%2$I AND y.address_id = ''01'')',
            t.nom, t.cli);
        GET DIAGNOSTICS n = ROW_COUNT;
        RAISE NOTICE '% : % identifiant(s) long(s) rattache(s) a 01', t.nom, n;
    END LOOP;

    -- 2. Clients absents de customer_info
    FOR t IN SELECT * FROM (VALUES
            ('customer_info_address', 'customer_id'), ('customer_info_address_type', 'customer_id'),
            ('customer_tax_info', 'customer_id'), ('customer_delivery_tax_info', 'customer_id'),
            ('customer_delivery_fee_code', 'customer_id'), ('customer_tax_free_tax_code', 'customer_id'),
            ('customer_del_tax_exempt', 'customer_id'), ('customer_document_tax_info', 'customer_id'),
            ('customer_addr_tax_number', 'customer_id'), ('cus_payment_address', 'identity'),
            ('cus_comm_method', 'identity'), ('cust_ord_customer_address', 'customer_no')) x(nom, cli)
    LOOP
        EXECUTE format(
            'DELETE FROM clean_data.%1$I x
              WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info c
                                 WHERE c.customer_id = x.%2$I)',
            t.nom, t.cli);
        GET DIAGNOSTICS n = ROW_COUNT;
        IF n > 0 THEN
            RAISE NOTICE '% : % ligne(s) de clients absents de customer_info supprimee(s)', t.nom, n;
        END IF;
    END LOOP;
END $$;

COMMIT;
