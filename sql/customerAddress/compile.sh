#!/bin/bash
# Compile la vue et les procedures des adresses clients PHL (sql/customerAddress/).
# Prerequis : migration 140 (colonnes id_client / mnemo_adresse).
# Connexion lue dans le .env a la racine du depot. N'execute aucune procedure.
set -euo pipefail
cd "$(dirname "$0")"
set -a; . ../../.env; set +a
export PGPASSWORD="$DB_PASSWORD"

for f in \
    v_customer_address_phl.sql \
    sp_insert_customer_info_address_from_phl.sql \
    sp_insert_customer_info_address_type_from_phl.sql \
    sp_insert_cus_comm_method_mail_from_phl.sql \
    sp_insert_customer_tax_tables_from_phl.sql \
    sp_update_cus_payment_address_from_phl.sql \
    sp_insert_cust_ord_customer_address_from_phl.sql
do
    echo "-> $f"
    psql -X -q -v ON_ERROR_STOP=1 -h "${DB_HOST:-10.190.100.58}" -p "${DB_PORT:-5432}" \
         -U "${DB_USER:-postgres}" -d "${DB_NAME:-sap_migration_db}" -f "$f"
done
echo "customerAddress : compilation terminee"
