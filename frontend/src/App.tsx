import { Box, CircularProgress } from '@mui/material';
import { useEffect } from 'react';
import { useDispatch, useSelector } from 'react-redux';
import { Navigate, Route, Routes, useLocation } from 'react-router-dom';
import Layout from './components/layout/Layout';
import ExportQueriesManagement from './pages/admin/ExportQueriesManagement';
import { ImportTypesConfiguration } from './pages/admin/ImportTypesConfiguration';
import AssistantIA from './pages/AssistantIA';
import Configuration from './pages/Configuration';
import HermesChat from './pages/HermesChat';
import ConfigurationIA from './pages/ConfigurationIA';
import Dashboard from './pages/Dashboard';
import DataBrowserPage from './pages/DataBrowser';
import DataLoadingPage from './pages/dataLoading/DataLoadingPage';
import DefaultValuesManagement from './pages/DefaultValuesManagement';
import MatriceParametres from './pages/MatriceParametres';
import MatriceSiteFamille from './pages/MatriceSiteFamille';
import EquipmentPage from './pages/EquipmentPage';
import ExportArticles from './pages/ExportArticles.tsx';
import ExportClients from './pages/ExportClients';
import ExportData from './pages/ExportData';
import ExportFournisseurs from './pages/ExportFournisseurs';
import ExportMaintenance from './pages/ExportMaintenance';
import ExportOperation from './pages/ExportOperation';
import ExportCommandeAchat from './pages/ExportCommandeAchat';
import { AccountBalance as AccountBalanceIcon } from '@mui/icons-material';
import Finance from './pages/Finance';
import FinanceImmobilisations from './pages/FinanceImmobilisations';
import FinanceCommandesAchat from './pages/FinanceCommandesAchat';
import FinanceComptes from './pages/FinanceComptes';
import FinanceHistoriqueCouts from './pages/FinanceHistoriqueCouts';
import FinanceCentresCout from './pages/FinanceCentresCout';
import FinanceClients from './pages/FinanceClients';
import FinanceClientFiche from './pages/FinanceClientFiche';
import FinanceFournisseurs from './pages/FinanceFournisseurs';
import FinanceControles from './pages/FinanceControles';
import ControleDomaine from './pages/ControleDomaine';
import FournisseursManquants from './pages/FournisseursManquants';
import FinanceArticles from './pages/FinanceArticles';
import FinanceArticlesImport from './pages/FinanceArticlesImport';
import ExportPmAction from './pages/ExportPmAction';
import ExportProjects from './pages/ExportProjects';
import ExportStructureMaintenance from './pages/ExportStructureMaintenance';
import Extraction from './pages/Extraction';
import ExtractionHub from './pages/ExtractionHub';
import MetadataExtraction from './pages/MetadataExtraction';
import TextesExtraction from './pages/TextesExtraction';
import GrossesTables from './pages/GrossesTables';
import FieldMappingManagement from './pages/FieldMappingManagement';
import IfsCatalog from './pages/IfsCatalog';
import IfsTableCatalog from './pages/IfsTableCatalog';
import IfsViewCatalog from './pages/IfsViewCatalog';
import IfsData from './pages/IfsData';
import IfsDataArticles from './pages/IfsDataArticles';
import IfsDataStructure from './pages/IfsDataStructure';
import IfsDataProjets from './pages/IfsDataProjets';
import IfsDataPmActions from './pages/IfsDataPmActions';
import IfsDataOperations from './pages/IfsDataOperations';
import IfsDataRessources from './pages/IfsDataRessources';
import IfsDataClients from './pages/IfsDataClients';
import IfsDataFournisseurs from './pages/IfsDataFournisseurs';
import IH02HierarchyPage from './pages/IH02HierarchyPage';
import ImportArticlesPage from './pages/ImportArticles';
import InterfaceContractsPage from './pages/InterfaceContracts';
import ImportClientsSimple from './pages/ImportClientsSimple';
import ImportDataPage from './pages/ImportData';
import ImportDetailsPage from './pages/ImportDetailsPage';
import ImportEtatsAvancementPage from './pages/ImportEtatsAvancement';
import ImportGenericPage from './pages/ImportGeneric';
import ImportHistoryPage from './pages/ImportHistoryPage';
import ImportProjetsPage from './pages/ImportProjets';
import ImportRessourcesPage from './pages/ImportRessources';
import ImportUsersPage from './pages/ImportUsers';
import IntelligenceArtificielle from './pages/IntelligenceArtificielle';
import ListesValeurs from './pages/ListesValeurs';
import Login from './pages/Login';
import MaintenanceArticlesPage from './pages/MaintenanceArticlesPage';
import MaintenanceHierarchyPage from './pages/MaintenanceHierarchyPage';
import MaintenancePage from './pages/MaintenancePage';
import MaintenanceBackupsPage from './pages/MaintenanceBackupsPage';
import MaintenancePeToolsPage from './pages/MaintenancePeToolsPage';
import MaintenancePeToolsOrganisationsPage from './pages/MaintenancePeToolsOrganisationsPage';
import MaintenanceIbauPage from './pages/MaintenanceIbauPage';
import MaintenanceLovPage from './pages/MaintenanceLovPage';
import MaintenanceOperationsPage from './pages/MaintenanceOperationsPage';
import MaintenanceOrderDetailPage from './pages/MaintenanceOrderDetailPage';
import MaintenanceNotificationsPage from './pages/MaintenanceNotificationsPage';
import MaintenanceNotificationDetailPage from './pages/MaintenanceNotificationDetailPage';
import MaintenancePlansDerniereExecPage from './pages/MaintenancePlansDerniereExecPage';
import MaintenanceControlesPage from './pages/MaintenanceControlesPage';
import MaintenanceCentresCoutsPage from './pages/MaintenanceCentresCoutsPage';
import MaintenancePeToolDetailPage from './pages/MaintenancePeToolDetailPage';
import ModeEmploi from './pages/ModeEmploi';
import Parametres from './pages/Parametres';
import ProjectDetailPage from './pages/ProjectDetailPage';
import ProjectsPage from './pages/ProjectsPage';
import ModelProjectPage from './pages/ModelProjectPage';
import ProjetsAReprendre from './pages/ProjetsAReprendre';
import ReglesGestion from './pages/ReglesGestion';
import ResetPassword from './pages/ResetPassword';
import ResourceDetailPage from './pages/ResourceDetailPage';
import ResourceFilePage from './pages/resources/ResourceFilePage';
import ResourcesPage from './pages/ResourcesPage';
import ResultatsIA from './pages/ResultatsIA';
import SapArticles from './pages/SapArticles';
import SapData from './pages/SapData';
import SapDataClients from './pages/SapDataClients';
import SapDataExplorerPage from './pages/SapDataExplorer';
import SapDataFournisseurs from './pages/SapDataFournisseurs';
import SapTableCatalog from './pages/SapTableCatalog';
import SapViewStructure from './pages/SapViewStructure';
import SecurityPage from './pages/security/SecurityPage';
import SharePointProjectsPage from './pages/SharePointProjectsPage';
import SharePointResourcesPage from './pages/SharePointResourcesPage';
import SharePointUsersPage from './pages/SharePointUsersPage';
import SmtpConfigPage from './pages/SmtpConfigPage';
import TableStructureManagement from './pages/TableStructureManagementNew';
import TranscodificationManagement from './pages/TranscodificationManagement';
import UserDetailPage from './pages/UserDetailPage';
import { AppDispatch, RootState } from './store';
import { fetchCurrentUser } from './store/slices/authSlice';

