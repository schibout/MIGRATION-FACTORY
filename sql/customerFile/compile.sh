#!/bin/bash

# Script de compilation des procédures stockées clients FILE
# Ce script exécute toutes les procédures dans l'ordre requis

# Charger les variables depuis .profile
if [ -f ~/.profile ]; then
    source ~/.profile
fi

# Configuration de la connexion PostgreSQL

DB_HOST="10.190.100.58"
DB_PORT="5432"
DB_NAME="sap_migration_db"
DB_USER="postgres"
DB_PASSWORD="trimet2025"
# Couleurs pour les messages
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Fonction pour afficher les messages
log_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# Fonction pour exécuter un fichier SQL
execute_sql() {
    local file=$1
    local filename=$(basename "$file")
    
    log_info "Compilation de $filename..."
    
    # Définir le mot de passe pour psql
    export PGPASSWORD="$DB_PASSWORD"
    
    if psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -f "$file" > /dev/null 2>&1; then
        log_info "✅ $filename compilé avec succès"
        return 0
    else
        log_error "❌ Erreur lors de la compilation de $filename"
        psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -v ON_ERROR_STOP=1 -f "$file"
        return 1
    fi
}

# Début du script
echo "=========================================="
echo "  Compilation des procédures CLIENT FILE"
echo "=========================================="
echo ""
log_info "Connexion: $DB_USER@$DB_HOST:$DB_PORT/$DB_NAME"
echo ""

# Compteur d'erreurs
errors=0

# Liste des fichiers dans l'ordre d'exécution
files=(
    # Preparation de la donnee brute : complete les identifiants vides de
    # raw_data.file_customer (kunnr, siren, SIRET). A appeler AVANT le
    # chargement ETL ; ne depend d'aucun autre objet.
    "sp_enrich_file_customer_ids.sql"
    # Fonctions et vues : doivent exister AVANT les procedures qui les utilisent
    "fn_get_legacy_as400_id.sql"
    "v_customer_source.sql"
    # Vue des ADRESSES (1 ligne = 1 adresse) : depend de v_customer_source
    "v_customer_address_source.sql"
    "sp_insert_customer_info_from_file_customer.sql"
    "sp_insert_customer_info_cfv_from_file_customer.sql"
    "sp_insert_customer_info_address_from_file_customer.sql"
    "sp_insert_customer_address_type_single_file.sql"
    "sp_insert_customer_address_type_from_file_customer.sql"
    "sp_insert_cus_comm_method_from_file_customer.sql"
    "sp_add_cus_comm_method_mail_phl.sql"
    "sp_insert_customer_tax_info_from_file_customer.sql"
    "sp_insert_customer_delivery_tax_info_from_file_customer.sql"
    "sp_insert_customer_delivery_fee_code_from_file_customer.sql"
    "sp_insert_customer_document_tax_info_from_file_customer.sql"
    "sp_insert_customer_tax_free_tax_code_from_file_customer.sql"
    "sp_insert_customer_addr_tax_number_from_file_customer.sql"
    "sp_insert_customer_del_tax_exempt_from_file_customer.sql"
    "sp_insert_cus_ident_invoice_info_from_file_customer.sql"
    "sp_insert_cus_identity_pay_info_from_file_customer.sql"
    "sp_insert_cus_paym_way_per_ident_from_file_customer.sql"
    "sp_insert_cus_payment_address_from_file_customer.sql"
    "sp_insert_payment_way_per_identity_from_file_customer.sql"
    "sp_insert_customer_credit_info_from_file_customer.sql"
    "sp_insert_cust_ord_customer_from_file_customer.sql"
    "sp_insert_cust_ord_customer_address_from_file_customer.sql"
    "sp_update_customer_id_cascade_file.sql"
    "sp_renumber_all_customer_ids_file.sql"
)

# Exécution de chaque fichier
for file in "${files[@]}"; do
    if [ -f "$file" ]; then
        execute_sql "$file"
        if [ $? -ne 0 ]; then
            ((errors++))
        fi
    else
        log_warning "Fichier non trouvé: $file"
        ((errors++))
    fi
    echo ""
done

# Résumé
echo "=========================================="
if [ $errors -eq 0 ]; then
    log_info "✅ Toutes les procédures ont été compilées avec succès!"
    exit 0
else
    log_error "❌ $errors erreur(s) détectée(s)"
    exit 1
fi

