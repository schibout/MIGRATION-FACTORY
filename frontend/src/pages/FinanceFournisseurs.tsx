import {
    Calculate as CalculIcon,
    CloudUpload as ChargerIcon,
    FileDownload as ExcelIcon,
    FileUpload as ImportIcon,
    Search as SearchIcon,
    Store as FournisseurIcon,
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
import api from '../services/api';

// Même logique que FinanceHistoriqueCouts : liste paginée, export Excel, Calculer / Synchroniser SAP.
// Sources : clean_data.ifs_fournisseurs_perimetre (sql/supplier/01b_*) ; onglets Adresses et Méthodes de
// communication : ifs_fournisseurs_perimetre_adresse / _communication (sql/supplier/01c_*).

type Row = Record<string, string | number | boolean | null>;
type Vue = 'fournisseurs' | 'adresses' | 'communications' | 'mode_emploi';

// Guide HTML autonome (frontend/public/guides/, copie dans docs/guides/), aussi listé dans Mode d'emploi.
const GUIDE = '/guides/finance-fournisseurs.html';

const ONGLETS: { value: Vue; label: string; recherche: string; description: string }[] = [
  { value: 'fournisseurs', label: 'Fournisseurs', recherche: 'N° SAP, N° IFS, nom, localité, SIRET, TVA…',
    description: 'Une ligne par fournisseur du périmètre.' },
  { value: 'adresses', label: 'Adresses', recherche: 'N° SAP, N° IFS, nom, rue, localité, code postal, partenaire…',
    description: "Une ligne par adresse SAP : celle du fournisseur (LFA1 -> ADRC) et celles de ses partenaires (WYT3 : auteur de la facture, adresse de commande, adresse contrat, transporteur)." },
  { value: 'communications', label: 'Méthodes de communication', recherche: 'N° SAP, N° IFS, valeur, N° adresse…',
    description: "Une ligne par moyen de communication des adresses de l'onglet Adresses : téléphone (ADR2), fax (ADR3), télétex (ADR4), télex (ADR5), e-mail (ADR6). Les numéros des personnes de contact ne sont pas repris." },
  { value: 'mode_emploi', label: "Mode d'emploi", recherche: '',
    description: "Calcul du périmètre, origine de chaque colonne, adresses et méthodes de communication, boutons et export Excel." },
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

interface Colonne { key: string; label: string; kind: 'date' | 'text' | 'bool' }

interface ListResponse {
  rows: Row[];
  total: number;
  stats: { total: number; fichier: number; sap_nouveau: number; date_arrete: string | null };
  methodes: string[];
  colonnes: Colonne[];
  sync: SyncStatus | null;
}

const formatCell = (v: string | number | boolean | null, kind: Colonne['kind']) => {
  if (kind === 'bool') return v ? 'Oui' : 'Non';
  if (v == null || v === '') return '';
  return kind === 'date' ? new Date(String(v)).toLocaleDateString('fr-FR') : String(v);
};

const formatDateTime = (iso?: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR') : '');

const FinanceFournisseurs: React.FC = () => {
  const [vue, setVue] = useState<Vue>('fournisseurs');
  const [methode, setMethode] = useState('');
  const [data, setData] = useState<ListResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);
  const [search, setSearch] = useState('');
  const [searchInput, setSearchInput] = useState('');
  const [source, setSource] = useState('');
  const [dateArrete, setDateArrete] = useState('');
  const [sync, setSync] = useState<SyncStatus | null>(null);
  // Chargement des tables IFS clean_data (module ETL fournisseurs, meme suivi que Donnees IFS > Fournisseurs)
  const [charge, setCharge] = useState<SyncStatus | null>(null);
  const [exporting, setExporting] = useState(false);
  // Import du fichier validé par le métier : date de validation obligatoire, saisie dans la fenêtre
  const [importOpen, setImportOpen] = useState(false);
  const [importDate, setImportDate] = useState('');
  const [importFile, setImportFile] = useState<File | null>(null);
  const [importing, setImporting] = useState(false);
  const [importResult, setImportResult] = useState<string | null>(null);

  const load = useCallback(async () => {
    if (vue === 'mode_emploi') return;
    try {
      setLoading(true);
      setError(null);
      const res = await api.get<ListResponse>('/finance/fournisseurs', {
        params: { vue, search, source, methode, page: page + 1, page_size: pageSize },
      });
      setData(res.data);
      setSync(res.data.sync);
      // Pré-remplit la date avec celle du dernier chargement, sans écraser une saisie
      setDateArrete((d) => d || res.data.stats.date_arrete || '');
    } catch (err) {
      console.error('Erreur chargement fournisseurs:', err);
      setError('Erreur lors du chargement des fournisseurs');
    } finally {
      setLoading(false);
    }
  }, [vue, page, pageSize, search, source, methode]);

  useEffect(() => {
    load();
  }, [load]);

  useEffect(() => {
    api.get<SyncStatus>('/ifs-data/fournisseurs/sync').then((r) => setCharge(r.data)).catch(() => undefined);
  }, []);

  useEffect(() => {
    if (charge?.status !== 'running') return undefined;
    const timer = setInterval(async () => {
      try {
        const res = await api.get<SyncStatus>('/ifs-data/fournisseurs/sync');
        setCharge(res.data);
      } catch (err) {
        console.error('Erreur statut chargement IFS:', err);
      }
    }, 5000);
    return () => clearInterval(timer);
  }, [charge?.status]);

  // Module ETL seul : le perimetre de l'ecran est repris tel quel dans les tables clean_data IFS
  const handleCharger = async () => {
    try {
      setError(null);
      const res = await api.post<SyncStatus>('/ifs-data/fournisseurs/sync', { source: 'mf' });
      setCharge(res.data);
    } catch (err: any) {
      if (err?.response?.status === 409) setCharge(err.response.data);
      else setError(err?.response?.data?.error ?? 'Impossible de lancer le chargement des tables IFS');
    }
  };

  // Suivi de la synchronisation en cours (rechargement de la liste à la fin)
  useEffect(() => {
    if (sync?.status !== 'running') return undefined;
    const timer = setInterval(async () => {
      try {
        const res = await api.get<SyncStatus>('/finance/fournisseurs/sync');
        setSync(res.data);
        if (res.data.status !== 'running') load();
      } catch (err) {
        console.error('Erreur statut synchronisation:', err);
      }
    }, 5000);
    return () => clearInterval(timer);
  }, [sync?.status, load]);

  // 'sap' : extraction LFA1, LFB1... puis rechargement ; 'mf' : rechargement seul depuis raw_data
  const handleSync = async (src: 'sap' | 'mf') => {
    try {
      setError(null);
      const res = await api.post<SyncStatus>('/finance/fournisseurs/sync', { source: src, date_arrete: dateArrete || null });
      setSync(res.data);
    } catch (err: any) {
      if (err?.response?.status === 409) setSync(err.response.data);
      else setError(err?.response?.data?.error ?? 'Impossible de lancer le calcul');
    }
  };

  const handleImport = async () => {
    if (!importFile || !importDate) return;
    const form = new FormData();
    form.append('file', importFile);
    form.append('date_arrete', importDate);
    try {
      setImporting(true);
      setError(null);
      const res = await api.post('/finance/fournisseurs/import', form, {
        headers: { 'Content-Type': 'multipart/form-data' },
      });
      const r = res.data.import;
      setImportResult(
        `${r.fournisseurs.toLocaleString('fr-FR')} fournisseurs importés : ${r.devenus_fichier} SAP_NOUVEAU passés en FICHIER, `
        + `${r.ifs_modifies} N° IFS et ${r.id_etranger_modifies} identifiants étrangers mis à jour. `
        + `Date d'arrêté fixée au ${formatCell(r.date_arrete, 'date')}, recalcul lancé.`,
      );
      setSync(res.data.sync);
      setDateArrete(importDate);
      setImportOpen(false);
      setImportFile(null);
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
      const res = await api.get('/finance/fournisseurs/export.xlsx', { params: { vue, search, source, methode }, responseType: 'blob' });
      const match = /filename="?([^";]+)"?/.exec(res.headers['content-disposition'] ?? '');
      const url = window.URL.createObjectURL(res.data);
      const link = document.createElement('a');
      link.href = url;
      link.download = match?.[1] ?? 'fournisseurs.xlsx';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Erreur export Excel fournisseurs:', err);
      setError("Erreur lors de l'export Excel");
    } finally {
      setExporting(false);
    }
  };

  const running = sync?.status === 'running';
  const chargeEnCours = charge?.status === 'running';
  const stats = data?.stats;
  const colonnes = data?.colonnes ?? [];

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2, flexWrap: 'wrap' }}>
        <FournisseurIcon sx={{ fontSize: 32, color: '#6d4c41' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Fournisseurs
        </Typography>
        <Box sx={{ ml: 'auto', display: 'flex', gap: 1, alignItems: 'center', flexWrap: 'wrap' }}>
          <Tooltip title="Les fournisseurs absents du fichier et créés dans SAP à partir de cette date sont repris (source SAP_NOUVEAU)">
            <TextField
              size="small"
              type="date"
              label="Date d'arrêté"
              value={dateArrete}
              onChange={(e) => setDateArrete(e.target.value)}
              InputLabelProps={{ shrink: true }}
            />
          </Tooltip>
          <Tooltip title="Recharge la table depuis le fichier de sélection et les tables SAP déjà extraites, avec la date d'arrêté saisie, sans appeler SAP">
            <span>
              <Button variant="outlined" startIcon={<CalculIcon />} onClick={() => handleSync('mf')} disabled={running || chargeEnCours}>
                Calculer
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Ré-extrait de SAP LFA1, LFB1, LFM1, WYT3, ADRC, ADR2 à ADR6, LFBK, TIBAN, BNKA puis recharge la table avec la date d'arrêté saisie">
            <span>
              <Button variant="contained" startIcon={<SyncIcon />} onClick={() => handleSync('sap')} disabled={running || chargeEnCours}>
                {running ? 'Synchronisation…' : 'Synchroniser SAP'}
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Charge les tables IFS (clean_data : supplier, adresses, communications, paiement, fiscalité...) à partir des fournisseurs de cet écran tels qu'ils sont, sans recalcul ni appel SAP. Les fournisseurs sans N° IFS ne sont pas chargés">
            <span>
              <Button variant="contained" color="secondary" startIcon={<ChargerIcon />} onClick={handleCharger}
                disabled={running || chargeEnCours || !data?.total}>
                {chargeEnCours ? 'Chargement IFS…' : 'Charger les tables IFS'}
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Importe le fichier exporté par l'écran, validé par le métier. Un nouveau fichier écrase tout : N° IFS, code TVA IFS et Identifiant dans Pays Etranger sont repris du fichier, ses fournisseurs passent en FICHIER, puis la table est recalculée avec la date de validation comme date d'arrêté">
            <span>
              <Button variant="outlined" startIcon={<ImportIcon />} onClick={() => { setImportDate(''); setImportOpen(true); }} disabled={running || chargeEnCours}>
                Importer le fichier validé
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Classeur Excel à 3 onglets (Fournisseurs, Adresses, Méthodes de communication) : les fournisseurs filtrés (recherche, source) et leurs adresses et moyens de communication (filtre méthode)">
            <span>
              <Button variant="outlined" color="success" startIcon={<ExcelIcon />} onClick={handleExport} disabled={exporting || !data?.total}>
                {exporting ? 'Export…' : 'Exporter Excel'}
              </Button>
            </span>
          </Tooltip>
        </Box>
      </Box>

      <Alert severity="info" sx={{ mb: 2 }}>
        FICHIER = fournisseur du fichier de sélection ; SAP_NOUVEAU = fournisseur absent du fichier, créé dans SAP à partir
        de la date d'arrêté, non marqué pour suppression et hors employés (groupes de comptes ZPER, ZPE1, P001), sans N° IFS.
        Du fichier, seuls le N° SAP, le N° IFS et les codes TVA sont repris : toutes les autres colonnes viennent de SAP (LFA1, LFB1, LFM1,
        ADRC, ADR6, coordonnées bancaires LFBK / TIBAN / BNKA), pays, conditions de paiement, langue et mode de paiement
        transcodés (COUNTRY, PAY_TERM, LANGUAGE, PAYMENT_MODE). Calculer et Synchroniser SAP ne modifient jamais le N° IFS
        ni le code TVA IFS déjà renseignés.
      </Alert>

      <Tabs value={vue} onChange={(_, v: Vue) => { setVue(v); setPage(0); }} sx={{ mb: 1 }}>
        {ONGLETS.map((o) => <Tab key={o.value} value={o.value} label={o.label} />)}
      </Tabs>
      <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>
        {ONGLETS.find((o) => o.value === vue)?.description}
      </Typography>

      {stats && vue !== 'mode_emploi' && (
        <Box sx={{ display: 'flex', gap: 1, mb: 2, flexWrap: 'wrap' }}>
          <Chip label={`${stats.total.toLocaleString('fr-FR')} fournisseurs`} color="primary" />
          <Chip label={`${stats.fichier.toLocaleString('fr-FR')} FICHIER`} />
          <Chip label={`${stats.sap_nouveau.toLocaleString('fr-FR')} SAP_NOUVEAU`} color="warning" />
          {vue !== 'fournisseurs' && (
            <Chip label={`${(data?.total ?? 0).toLocaleString('fr-FR')} ${vue === 'adresses' ? 'adresses' : 'moyens de communication'}`} color="secondary" />
          )}
          {stats.date_arrete && <Chip label={`Date d'arrêté du chargement : ${formatCell(stats.date_arrete, 'date')}`} variant="outlined" />}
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
          Dernier calcul le {formatDateTime(sync.finished_at)} : {sync.rows?.toLocaleString('fr-FR')} fournisseurs chargés.
        </Alert>
      )}
      {sync?.status === 'failed' && (
        <Alert severity="error" sx={{ mb: 2 }}>
          Échec le {formatDateTime(sync.finished_at)} : {sync.error}
        </Alert>
      )}
      {chargeEnCours && (
        <Alert severity="info" sx={{ mb: 2 }}>
          Chargement des tables IFS : {charge?.step} — démarré le {formatDateTime(charge?.started_at)}
          <LinearProgress variant="determinate" value={charge?.progress ?? 0} sx={{ mt: 1 }} />
        </Alert>
      )}
      {charge?.status === 'completed' && (
        <Alert severity="success" sx={{ mb: 2 }}>
          Tables IFS chargées le {formatDateTime(charge.finished_at)} : {charge.rows?.toLocaleString('fr-FR')} fournisseurs
          (détail et contrôles dans Données IFS &gt; Fournisseurs).
        </Alert>
      )}
      {charge?.status === 'failed' && (
        <Alert severity="error" sx={{ mb: 2 }}>
          Échec du chargement des tables IFS le {formatDateTime(charge.finished_at)} : {charge.error}
        </Alert>
      )}
      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}
      {importResult && <Alert severity="success" sx={{ mb: 2 }} onClose={() => setImportResult(null)}>{importResult}</Alert>}

      <Dialog open={importOpen} onClose={() => !importing && setImportOpen(false)} maxWidth="sm" fullWidth>
        <DialogTitle>Importer le fichier validé par le métier</DialogTitle>
        <DialogContent sx={{ display: 'flex', flexDirection: 'column', gap: 2, pt: '8px !important' }}>
          <Typography variant="body2" color="text.secondary">
            Fichier exporté par cet écran (onglet Fournisseurs). Un nouveau fichier écrase tout : les colonnes « N° IFS »,
            « Code TVA IFS » et « Identifiant dans Pays Etranger » sont reprises du fichier (case vide = valeur du fichier de
            sélection), les fournisseurs du fichier passent en FICHIER. Toutes les autres colonnes sont recalculées depuis SAP.
          </Typography>
          <TextField
            type="date"
            label="Date d'arrêté (date de validation du fichier)"
            value={importDate}
            onChange={(e) => setImportDate(e.target.value)}
            InputLabelProps={{ shrink: true }}
            required
          />
          <Button variant="outlined" component="label">
            {importFile ? importFile.name : 'Choisir le fichier Excel (.xlsx)'}
            <input hidden type="file" accept=".xlsx" onChange={(e) => setImportFile(e.target.files?.[0] ?? null)} />
          </Button>
        </DialogContent>
        <DialogActions>
          <Button onClick={() => setImportOpen(false)} disabled={importing}>Annuler</Button>
          <Button variant="contained" onClick={handleImport} disabled={!importFile || !importDate || importing}>
            {importing ? 'Import…' : 'Importer'}
          </Button>
        </DialogActions>
      </Dialog>

      {vue === 'mode_emploi' ? (
        <Box
          component="iframe"
          src={GUIDE}
          title="Mode d'emploi : fournisseurs"
          sx={{ width: '100%', height: 'calc(100vh - 300px)', minHeight: 500, border: 1, borderColor: 'divider', borderRadius: 1, bgcolor: 'background.paper' }}
        />
      ) : (<>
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
        <FormControl size="small" sx={{ minWidth: 170 }}>
          <InputLabel>Source</InputLabel>
          <Select label="Source" value={source} onChange={(e) => { setPage(0); setSource(e.target.value); }}>
            <MenuItem value="">Toutes</MenuItem>
            <MenuItem value="FICHIER">FICHIER</MenuItem>
            <MenuItem value="SAP_NOUVEAU">SAP_NOUVEAU</MenuItem>
          </Select>
        </FormControl>
        {vue === 'communications' && (
          <FormControl size="small" sx={{ minWidth: 170 }}>
            <InputLabel>Méthode</InputLabel>
            <Select label="Méthode" value={methode} onChange={(e) => { setPage(0); setMethode(e.target.value); }}>
              <MenuItem value="">Toutes</MenuItem>
              {(data?.methodes ?? []).map((m) => <MenuItem key={m} value={m}>{m}</MenuItem>)}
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
                <TableRow key={i} hover>
                  {colonnes.map((c) => (
                    <TableCell key={c.key} sx={{ whiteSpace: 'nowrap' }}>
                      {c.key === 'source' && r.source
                        ? <Chip size="small" label={String(r.source)} color={r.source === 'SAP_NOUVEAU' ? 'warning' : 'default'} />
                        : formatCell(r[c.key], c.kind)}
                    </TableCell>
                  ))}
                </TableRow>
              ))}
              {data?.rows.length === 0 && (
                <TableRow>
                  <TableCell colSpan={colonnes.length || 1} align="center">
                    Aucune ligne : lancer « Calculer » (ou « Synchroniser SAP » si LFA1 n'a jamais été extraite)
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
      </>)}
    </Box>
  );
};

export default FinanceFournisseurs;
