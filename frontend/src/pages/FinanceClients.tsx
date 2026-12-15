import {
    Calculate as CalculIcon,
    FactCheck as ControleIcon,
    FileDownload as ExcelIcon,
    FileUpload as ImportIcon,
    People as ClientIcon,
    Search as SearchIcon,
    Sync as SyncIcon,
} from '@mui/icons-material';
import {
    Alert,
    Box,
    Button,
    Chip,
    Dialog,
    DialogActions,
    DialogContent,
    DialogTitle,
    FormControl,
    InputAdornment,
    InputLabel,
    LinearProgress,
    MenuItem,
    Paper,
    Select,
    Tab,
    Table,
    TableBody,
    TableCell,
    TableContainer,
    TableHead,
    TablePagination,
    TableRow,
    Tabs,
    TextField,
    Tooltip,
    Typography,
} from '@mui/material';
import React, { useCallback, useEffect, useState } from 'react';
import FicheClient from '../components/finance/FicheClient';
import api from '../services/api';

// Même logique que FinanceFournisseurs. Sources : classeur des contrôleurs de gestion (migration 148),
// clean_data.v_finance_client relit KNA1 / KNB1 / KNVV pour les clients SAP.

type Row = Record<string, string | number | null>;
type Vue = 'clients' | 'clients_sap' | 'adresses' | 'mails' | 'controles' | 'tva' | 'codes_tva' | 'termes';

const ONGLETS: { value: Vue; label: string; recherche: string; description: string }[] = [
  { value: 'clients', label: 'Clients', recherche: 'N° client, N° IFS, nom, mnémonique, ville, TVA, SIREN…',
    description: 'Tous les clients du fichier : AS400 (numéro S… / D…) et SAP (numéro numérique).' },
  { value: 'clients_sap', label: 'Clients SAP', recherche: 'N° client, N° IFS, nom, mnémonique, ville, TVA, SIREN…',
    description: 'Clients gérés dans SAP : nom, adresse, téléphones, n° fiscaux, blocages, société (KNB1) et organisation commerciale (KNVV) relus de SAP.' },
  { value: 'adresses', label: 'Adresses', recherche: 'N° IFS, mnémo, client, ID adresse, nom, ville, pays, incoterm…',
    description: "Adresses du fichier CLIENT_ADRESSE avec incoterm, onglet Extraction FABIEN : l'ID 1 est l'adresse de facturation et de document, les autres ID sont des adresses de livraison. Rattachées au client AS400 par le mnémo ; une correction des contrôleurs remplace l'adresse ID 1." },
  { value: 'mails', label: 'Mails', recherche: 'N° IFS, mnémo, client, ID adresse, mail…',
    description: "Mails des adresses clients (fichier adresse_dest_mail, onglet Travail), reliés à l'adresse par le N° IFS et l'ID adresse." },
  { value: 'controles', label: 'Contrôles', recherche: 'Contrôle, N° IFS, N° client, client, détail…',
    description: "Incohérences dans les fichiers des contrôleurs (clients, TVA, termes, adresses, mails, corrections) et contradictions avec SAP. Erreur = à corriger avant la reprise IFS, Alerte = à vérifier, Info = pour information. Cliquer sur un contrôle de la synthèse pour n'afficher que ses lignes." },
  { value: 'tva', label: 'Codes TVA SAP', recherche: 'Compte, client, code TVA…',
    description: 'Code TVA SAP de chaque compte client et son code TVA IFS ; Écart = le code TVA IFS du client diffère de cette correspondance.' },
  { value: 'codes_tva', label: 'Table des codes TVA', recherche: 'Code SAP, code IFS, libellé…',
    description: 'Correspondance des codes TVA SAP vers IFS.' },
  { value: 'termes', label: 'Termes de règlement', recherche: 'Code, libellé…',
    description: 'Conditions de paiement IFS (clients, fournisseurs) et modes de calcul des échéances.' },
];

interface SyncStatus {
  status: 'never' | 'running' | 'completed' | 'failed';
  step?: string;
  progress?: number;
  error?: string | null;
  rows?: number | null;
  started_at?: string;
  finished_at?: string | null;
}

