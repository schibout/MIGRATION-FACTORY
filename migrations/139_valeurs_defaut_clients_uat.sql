-- =====================================================
-- 139 : valeurs par defaut clients alignees sur l'UAT IFS (2026-12-10, l'UAT fait foi)
-- Source : fichiers clients livres en UAT, charges dans clean_data (customer_info,
-- cust_ord_customer, customer_tax_info...). Une colonne est retenue quand elle est
-- lue par get_default_value dans sql/customerFile/ et qu'elle porte la meme valeur
-- (ou est vide) sur toutes les lignes livrees. Ecarts de casse (False/FALSE) et de
-- format numerique (0/0.00) ignores ; colonnes variables laissees a la cascade.
-- Les cles STANDARD sont partagees avec les modules customer et customer_phl.
-- Modifiables ensuite dans l'ecran Valeurs par defaut. Idempotent.
-- Rollback : remettre les anciennes valeurs indiquees dans la description.
-- =====================================================

BEGIN;

INSERT INTO public.etl_default_values
       (module, table_cible, colonne, variante, type_valeur, valeur, description, is_active, created_by, updated_by)
VALUES
-- Valeur differente de l'UAT
('customerFile', 'clean_data.cus_ident_invoice_info', 'no_invoice_copies', 'CUSTOMERFILE', 'CONSTANTE', '0', 'UAT (ancien : 1)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'consol_rental_ivc_serial_db', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : SPECIFIED ON COMPANY)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_addr_tax_number', 'default_tax_id_number_db', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : TRUE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_info', 'identifier_ref_validation_db', 'STANDARD', 'CONSTANTE', 'NONE', 'UAT (ancien : vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_tax_info', 'out_inv_curr_rate_base_db', 'STANDARD', 'CONSTANTE', 'SPEC_ON_COMPANY', 'UAT (ancien : INVOICE_DATE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_tax_info', 'out_inv_vou_date_base_db', 'STANDARD', 'CONSTANTE', 'SPEC_ON_COMPANY', 'UAT (ancien : INVOICE_DATE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_tax_info', 'tax_rounding_level_db', 'STANDARD', 'CONSTANTE', 'SPEC_ON_COMPANY', 'UAT (ancien : LINE_LEVEL)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_tax_info', 'tax_sell_curr_rate_base_db', 'STANDARD', 'CONSTANTE', 'SPEC_ON_COMPANY', 'UAT (ancien : INVOICE_DATE)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.payment_way_per_identity', 'way_id', 'CUSTOMERFILE', 'CONSTANTE', 'VC', 'UAT (ancien : BANK_TRANSFER)', TRUE, 'migration_139', 'migration_139'),
-- Ligne inactive (colonne vide) alors que l'UAT porte une constante
('customer', 'clean_data.cus_identity_pay_info', 'is_one_inv_per_pay_db', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_identity_pay_info', 'next_payment_matching_id', 'STANDARD', 'CONSTANTE', '0', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_identity_pay_info', 'output_media_db', 'STANDARD', 'CONSTANTE', '1', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_identity_pay_info', 'payment_advice_db', 'STANDARD', 'CONSTANTE', '1', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_identity_pay_info', 'payment_mode_db', 'STANDARD', 'CONSTANTE', 'NONE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_identity_pay_info', 'predicted_payment_delay_db', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'backorder_option_db', 'STANDARD', 'CONSTANTE', 'INCOMPLETE PACKAGES NOT ALLOWED', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'confirm_direct_deliveries', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'default_inv_currency', 'STANDARD', 'CONSTANTE', 'FALSE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'handl_unit_at_co_delivery_db', 'STANDARD', 'CONSTANTE', 'USE_SITE_DEFAULT', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'match_type_db', 'STANDARD', 'CONSTANTE', 'NOAUTO', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'rec_adv_matching_option_db', 'STANDARD', 'CONSTANTE', 'DELIVERY NOTE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'receiving_advice_type_db', 'STANDARD', 'CONSTANTE', 'DO_NOT_USE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'replicate_doc_text_db', 'STANDARD', 'CONSTANTE', 'N', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
('customerFile', 'clean_data.cust_ord_customer', 'self_billing_match_option_db', 'STANDARD', 'CONSTANTE', 'DELIVERY NOTE', 'UAT (ancien : ligne inactive, colonne vide)', TRUE, 'migration_139', 'migration_139'),
-- Colonne vide dans l'UAT : la valeur par defaut devient NULL
('customer', 'clean_data.cus_comm_method', 'address_default', 'EMAIL_PRINCIPAL', 'NULL', NULL, 'UAT : vide (ancien : TRUE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'address_default', 'FAX', 'NULL', NULL, 'UAT : vide (ancien : FALSE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'address_default', 'FAX_ADRESSE', 'NULL', NULL, 'UAT : vide (ancien : FALSE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'address_default', 'PHONE_ADRESSE', 'NULL', NULL, 'UAT : vide (ancien : FALSE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'address_default', 'PHONE_PRINCIPAL', 'NULL', NULL, 'UAT : vide (ancien : TRUE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'address_default', 'PHONE_SECONDAIRE', 'NULL', NULL, 'UAT : vide (ancien : FALSE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'EMAIL_PRINCIPAL', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'FAX', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'FAX_ADRESSE', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'PHONE_ADRESSE', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'PHONE_PRINCIPAL', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_comm_method', 'description', 'PHONE_SECONDAIRE', 'NULL', NULL, 'UAT : vide (ancien : libelle du moyen de communication)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cus_ident_invoice_info', 'tax_exempt', 'STANDARD', 'NULL', NULL, 'UAT : vide (ancien : FALSE)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.cust_ord_customer', 'discount', 'STANDARD', 'NULL', NULL, 'UAT : vide (ancien : 0)', TRUE, 'migration_139', 'migration_139'),
('customer', 'clean_data.customer_document_tax_info', 'tax_id_type', 'STANDARD', 'NULL', NULL, 'UAT : vide (ancien : TVA UE)', TRUE, 'migration_139', 'migration_139')
ON CONFLICT (table_cible, colonne, variante) DO UPDATE
   SET type_valeur = EXCLUDED.type_valeur,
       valeur      = EXCLUDED.valeur,
       description = EXCLUDED.description,
       is_active   = TRUE,
       updated_at  = CURRENT_TIMESTAMP,
       updated_by  = 'migration_139';

COMMIT;

SELECT table_cible, type_valeur, count(*) AS lignes
  FROM public.etl_default_values
 WHERE updated_by = 'migration_139'
 GROUP BY 1, 2 ORDER BY 1, 2;
