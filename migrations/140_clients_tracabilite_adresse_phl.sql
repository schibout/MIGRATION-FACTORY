-- =====================================================
-- 140 : tracabilite de l'adresse PHL dans les tables clients IFS (2026-12-10)
-- Ajoute id_client (code d'adresse PHL : 01, RO, AL...) et mnemo_adresse
-- (code client PHL || '-' || id_client, ex. ACOME-RO, cle de
-- raw_data.client_adresse_phl et raw_data.client_mail_phl) aux 12 tables
-- clients portant une adresse (address_id, ou addr_no pour
-- cust_ord_customer_address).
-- Colonnes de travail : absentes des column_list d'etl_export_queries, donc
-- non exportees vers IFS. Vides pour les clients sans adresse PHL.
-- Idempotent. Rollback : ALTER TABLE ... DROP COLUMN id_client, mnemo_adresse.
-- =====================================================

BEGIN;

DO $$
DECLARE
    t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'customer_info_address', 'customer_info_address_type',
        'customer_tax_info', 'customer_delivery_tax_info', 'customer_delivery_fee_code',
        'customer_tax_free_tax_code', 'customer_del_tax_exempt', 'customer_document_tax_info',
        'customer_addr_tax_number', 'cus_payment_address', 'cus_comm_method',
        'cust_ord_customer_address']
    LOOP
        EXECUTE format('ALTER TABLE clean_data.%I
                          ADD COLUMN IF NOT EXISTS id_client VARCHAR(20),
                          ADD COLUMN IF NOT EXISTS mnemo_adresse VARCHAR(50)', t);
    END LOOP;
END $$;

COMMIT;