interface Colonne { key: string; label: string; kind: 'date' | 'text' }

interface SyntheseControle { gravite: string; categorie: string; controle: string; nombre: number }

const GRAVITE_COULEUR: Record<string, 'error' | 'warning' | 'info'> = { Erreur: 'error', Alerte: 'warning', Info: 'info' };

interface ListResponse {
  controles: SyntheseControle[] | null;
  rows: Row[];
  total: number;
  stats: {
    total: number; sap: number; as400: number; sans_ifs: number; absents_sap: number;
    sap_nouveau: number; date_arrete: string | null; adresses_sans_client: number;
    bloques_sap: number; ecarts_tva: number; importe_le: string | null; adresses: number; mails: number;
    sans_facturation: number; livraisons_sans_mail: number; ecarts_tva_adresse: number; corrections: number;
  };
  colonnes: Colonne[];
  sync: SyncStatus | null;
}

const formatCell = (v: string | number | null, kind: Colonne['kind']) => {
  if (v == null || v === '') return '';
  return kind === 'date' ? new Date(String(v)).toLocaleDateString('fr-FR') : String(v);
};

const formatDateTime = (iso?: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR') : '');

const STATUT_COULEUR: Record<string, 'success' | 'warning' | 'error'> = {
  'Trouvé': 'success', 'Bloqué / supprimé': 'warning', 'Absent de SAP': 'error',
};

const FinanceClients: React.FC = () => {
  const [vue, setVue] = useState<Vue>('clients');
  const [data, setData] = useState<ListResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);
  const [search, setSearch] = useState('');
  const [searchInput, setSearchInput] = useState('');
  const [origine, setOrigine] = useState('');
  const [statut, setStatut] = useState('');
  const [source, setSource] = useState('');
  const [gravite, setGravite] = useState('');
  const [dateArrete, setDateArrete] = useState('');
  const [sync, setSync] = useState<SyncStatus | null>(null);
  const [exporting, setExporting] = useState(false);
  const [importOpen, setImportOpen] = useState(false);
  const [importFile, setImportFile] = useState<File | null>(null);
  const [importing, setImporting] = useState(false);
  const [importResult, setImportResult] = useState<string | null>(null);
  const [fiche, setFiche] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      setLoading(true);
      setError(null);
      const res = await api.get<ListResponse>('/finance/clients', {
        params: { vue, search, origine, statut, source, gravite, page: page + 1, page_size: pageSize },
      });
      setData(res.data);
      setSync(res.data.sync);
      // Pré-remplit la date enregistrée, sans écraser une saisie
      setDateArrete((d) => d || res.data.stats.date_arrete || '');
    } catch (err) {
      console.error('Erreur chargement clients:', err);
      setError('Erreur lors du chargement des clients');
    } finally {
      setLoading(false);
    }
  }, [vue, page, pageSize, search, origine, statut, source, gravite]);

  useEffect(() => {
    load();
  }, [load]);

  useEffect(() => {
    if (sync?.status !== 'running') return undefined;
    const timer = setInterval(async () => {
      try {
        const res = await api.get<SyncStatus>('/finance/clients/sync');
        setSync(res.data);
        if (res.data.status !== 'running') load();
      } catch (err) {
        console.error('Erreur statut synchronisation:', err);
      }
    }, 5000);
    return () => clearInterval(timer);
  }, [sync?.status, load]);

  // 'sap' : extraction KNA1, KNB1, KNVV ; 'mf' : enregistre seulement la date d'arrêté
  const handleSync = async (src: 'sap' | 'mf') => {
    try {
      setError(null);
      const res = await api.post<SyncStatus>('/finance/clients/sync', { source: src, date_arrete: dateArrete || null });
      setSync(res.data);
    } catch (err: any) {
      if (err?.response?.status === 409) setSync(err.response.data);
      else setError(err?.response?.data?.error ?? 'Impossible de lancer la synchronisation');
    }
  };

  const handleImport = async () => {
    if (!importFile) return;
    const form = new FormData();
    form.append('file', importFile);
    try {
      setImporting(true);
      setError(null);
      const res = await api.post('/finance/clients/import', form, { headers: { 'Content-Type': 'multipart/form-data' } });
      const libelles: Record<string, string> = {
        clients: 'clients', ajoutes_onglet_sap: "présents seulement dans l'onglet CLIENTS SAP", tva: 'comptes TVA',
        codes_tva: 'codes TVA', termes: 'termes de règlement', adresses: 'adresses', mails: 'mails',
        corrections: 'corrections de facturation',
      };
      setImportResult(`Importé : ${Object.entries(res.data as Record<string, number>)
        .map(([k, n]) => `${n} ${libelles[k] ?? k}`).join(', ')}.`);
      setImportOpen(false);
      setImportFile(null);
      load();
    } catch (err: any) {
      setError(err?.response?.data?.error ?? "Erreur lors de l'import du fichier");
      setImportOpen(false);
    } finally {
      setImporting(false);
    }
  };

  const handleExport = async () => {
    try {
      setExporting(true);
      setError(null);
      const res = await api.get('/finance/clients/export.xlsx', { params: { search: vue === 'clients' ? search : '', origine, statut, source }, responseType: 'blob' });
      const match = /filename="?([^";]+)"?/.exec(res.headers['content-disposition'] ?? '');
      const url = window.URL.createObjectURL(res.data);
      const link = document.createElement('a');
      link.href = url;
      link.download = match?.[1] ?? 'clients.xlsx';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Erreur export Excel clients:', err);
      setError("Erreur lors de l'export Excel");
    } finally {
      setExporting(false);
    }
  };

  const running = sync?.status === 'running';
  const stats = data?.stats;
  const colonnes = data?.colonnes ?? [];
  const ongletClients = vue === 'clients' || vue === 'clients_sap';

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2, flexWrap: 'wrap' }}>
        <ClientIcon sx={{ fontSize: 32, color: '#1565c0' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Clients
        </Typography>
        <Box sx={{ ml: 'auto', display: 'flex', gap: 1, alignItems: 'center', flexWrap: 'wrap' }}>
          <Tooltip title="Les clients absents du fichier et créés dans SAP à partir de cette date sont ajoutés (source SAP_NOUVEAU)">
            <TextField
              size="small"
              type="date"
              label="Date d'arrêté"
              value={dateArrete}
              onChange={(e) => setDateArrete(e.target.value)}
              InputLabelProps={{ shrink: true }}
            />
          </Tooltip>
          <Tooltip title="Applique la date d'arrêté saisie sur les tables SAP déjà extraites, sans appeler SAP">
            <span>
              <Button variant="outlined" startIcon={<CalculIcon />} onClick={() => handleSync('mf')} disabled={running || !dateArrete}>
                Calculer
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Ré-extrait de SAP KNA1, KNB1 et KNVV : nom, adresse, n° fiscaux, blocages, société et organisation commerciale des clients SAP sont relus de SAP">
            <span>
              <Button variant="contained" startIcon={<SyncIcon />} onClick={() => handleSync('sap')} disabled={running}>
                {running ? 'Synchronisation…' : 'Synchroniser SAP'}
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Relève toutes les incohérences des fichiers et les contradictions avec SAP (onglet Contrôles)">
            <span>
              <Button
                variant="outlined"
                color="warning"
                startIcon={<ControleIcon />}
                onClick={() => {
                  setSearch(''); setSearchInput(''); setGravite(''); setPage(0);
                  if (vue === 'controles') load(); else setVue('controles');
                }}
                disabled={loading}
              >
                Contrôler
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Un fichier des contrôleurs (liste des clients, adresses, mails ou corrections de facturation) ou l'export de cet écran, reconnu à ses en-têtes">
            <span>
              <Button variant="outlined" startIcon={<ImportIcon />} onClick={() => setImportOpen(true)} disabled={running}>
                Importer le fichier
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Classeur réimportable : Clients, Code TVA SAP, Codes Terme règlement, CLIENTS SAP, Adresses, Mails, Corrections facturation">
            <span>
              <Button variant="outlined" color="success" startIcon={<ExcelIcon />} onClick={handleExport} disabled={exporting || !stats?.total}>
                {exporting ? 'Export…' : 'Exporter Excel'}
              </Button>
            </span>
          </Tooltip>
        </Box>
      </Box>

      <Alert severity="info" sx={{ mb: 2 }}>
        Le fichier des contrôleurs de gestion fait foi pour le N° IFS, le code TVA IFS, le terme de règlement, le mnémonique,
        la dématérialisation et pour les clients AS400. Pour un client SAP trouvé dans KNA1, les autres colonnes viennent de SAP.
        SAP_NOUVEAU = client absent du fichier, créé dans SAP à partir de la date d'arrêté, non marqué pour suppression.
        Le mnémo est l'ID client AS400. Cliquer sur un client pour ouvrir sa fiche (adresses, mails, TVA, SAP).
      </Alert>

      <Tabs value={vue} onChange={(_, v: Vue) => { setVue(v); setPage(0); }} sx={{ mb: 1 }}>
        {ONGLETS.map((o) => <Tab key={o.value} value={o.value} label={o.label} />)}
      </Tabs>
      <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>
        {ONGLETS.find((o) => o.value === vue)?.description}
      </Typography>

      {stats && (
        <Box sx={{ display: 'flex', gap: 1, mb: 2, flexWrap: 'wrap' }}>
          <Chip label={`${stats.total} clients`} color="primary" />
          <Chip label={`${stats.sap} SAP`} />
          <Chip label={`${stats.as400} AS400`} />
          {stats.sap_nouveau > 0 && <Chip label={`${stats.sap_nouveau} SAP_NOUVEAU`} color="warning" />}
          <Chip label={stats.date_arrete ? `Date d'arrêté : ${formatCell(stats.date_arrete, 'date')}` : "Date d'arrêté non renseignée"} variant="outlined" />
          {stats.sans_ifs > 0 && <Chip label={`${stats.sans_ifs} sans N° IFS`} color="warning" />}
          {stats.absents_sap > 0 && <Chip label={`${stats.absents_sap} absents de SAP`} color="error" />}
          {stats.bloques_sap > 0 && <Chip label={`${stats.bloques_sap} bloqués / supprimés dans SAP`} color="warning" />}
          {stats.ecarts_tva > 0 && <Chip label={`${stats.ecarts_tva} écarts de code TVA`} color="warning" />}
          <Chip label={`${stats.adresses} adresses`} variant="outlined" />
          <Chip label={`${stats.mails} mails`} variant="outlined" />
          {stats.sans_facturation > 0 && <Chip label={`${stats.sans_facturation} clients sans adresse de facturation`} color="warning" />}
          {stats.adresses_sans_client > 0 && <Chip label={`${stats.adresses_sans_client} adresses sans client (mnémo inconnu)`} color="error" />}
          {stats.livraisons_sans_mail > 0 && <Chip label={`${stats.livraisons_sans_mail} adresses de livraison sans mail`} color="warning" />}
          {stats.ecarts_tva_adresse > 0 && <Chip label={`${stats.ecarts_tva_adresse} adresses avec un autre code TVA que le client`} color="warning" />}
          {stats.corrections > 0 && <Chip label={`${stats.corrections} adresses de facturation corrigées`} color="info" />}
          {stats.importe_le && <Chip label={`Fichier importé le ${formatDateTime(stats.importe_le)}`} variant="outlined" />}
        </Box>
      )}

      {running && (
        <Alert severity="info" sx={{ mb: 2 }}>
          {sync?.step} — démarrée le {formatDateTime(sync?.started_at)}
          <LinearProgress variant="determinate" value={sync?.progress ?? 0} sx={{ mt: 1 }} />
        </Alert>
      )}
      {sync?.status === 'completed' && (
        <Alert severity="success" sx={{ mb: 2 }}>
          Dernier calcul le {formatDateTime(sync.finished_at)} : {sync.rows} clients.
        </Alert>
      )}
      {sync?.status === 'failed' && (
        <Alert severity="error" sx={{ mb: 2 }}>
          Échec le {formatDateTime(sync.finished_at)} : {sync.error}
        </Alert>
      )}
      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}
      {importResult && <Alert severity="success" sx={{ mb: 2 }} onClose={() => setImportResult(null)}>{importResult}</Alert>}

      <Dialog open={importOpen} onClose={() => !importing && setImportOpen(false)} maxWidth="sm" fullWidth>
        <DialogTitle>Importer le fichier des clients</DialogTitle>
        <DialogContent sx={{ display: 'flex', flexDirection: 'column', gap: 2, pt: '8px !important' }}>
          <Typography variant="body2" color="text.secondary">
            Classeur des contrôleurs de gestion ou export de cet écran. Le premier onglet donne la liste des clients,
            l'onglet « CLIENTS SAP » ajoute ceux qui n'y figurent pas, « Code TVA SAP » et « Codes Terme règlement »
            remplacent les tables de référence. Les données importées remplacent les précédentes.
          </Typography>
          <Button variant="outlined" component="label">
            {importFile ? importFile.name : 'Choisir le fichier Excel (.xlsx)'}
            <input hidden type="file" accept=".xlsx" onChange={(e) => setImportFile(e.target.files?.[0] ?? null)} />
          </Button>
        </DialogContent>
        <DialogActions>
          <Button onClick={() => setImportOpen(false)} disabled={importing}>Annuler</Button>
          <Button variant="contained" onClick={handleImport} disabled={!importFile || importing}>
            {importing ? 'Import…' : 'Importer'}
          </Button>
        </DialogActions>
      </Dialog>

      {vue === 'controles' && data?.controles && (
        <Paper variant="outlined" sx={{ p: 1.5, mb: 2 }}>
          <Typography variant="subtitle2" sx={{ mb: 1 }}>
            {data.controles.reduce((n, c) => n + c.nombre, 0)} anomalies :{' '}
            {['Erreur', 'Alerte', 'Info'].map((g) => `${data.controles!.filter((c) => c.gravite === g)
              .reduce((n, c) => n + c.nombre, 0)} ${g.toLowerCase()}s`).join(', ')}
          </Typography>
          <Box sx={{ display: 'flex', gap: 1, flexWrap: 'wrap' }}>
            {data.controles.map((c) => (
              <Chip
                key={c.controle}
                size="small"
                color={GRAVITE_COULEUR[c.gravite]}
                variant={search === c.controle ? 'filled' : 'outlined'}
                label={`${c.categorie} · ${c.controle} : ${c.nombre}`}
                onClick={() => {
                  const choix = search === c.controle ? '' : c.controle;
                  setSearch(choix); setSearchInput(choix); setPage(0);
                }}
              />
            ))}
            {data.controles.length === 0 && <Chip color="success" label="Aucune incohérence" />}
          </Box>
        </Paper>
      )}

      <Box sx={{ display: 'flex', gap: 2, mb: 2, flexWrap: 'wrap', alignItems: 'center' }}>
        <TextField
          size="small"
          placeholder={ONGLETS.find((o) => o.value === vue)?.recherche}
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter') {
              setPage(0);
              setSearch(searchInput);
            }
          }}
          sx={{ minWidth: 380 }}
          InputProps={{ startAdornment: <InputAdornment position="start"><SearchIcon /></InputAdornment> }}
        />
        {vue === 'controles' && (
          <FormControl size="small" sx={{ minWidth: 150 }}>
            <InputLabel>Gravité</InputLabel>
            <Select label="Gravité" value={gravite} onChange={(e) => { setPage(0); setGravite(e.target.value); }}>
              <MenuItem value="">Toutes</MenuItem>
              {Object.keys(GRAVITE_COULEUR).map((g) => <MenuItem key={g} value={g}>{g}</MenuItem>)}
            </Select>
          </FormControl>
        )}
        {ongletClients && (
          <FormControl size="small" sx={{ minWidth: 170 }}>
            <InputLabel>Source</InputLabel>
            <Select label="Source" value={source} onChange={(e) => { setPage(0); setSource(e.target.value); }}>
              <MenuItem value="">Toutes</MenuItem>
              <MenuItem value="FICHIER">FICHIER</MenuItem>
              <MenuItem value="SAP_NOUVEAU">SAP_NOUVEAU</MenuItem>
            </Select>
          </FormControl>
        )}
        {vue === 'clients' && (
          <FormControl size="small" sx={{ minWidth: 150 }}>
            <InputLabel>Origine</InputLabel>
            <Select label="Origine" value={origine} onChange={(e) => { setPage(0); setOrigine(e.target.value); }}>
              <MenuItem value="">Toutes</MenuItem>
              <MenuItem value="SAP">SAP</MenuItem>
              <MenuItem value="AS400">AS400</MenuItem>
            </Select>
          </FormControl>
        )}
        {ongletClients && (
          <FormControl size="small" sx={{ minWidth: 190 }}>
            <InputLabel>Statut SAP</InputLabel>
            <Select label="Statut SAP" value={statut} onChange={(e) => { setPage(0); setStatut(e.target.value); }}>
              <MenuItem value="">Tous</MenuItem>
              {Object.keys(STATUT_COULEUR).map((s) => <MenuItem key={s} value={s}>{s}</MenuItem>)}
            </Select>
          </FormControl>
        )}
      </Box>

      <Paper>
        {loading && <LinearProgress />}
        <TableContainer sx={{ maxHeight: 'calc(100vh - 460px)', minHeight: 300 }}>
          <Table size="small" stickyHeader>
            <TableHead>
              <TableRow>
                {colonnes.map((c) => (
                  <TableCell key={c.key} sx={{ fontWeight: 600, whiteSpace: 'nowrap' }}>{c.label}</TableCell>
                ))}
              </TableRow>
            </TableHead>
            <TableBody>
              {data?.rows.map((r, i) => (
                <TableRow
                  key={i}
                  hover
                  onClick={() => {
                    const cle = ongletClients || vue === 'controles' ? r.cle : vue === 'tva' ? r.compte : null;
                    if (cle) setFiche(String(cle));
                    else if ((vue === 'adresses' || vue === 'mails' || vue === 'controles') && r.numero_ifs) setFiche(`ifs:${r.numero_ifs}`);
                  }}
                  sx={{ cursor: ['clients', 'clients_sap', 'adresses', 'mails', 'tva', 'controles'].includes(vue) ? 'pointer' : 'default' }}
                >
                  {colonnes.map((c) => (
                    <TableCell key={c.key} sx={{ whiteSpace: 'nowrap' }}>
                      {c.key === 'gravite' && r.gravite
                        ? <Chip size="small" label={String(r.gravite)} color={GRAVITE_COULEUR[String(r.gravite)]} />
                        : c.key === 'source' && r.source
                        ? <Chip size="small" label={String(r.source)} color={r.source === 'SAP_NOUVEAU' ? 'warning' : 'default'} />
                        : c.key === 'statut_sap' && r.statut_sap
                        ? <Chip size="small" label={String(r.statut_sap)} color={STATUT_COULEUR[String(r.statut_sap)]} />
                        : (c.key === 'ecart' || c.key === 'ecart_tva') && r[c.key]
                          ? <Chip size="small" label="Écart" color="warning" />
                          : c.key === 'corrigee' && r.corrigee
                          ? <Chip size="small" label="Corrigée" color="info" />
                          : formatCell(r[c.key], c.kind)}
                    </TableCell>
                  ))}
                </TableRow>
              ))}
              {data?.rows.length === 0 && (
                <TableRow>
                  <TableCell colSpan={colonnes.length || 1} align="center">
                    Aucune ligne : importer le fichier des contrôleurs de gestion
                  </TableCell>
                </TableRow>
              )}
            </TableBody>
          </Table>
        </TableContainer>
        <TablePagination
          component="div"
          count={data?.total ?? 0}
          page={page}
          rowsPerPage={pageSize}
          rowsPerPageOptions={[25, 50, 100, 250]}
          onPageChange={(_, p) => setPage(p)}
          onRowsPerPageChange={(e) => { setPageSize(parseInt(e.target.value, 10)); setPage(0); }}
          labelRowsPerPage="Lignes par page"
        />
      </Paper>
      <FicheClient cle={fiche} onClose={() => setFiche(null)} />
    </Box>
  );
};

export default FinanceClients;
