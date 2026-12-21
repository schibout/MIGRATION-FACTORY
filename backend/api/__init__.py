from flask import Blueprint

# Import standard auth blueprint
from .auth import auth_blueprint
from .extraction import extraction_blueprint
from .grosses_tables import grosses_tables_blueprint
from .data import data_blueprint
from .sap_views import sap_views_blueprint
from .ifs_tables import ifs_tables_blueprint
from .ifs_catalog import ifs_catalog_blueprint
from .ifs_dictionary import ifs_dictionary_blueprint
from .ifs_articles import ifs_articles_blueprint
from .field_mapping import field_mapping_blueprint
from .business_rules import business_rules_blueprint
from .transcodification import transcodification_blueprint
from .default_values import default_values_blueprint
from .default_value_matrix import matrix_blueprint
from .matrix_settings import matrix_settings_blueprint
from .users import users_blueprint
from .etl import etl_blueprint
from .export import export_bp
from .import_api import import_blueprint
from .import_config import import_config_bp
from .import_generic import import_generic_blueprint
from .sap import register_sap_blueprints
from .table_structure import table_structure_blueprint
from .resources_api import resources_blueprint
from .maintenance_hierarchy import maintenance_hierarchy_blueprint
from .maintenance_articles import maintenance_articles_blueprint
from .maintenance_snapshots import maintenance_snapshots_blueprint
from .maintenance_pe_tools import maintenance_pe_tools_blueprint
from .pe_tools_organisation import pe_tools_organisation_blueprint
from .maintenance_ibau import maintenance_ibau_blueprint
from .maintenance_operations import maintenance_operations_blueprint
from .maintenance_notifications import maintenance_notifications_blueprint
from .data_browser import data_browser_blueprint
from .sap_data_explorer import sap_data_explorer_blueprint
from .sap_view_structure import sap_view_structure_blueprint
from .ih02_hierarchy import ih02_hierarchy_blueprint
from .maintenance_lov import maintenance_lov_blueprint
from .backup import backup_blueprint
from .settings import settings_blueprint
from .ai_assistant import ai_blueprint
from .ai_config import ai_config_blueprint
from .hermes import hermes_blueprint
from .interface_contracts import interface_contracts_blueprint
from .finance import finance_blueprint
from .sap_articles import sap_articles_blueprint
from .ifs_fournisseurs import ifs_fournisseurs_blueprint
from .controles import controles_blueprint
from .ifs_data_articles import ifs_data_articles_blueprint
from .ifs_data_structure import ifs_data_structure_blueprint
from .ifs_data_projets import ifs_data_projets_blueprint
from .ifs_data_clients import ifs_data_clients_blueprint
from .ifs_data_pm_actions import ifs_data_pm_actions_blueprint
from .ifs_data_operations import ifs_data_operations_blueprint
from .ifs_data_ressources import ifs_data_ressources_blueprint
from .dashboard import dashboard_blueprint
from .equipment_browser import equipment_browser_blueprint
from .resource_files import resource_files_blueprint