// Composant pour protéger les routes qui nécessitent une authentification
const ProtectedRoute = ({ children }: { children: JSX.Element }) => {
  const { isAuthenticated, status } = useSelector((state: RootState) => state.auth);
  const location = useLocation();
  
  // Afficher un spinner pendant la vérification de l'authentification
  if (status === 'loading') {
    return (
      <Box sx={{ display: 'flex', justifyContent: 'center', alignItems: 'center', height: '100vh' }}>
        <CircularProgress />
      </Box>
    );
  }

  // Toujours vérifier l'authentification (même en développement)
  if (!isAuthenticated) {
    return <Navigate to="/login" state={{ from: location }} replace />;
  }

  // Rendre le composant enfant si authentifié
  return children;
};

function App() {
  const dispatch = useDispatch<AppDispatch>();
  const { isAuthenticated, token } = useSelector((state: RootState) => state.auth);

  useEffect(() => {
    // Resynchroniser l'utilisateur avec le backend dès qu'un token existe, même si un
    // utilisateur est déjà en cache (localStorage) : sinon un changement de rôle fait par un
    // admin (operator -> admin) n'est jamais vu tant que l'utilisateur ne se déconnecte pas.
    // L'utilisateur en cache sert d'affichage immédiat, /auth/me fait foi.
    if (token && isAuthenticated) {
      dispatch(fetchCurrentUser());
    }
  }, [dispatch, token, isAuthenticated]);

  return (
    <Box sx={{ display: 'flex', height: '100vh' }}>
      <Routes>
        {/* Routes accessibles sans authentification */}
        <Route path="/login" element={<Login />} />
        <Route path="/reset-password" element={<ResetPassword />} />

        {/* Routes protégées (nécessitent une authentification) */}
        <Route path="/" element={
          <ProtectedRoute>
            <Layout />
          </ProtectedRoute>
        }>
          <Route index element={<Dashboard />} />
          <Route path="extraction" element={<ExtractionHub />} />
          <Route path="extraction/data" element={<Extraction />} />
          <Route path="extraction/new" element={<Extraction mode="new" />} />
          <Route path="extraction/history" element={<Extraction mode="history" />} />
          <Route path="extraction/metadata" element={<MetadataExtraction />} />
          <Route path="extraction/textes" element={<TextesExtraction />} />
          <Route path="extraction/grosses-tables" element={<GrossesTables />} />
          <Route path="extraction/status" element={<Extraction mode="status" />} />
          
          {/* Redirection du menu Données vers la page d'accueil */}
          <Route path="data" element={<Navigate to="/" replace />} />
          <Route path="data/:tableName" element={<Navigate to="/" replace />} />
          
          {/* Routes pour les données SAP */}
          <Route path="sap-data" element={<SapData />} />
          <Route path="sap-data/fournisseurs" element={<SapDataFournisseurs />} />
          <Route path="sap-data/clients" element={<SapDataClients />} />
          <Route path="sap-data/articles" element={<SapArticles />} />
          <Route path="sap-data/catalog" element={<SapTableCatalog />} />
          <Route path="sap-data/explorer" element={<SapDataExplorerPage />} />
          <Route path="sap-data/views" element={<SapViewStructure />} />
          <Route path="sap-raw-data" element={<Navigate to="/sap-data" replace />} />
          
          {/* Routes pour les données IFS */}
          <Route path="ifs-data" element={<IfsData />} />
          <Route path="ifs-data/catalog" element={<IfsCatalog />} />
          <Route path="ifs-data/table-catalog" element={<IfsTableCatalog />} />
          <Route path="ifs-data/views" element={<IfsViewCatalog />} />
          <Route path="ifs-data/clients" element={<IfsDataClients />} />
          <Route path="ifs-data/fournisseurs" element={<IfsDataFournisseurs />} />
          <Route path="ifs-data/articles" element={<IfsDataArticles />} />
          <Route path="ifs-data/structure" element={<IfsDataStructure />} />
          <Route path="ifs-data/projets" element={<IfsDataProjets />} />
          <Route path="ifs-data/pm-actions" element={<IfsDataPmActions />} />
          <Route path="ifs-data/operations" element={<IfsDataOperations />} />
          <Route path="ifs-data/maintenance-ressources" element={<IfsDataRessources />} />
          <Route path="ifs-target-data" element={<Navigate to="/ifs-data" replace />} />
          
          {/* Routes pour les projets */}
          <Route path="projets" element={<ProjectsPage />} />
          <Route path="projets/modele" element={<ModelProjectPage />} />
          <Route path="projets/a-reprendre" element={<ProjetsAReprendre />} />
          
          {/* Routes pour les ressources */}
          <Route path="ressources" element={<ResourcesPage />} />
          <Route path="ressources/detail-file" element={<ResourceFilePage fichier="detail-file" />} />
          <Route path="ressources/connection" element={<ResourceFilePage fichier="connection" />} />
          <Route path="ressources/availability" element={<ResourceFilePage fichier="availability" />} />
          <Route path="ressources/parent" element={<ResourceFilePage fichier="parent" />} />
          <Route path="ressources/maint-person" element={<ResourceFilePage fichier="maint-person" />} />
          <Route path="ressources/ifs-person" element={<ResourceFilePage fichier="ifs-person" />} />
          
          {/* Route pour le chargement des données */}
          <Route path="data-loading" element={<DataLoadingPage />} />
          
          {/* Route pour l'explorateur de données */}
          <Route path="data-browser" element={<DataBrowserPage />} />

          {/* Contrats d'interface SAP -> IFS (deep link par table pour envoi
              d'un lien direct au metier) */}
          <Route path="interface-contracts/:tableCible?" element={<InterfaceContractsPage />} />
          
          {/* Routes pour l'import des données */}
          <Route path="data-import" element={<ImportDataPage />} />
          <Route path="import" element={<ImportDataPage />} />
          <Route path="import/generic" element={<ImportGenericPage />} />
          <Route path="import/history" element={<ImportHistoryPage />} />
          <Route path="import/details/:jobUuid" element={<ImportDetailsPage />} />
          <Route path="import/articles" element={<ImportArticlesPage />} />
          <Route path="import/clients" element={<ImportClientsSimple />} />
          <Route path="import/projets" element={<ImportProjetsPage />} />
          <Route path="import/etats-avancement" element={<ImportEtatsAvancementPage />} />
          <Route path="import/ressources" element={<ImportRessourcesPage />} />
          <Route path="import/users" element={<ImportUsersPage />} />
          <Route path="import/sharepoint-projects" element={<SharePointProjectsPage />} />
          <Route path="import/sharepoint-resources" element={<SharePointResourcesPage />} />
          <Route path="import/sharepoint-users" element={<SharePointUsersPage />} />
          <Route path="ressources/detail/:resourceId" element={<ResourceDetailPage />} />
          <Route path="users/detail/:userId" element={<UserDetailPage />} />
          <Route path="projets/detail/:projectId" element={<ProjectDetailPage />} />
          
          {/* Routes pour l'export des données */}
          <Route path="data-exports" element={<ExportData />} />
          <Route path="export/fournisseurs" element={<ExportFournisseurs />} />
          <Route path="export/articles" element={<ExportArticles />} />
          <Route path="export/maintenance" element={<ExportMaintenance />} />
          <Route path="export/pm-action" element={<ExportPmAction />} />
          <Route path="export/operations" element={<ExportOperation />} />
          <Route path="finance" element={<Finance />} />
          <Route path="finance/immobilisations" element={<FinanceImmobilisations />} />
          <Route path="finance/commandes-achat" element={<FinanceCommandesAchat />} />
          <Route path="finance/comptes" element={<FinanceComptes />} />
          <Route path="finance/historique-couts" element={<FinanceHistoriqueCouts />} />
          <Route path="finance/centres-cout" element={<FinanceCentresCout />} />
          <Route path="finance/fournisseurs" element={<FinanceFournisseurs />} />
          <Route path="finance/controles" element={<FinanceControles />} />
          <Route path="finance/controles/fournisseurs-manquants" element={<FournisseursManquants />} />
          <Route
            path="finance/controles/fournisseurs"
            element={(
              <ControleDomaine
                key="fournisseurs"
                domaine="fournisseurs"
                titre="Contrôle fournisseurs"
                unite="fournisseurs"
                numero="N° fournisseur SAP"
                description={"Contradictions à faire corriger en amont (SAP, fichier validé) avant le chargement dans IFS, "
                  + "calculées en direct sur le périmètre de l'écran Finance > Fournisseurs. Les contrôles « Tables IFS "
                  + "chargées » portent sur le dernier « Charger les tables IFS ». Le rapport Excel contient la synthèse "
                  + "et une ligne par fournisseur et contrôle, avec la correction attendue."}
              />
            )}
          />
          <Route
            path="finance/controles/clients"
            element={(
              <ControleDomaine
                key="clients"
                domaine="clients"
                titre="Contrôle clients"
                unite="clients"
                numero="N° client"
                description={"Contradictions à faire corriger en amont (fichiers des contrôleurs, SAP) avant le chargement "
                  + "dans IFS, calculées en direct sur les clients de l'écran Finance > Clients : contrôles de son onglet "
                  + "Contrôles et contrôles de validité (SIREN, TVA, adresse, doublons). Le rapport Excel contient la "
                  + "synthèse et une ligne par client et contrôle, avec la correction attendue."}
              />
            )}
          />
          <Route path="finance/clients" element={<FinanceClients />} />
          <Route path="finance/clients/:cle" element={<FinanceClientFiche />} />
          <Route path="finance/articles" element={<FinanceArticles />} />
          <Route path="finance/articles/import" element={<FinanceArticlesImport />} />
          <Route path="export/commandes-achat" element={<ExportCommandeAchat />} />
          <Route
            path="export/immobilisations"
            element={
              <ExportCommandeAchat
                category="Immobilisation"
                title="Export Immobilisations"
                description="Exportez les immobilisations SAP STJN au format de l'extraction transmise aux métiers (une ligne par immobilisation, valeurs et VNC à l'ouverture de l'exercice), en ZIP contenant un fichier CSV."
                fileType="immobilisation"
                icon={<AccountBalanceIcon sx={{ fontSize: 32, mr: 2, color: '#5d4037' }} />}
              />
            }
          />
          <Route path="export/structure-maintenance" element={<ExportStructureMaintenance />} />
          <Route path="maintenance" element={<MaintenancePage />} />
          <Route path="maintenance/controles" element={<MaintenanceControlesPage />} />
          <Route path="maintenance/controles/centres-couts" element={<MaintenanceCentresCoutsPage />} />
          <Route path="maintenance/hierarchy" element={<MaintenanceHierarchyPage />} />
          <Route path="maintenance/equipment" element={<EquipmentPage />} />
          <Route path="maintenance/articles" element={<MaintenanceArticlesPage />} />
          <Route path="maintenance/articles/ersa" element={<MaintenanceArticlesPage fixedMtart="ERSA" />} />
          <Route path="maintenance/articles/ibau" element={<MaintenanceArticlesPage fixedMtart="IBAU" />} />
          <Route path="maintenance/articles/nlag" element={<MaintenanceArticlesPage fixedMtart="NLAG" />} />
          <Route path="maintenance/ih02" element={<IH02HierarchyPage />} />
          <Route path="maintenance/backups" element={<MaintenanceBackupsPage />} />
          <Route path="maintenance/pe-tools" element={<MaintenancePeToolsPage />} />
          <Route path="maintenance/pe-tools/:rawId" element={<MaintenancePeToolDetailPage />} />
          <Route path="maintenance/pe-tools-organisations" element={<MaintenancePeToolsOrganisationsPage />} />
          <Route path="maintenance/ibau" element={<MaintenanceIbauPage />} />
          <Route path="maintenance/lov" element={<MaintenanceLovPage />} />
          <Route path="maintenance/operations" element={<MaintenanceOperationsPage />} />
          <Route path="maintenance/operations/:ordre" element={<MaintenanceOrderDetailPage />} />
          <Route path="maintenance/avis" element={<MaintenanceNotificationsPage />} />
          <Route path="maintenance/avis/:avis" element={<MaintenanceNotificationDetailPage />} />
          <Route path="maintenance/plans-derniere-execution" element={<MaintenancePlansDerniereExecPage />} />
          <Route path="maintenance/assistant" element={<HermesChat profile="maintenance" />} />
          <Route path="export/clients" element={<ExportClients />} />
          <Route path="export/projets" element={<ExportProjects />} />
          
          {/* Route Assistant IA */}
          <Route path="intelligence-artificielle" element={<IntelligenceArtificielle />} />
          <Route path="assistant-ia" element={<AssistantIA />} />
          <Route path="resultats-ia" element={<ResultatsIA />} />
          <Route path="configuration-ia" element={<ConfigurationIA />} />
          <Route path="trimet" element={<HermesChat />} />
          <Route path="hermes" element={<Navigate to="/trimet" replace />} />

          {/* Modes d'emploi (guides HTML servis depuis public/guides/) */}
          <Route path="mode-emploi" element={<ModeEmploi />} />

          {/* Routes pour la configuration */}
          <Route path="configuration" element={<Configuration />} />
          <Route path="configuration/field-mappings" element={<FieldMappingManagement />} />
          <Route path="configuration/transcodifications" element={<TranscodificationManagement />} />
          <Route path="configuration/valeurs-defaut" element={<DefaultValuesManagement />} />
          <Route path="configuration/matrice-site-famille" element={<MatriceSiteFamille />} />
          <Route path="configuration/matrice-parametres" element={<MatriceParametres />} />
          <Route path="configuration/security" element={<SecurityPage />} />
          <Route path="configuration/table-structure" element={<TableStructureManagement />} />
          <Route path="configuration/smtp" element={<SmtpConfigPage />} />

          {/* Routes pour la configuration */}
          <Route path="transcodification" element={<TranscodificationManagement />} />
          <Route path="mapping-champs" element={<FieldMappingManagement />} />
          <Route path="regles-gestion" element={<ReglesGestion />} />
          <Route path="parametres" element={<Parametres />} />
          <Route path="listes-valeurs" element={<ListesValeurs />} />
          
          {/* Routes d'administration */}
          <Route path="admin/export-queries" element={<ExportQueriesManagement />} />
          <Route path="admin/import-types" element={<ImportTypesConfiguration />} />
        </Route>

        {/* Redirection des routes inconnues vers la page d'accueil */}
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </Box>
  );
}

export default App;