def register_blueprints(app):
    """Enregistrement des blueprints d'API dans l'application"""
    
    # Version API
    API_PREFIX = '/api/v1'
    
    # Enregistrement des blueprints avec leur préfixe
    
    # Utilisation du blueprint d'authentification standard (même configuration dev/prod)
    app.logger.info("Utilisation du blueprint d'authentification standard avec JWT")
    app.register_blueprint(auth_blueprint, url_prefix=f'{API_PREFIX}/auth')
    
    app.register_blueprint(extraction_blueprint, url_prefix=f'{API_PREFIX}/extraction')
    app.register_blueprint(grosses_tables_blueprint, url_prefix=f'{API_PREFIX}/extraction/grosses-tables')
    app.register_blueprint(data_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(sap_views_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(ifs_tables_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(ifs_catalog_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(ifs_dictionary_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(ifs_articles_blueprint, url_prefix=f'{API_PREFIX}/data')
    app.register_blueprint(field_mapping_blueprint, url_prefix=f'{API_PREFIX}/config')
    app.register_blueprint(business_rules_blueprint, url_prefix=f'{API_PREFIX}/config')
    app.register_blueprint(transcodification_blueprint, url_prefix=f'{API_PREFIX}/config')
    app.register_blueprint(default_values_blueprint, url_prefix=f'{API_PREFIX}/config')
    # Matrice conditionnelle Site x Famille (valeurs + routage de creation) - migration 066
    app.register_blueprint(matrix_blueprint, url_prefix=f'{API_PREFIX}/config')
    app.register_blueprint(matrix_settings_blueprint, url_prefix=f'{API_PREFIX}/config')
    app.register_blueprint(users_blueprint, url_prefix=f'{API_PREFIX}/users')
    app.register_blueprint(etl_blueprint, url_prefix=f'{API_PREFIX}/config/etl')
    app.register_blueprint(export_bp, url_prefix=f'{API_PREFIX}/export')
    app.register_blueprint(import_blueprint, url_prefix=f'{API_PREFIX}/import')
    app.register_blueprint(import_generic_blueprint, url_prefix=f'{API_PREFIX}/import-generic')
    app.register_blueprint(import_config_bp, url_prefix=f'{API_PREFIX}')
    app.register_blueprint(table_structure_blueprint, url_prefix=f'{API_PREFIX}/config/table-structure')
    app.register_blueprint(resources_blueprint, url_prefix=f'{API_PREFIX}/resources')
    app.register_blueprint(maintenance_hierarchy_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    app.register_blueprint(maintenance_articles_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    app.register_blueprint(maintenance_snapshots_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    # Gammes de maintenance preventive (raw_data.pe_tools)
    app.register_blueprint(maintenance_pe_tools_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    app.register_blueprint(pe_tools_organisation_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    # Referentiel IBAU editable, decouple de SAP (clean_data.ibau_article)
    app.register_blueprint(maintenance_ibau_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    # Operations SAP des ordres non clos (lecture seule)
    app.register_blueprint(maintenance_operations_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    # Avis de maintenance SAP (QMEL/QMIH, lecture seule)
    app.register_blueprint(maintenance_notifications_blueprint, url_prefix=f'{API_PREFIX}/maintenance')
    app.register_blueprint(data_browser_blueprint, url_prefix=f'{API_PREFIX}/data-browser')
    app.register_blueprint(sap_data_explorer_blueprint, url_prefix=f'{API_PREFIX}/sap-data-explorer')
    # Structure des vues SAP (DDIC dd25l/dd26s/dd27s/dd28s) + creation dans le schema sap_view
    app.register_blueprint(sap_view_structure_blueprint, url_prefix=f'{API_PREFIX}/sap-view-structure')
    # Ecran IH02 : table unique clean_data.maintenance_object (raw_data en lecture seule)
    app.register_blueprint(ih02_hierarchy_blueprint, url_prefix=f'{API_PREFIX}/ih02-hierarchy')
    # Listes de valeurs des combobox de maintenance (Facteur de risque, Zone)
    app.register_blueprint(maintenance_lov_blueprint, url_prefix=f'{API_PREFIX}/lov')
    app.register_blueprint(backup_blueprint, url_prefix=f'{API_PREFIX}/backup')
    app.register_blueprint(settings_blueprint, url_prefix=f'{API_PREFIX}/settings')
    app.register_blueprint(ai_blueprint, url_prefix=f'{API_PREFIX}/ai')
    app.register_blueprint(ai_config_blueprint, url_prefix=f'{API_PREFIX}/ai-config')
    app.register_blueprint(hermes_blueprint, url_prefix=f'{API_PREFIX}/hermes')
    # Contrats d'interface SAP -> IFS (remplace le classeur Excel fige)
    app.register_blueprint(interface_contracts_blueprint,
                           url_prefix=f'{API_PREFIX}/interface-contracts')
    # Menu Finance : immobilisations (liste + synchronisation SAP)
    app.register_blueprint(finance_blueprint, url_prefix=f'{API_PREFIX}/finance')
    app.register_blueprint(sap_articles_blueprint, url_prefix=f'{API_PREFIX}/sap-data/articles')
    app.register_blueprint(ifs_fournisseurs_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/fournisseurs')
    # Finance > Contrôles : contradictions a faire corriger en amont du chargement IFS
    app.register_blueprint(controles_blueprint, url_prefix=f'{API_PREFIX}/controles')
    app.register_blueprint(ifs_data_articles_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/articles')
    app.register_blueprint(ifs_data_structure_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/structure')
    app.register_blueprint(ifs_data_projets_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/projets')
    app.register_blueprint(ifs_data_clients_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/clients')
    app.register_blueprint(ifs_data_pm_actions_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/pm-actions')
    app.register_blueprint(ifs_data_operations_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/operations')
    app.register_blueprint(ifs_data_ressources_blueprint, url_prefix=f'{API_PREFIX}/ifs-data/maintenance-ressources')
    app.register_blueprint(dashboard_blueprint, url_prefix=f'{API_PREFIX}/dashboard')
    app.register_blueprint(equipment_browser_blueprint, url_prefix=f'{API_PREFIX}/maintenance/equipment-browser')
    app.register_blueprint(resource_files_blueprint, url_prefix=f'{API_PREFIX}/resource-files')

    # Enregistrement des blueprints SAP
    register_sap_blueprints(app, API_PREFIX)
    
    app.logger.info('API blueprints enregistrés')
