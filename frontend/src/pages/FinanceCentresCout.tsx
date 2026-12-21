import {
    Cached as RecalculIcon,
    FileDownload as ExcelIcon,
    Search as SearchIcon,
    Sync as SyncIcon,
    Hub as CentreCoutIcon,
    FilterAlt as FilterAltIcon,
} from '@mui/icons-material';
import {
    Alert,
    Box,
    Button,
    Chip,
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
import React, { useCallback, useEffect, useRef, useState } from 'react';
import api from '../services/api';

// Même logique que FinanceHistoriqueCouts : liste paginée, export Excel, Calculer / Synchroniser SAP.
// Source : clean_data.centre_cout (CSKS / CSKT + transco COST_CENTER), centre_cout_montant (COSP, migrations 154 et 156)
// et centre_cout_nature (détail comptable centre x compte x année, migration 157).

type Row = Record<string, string | number | boolean | null>;
type Vue = 'centres' | 'periodes' | 'natures';
interface Filtres { search: string; annee_debut: string; annee_fin: string; ifs: string; actif: string }
const FILTRES_VIDES: Filtres = { search: '', annee_debut: '', annee_fin: '', ifs: '', actif: '' };
const estVide = (f: Filtres) => JSON.stringify(f) === JSON.stringify(FILTRES_VIDES);

interface SyncStatus {
  status: 'never' | 'running' | 'completed' | 'failed';
  step?: string;
  progress?: number;
  error?: string | null;
  rows?: number | null;
  started_at?: string;
  finished_at?: string | null;
}

interface Colonne { key: string; label: string; kind: 'montant' | 'bool' | 'date' | 'text' }

interface Stats {
  lignes: number;
  centres: number;
  centres_avec_ifs: number;
  centres_ifs: number;
  depenses: number | null;
  revenus: number | null;
  autres: number | null;
  solde: number | null;
}

interface ListResponse {
  rows: Row[];
  total: number;
  stats: Stats;
  annees: number[];
  colonnes: Colonne[];
  sync: SyncStatus | null;
}

const ONGLETS: { value: Vue; label: string; description: string }[] = [
  { value: 'centres', label: 'Par centre de coût',
    description: 'Une ligne par centre de coût SAP : caractéristiques, centre IFS correspondant, dépenses et revenus cumulés sur les années filtrées.' },
  { value: 'periodes', label: 'Détail par période',
    description: 'Une ligne par centre de coût, année et période (13 à 16 = périodes spéciales de clôture).' },
  { value: 'natures', label: 'Détail comptable',
    description: "Extraction pour les comptables : une ligne par centre de coût, compte (nature CO), année, catégorie d'écriture (COIN = écriture de la comptabilité générale, RKU1 = report manuel CO) et sens débit / crédit, avec l'exercice (STJN : juillet → juin depuis 2015, d'où les colonnes Juillet (P01) à Juin (P12) ; APSJ et STJN avant 2015 : janvier → décembre), le libellé du compte, le type de nature, le compte PCG France, la rubrique de coûts IFS, les montants P01 à P12, les périodes spéciales et le total, au signe SAP (débit +, crédit −). La rubrique vient de Paramétrage > Transcodification (catégorie COST_BUCKET) : les propositions automatiques sont « à valider » tant qu'elles n'y ont pas été modifiées. L'export Excel de cet onglet contient ce détail et un onglet de correspondance des comptes ; filtrer par année l'accélère." },
];

const euros = (v: number | null | undefined) =>
  v == null ? '—' : v.toLocaleString('fr-FR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });

const formatCell = (v: Row[string], kind: Colonne['kind']) => {
  if (kind === 'bool') return v ? 'Oui' : 'Non';
  if (v == null || v === '') return '';
  if (kind === 'montant') return euros(Number(v));
  if (kind === 'date') return new Date(String(v)).toLocaleDateString('fr-FR');
  return String(v);
};

const formatDateTime = (iso?: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR') : '');

const FinanceCentresCout: React.FC = () => {
  const [vue, setVue] = useState<Vue>('centres');
  const [data, setData] = useState<ListResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);
  // Filtres saisis (brouillon) et filtres appliqués : la liste ne se recharge qu'au clic sur Filtrer
  // (ou Entrée), pour ne pas lancer une requête longue à chaque choix.
  const [saisie, setSaisie] = useState<Filtres>(FILTRES_VIDES);
  const [appliques, setAppliques] = useState<Filtres>(FILTRES_VIDES);
  const [sync, setSync] = useState<SyncStatus | null>(null);
  const [exporting, setExporting] = useState(false);
  // Export : secondes écoulées pendant la préparation (durée inconnue côté serveur), puis % téléchargé
  const [exportSecondes, setExportSecondes] = useState(0);
  const [exportPct, setExportPct] = useState<number | null>(null);

  const filtres = { vue, ...appliques };
  const modifie = JSON.stringify(saisie) !== JSON.stringify(appliques);
  const requete = useRef(0);   // seule la réponse de la dernière requête est affichée

  const appliquer = (f: Filtres = saisie) => {
    setPage(0);
    setSaisie(f);
    setAppliques(f);
  };
  const changer = (champ: keyof Filtres, valeur: string) => setSaisie((f) => ({ ...f, [champ]: valeur }));

  const load = useCallback(async () => {
    const n = ++requete.current;
    try {
      setLoading(true);
      setError(null);
      const res = await api.get<ListResponse>('/finance/centres-cout', {
        params: { vue, ...appliques, page: page + 1, page_size: pageSize },
      });
      if (n !== requete.current) return;
      setData(res.data);
      setSync(res.data.sync);
    } catch (err) {
      if (n !== requete.current) return;
      console.error('Erreur chargement centres de coût:', err);
      setError('Erreur lors du chargement des centres de coût');
    } finally {
      if (n === requete.current) setLoading(false);
    }
  }, [vue, page, pageSize, appliques]);

  useEffect(() => {
    load();
  }, [load]);

  // Suivi de la synchronisation en cours (rechargement de la liste à la fin)
  useEffect(() => {
    if (sync?.status !== 'running') return undefined;
    const timer = setInterval(async () => {
      try {
        const res = await api.get<SyncStatus>('/finance/centres-cout/sync');
        setSync(res.data);
        if (res.data.status !== 'running') load();
      } catch (err) {
        console.error('Erreur statut synchronisation:', err);
      }
    }, 5000);
    return () => clearInterval(timer);
  }, [sync?.status, load]);

  // 'sap' : extraction CSKS/CSKT/COSP puis calcul ; 'mf' : calcul seul depuis raw_data
  const handleSync = async (source: 'sap' | 'mf') => {
    try {
      setError(null);
      const res = await api.post<SyncStatus>('/finance/centres-cout/sync', { source });
      setSync(res.data);
    } catch (err: any) {
      if (err?.response?.status === 409) setSync(err.response.data);
      else setError('Impossible de lancer la synchronisation');
    }
  };

  const handleExport = async () => {
    try {
      setExporting(true);
      setExportSecondes(0);
      setExportPct(null);
      setError(null);
      const res = await api.get('/finance/centres-cout/export.xlsx', {
        params: filtres,
        responseType: 'blob',
        onDownloadProgress: (e) => setExportPct(e.total ? Math.round((e.loaded / e.total) * 100) : null),
      });
      const match = /filename="?([^";]+)"?/.exec(res.headers['content-disposition'] ?? '');
      const url = window.URL.createObjectURL(res.data);
      const link = document.createElement('a');
      link.href = url;
      link.download = match?.[1] ?? 'centres_cout.xlsx';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Erreur export Excel centres de coût:', err);
      setError("Erreur lors de l'export Excel");
    } finally {
      setExporting(false);
    }
  };

  useEffect(() => {
    if (!exporting) return undefined;
    const timer = setInterval(() => setExportSecondes((s) => s + 1), 1000);
    return () => clearInterval(timer);
  }, [exporting]);

  const running = sync?.status === 'running';
  const stats = data?.stats;
  const colonnes = data?.colonnes ?? [];
  const annees = data?.annees ?? [];

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2, flexWrap: 'wrap' }}>
        <CentreCoutIcon sx={{ fontSize: 32, color: '#7b1fa2' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Centres de coût
        </Typography>
        <Box sx={{ ml: 'auto', display: 'flex', gap: 1 }}>
          <Tooltip title={vue === 'natures'
            ? 'Extraction comptable Excel des lignes filtrées : centre × compte × année, montants par période, et un onglet de correspondance compte → rubrique IFS'
            : 'Classeur Excel des lignes filtrées : onglet par centre de coût et onglet détail par période'}>
            <span>
              <Button variant="outlined" color="success" startIcon={<ExcelIcon />} onClick={handleExport} disabled={exporting || !data?.total}>
                {exporting ? 'Export…' : 'Exporter Excel'}
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Recalcule les centres de coût, la correspondance IFS, les montants et le détail comptable depuis les tables déjà extraites (CSKS, CSKT, CSKB, CSKU, SKB1, SKAT, TKT05, TGSBT, T009, T009B, COSP, transcodification COST_CENTER), sans appeler SAP">
            <span>
              <Button variant="outlined" startIcon={<RecalculIcon />} onClick={() => handleSync('mf')} disabled={running}>
                Calculer
              </Button>
            </span>
          </Tooltip>
          <Tooltip title="Ré-extrait de SAP CSKS, CSKT, CSKB, CSKU, SKB1, SKAT, TKT05, TGSBT, T009, T009B et COSP puis recalcule. Pour COSP, Extraction > Grosses tables est bien plus rapide (tranches parallèles)">
            <span>
              <Button variant="contained" startIcon={<SyncIcon />} onClick={() => handleSync('sap')} disabled={running}>
                {running ? 'Synchronisation…' : 'Synchroniser SAP'}
              </Button>
            </span>
          </Tooltip>
        </Box>
      </Box>

      <Tabs value={vue} onChange={(_, v: Vue) => { setVue(v); setPage(0); }} sx={{ mb: 2 }}>
        {ONGLETS.map((o) => <Tab key={o.value} value={o.value} label={o.label} />)}
      </Tabs>
      <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>
        {ONGLETS.find((o) => o.value === vue)?.description}
      </Typography>

      <Alert severity="info" sx={{ mb: 2 }}>
        Centres de coût SAP = CSKS / CSKT (validité la plus récente). Centre IFS = transcodification COST_CENTER
        (Paramétrage &gt; Transcodification). Montants = cumuls CO réels COSP (valeur 04, version 000, ledger 00), en
        devise du périmètre analytique, classés par type de nature SAP (CSKB) : dépenses = natures primaires de coûts,
        revenus = natures de produits (en positif), autres = natures secondaires ou non typées. Les produits sont en
        général imputés sur les segments de rentabilité et non sur les centres de coût : revenus souvent nuls. Les
        imputations internes (COSS) ne sont pas incluses. Détail comptable : compte = nature CO (pour les natures
        primaires, c'est le compte général du plan PCOG), libellé CSKU, compte PCG France = compte alternatif SKB1.
      </Alert>

      {stats && (
        <Box sx={{ display: 'flex', gap: 1, mb: 2, flexWrap: 'wrap' }}>
          <Chip label={`${stats.centres.toLocaleString('fr-FR')} centres SAP`} color="primary" />
          <Chip label={`${stats.centres_avec_ifs.toLocaleString('fr-FR')} avec centre IFS`} color="success" />
          <Chip label={`${(stats.centres - stats.centres_avec_ifs).toLocaleString('fr-FR')} sans centre IFS`}
                color={stats.centres > stats.centres_avec_ifs ? 'warning' : 'default'} />
          <Chip label={`${stats.centres_ifs.toLocaleString('fr-FR')} centres IFS`} />
          <Chip label={`Dépenses : ${euros(stats.depenses)} €`} />
          <Chip label={`Revenus : ${euros(stats.revenus)} €`} />
          <Chip label={`Autres : ${euros(stats.autres)} €`} />
          <Chip label={`Solde : ${euros(stats.solde)} €`} color="secondary" />
        </Box>
      )}

      {exporting && (
        <Alert severity="info" sx={{ mb: 2 }}>
          {exportPct === null
            ? `Préparation du fichier Excel (${(data?.total ?? 0).toLocaleString('fr-FR')} lignes) : ${exportSecondes} s écoulées. Compter environ 2 min 30 pour l'export complet du détail comptable.`
            : `Téléchargement du fichier : ${exportPct} %`}
          <LinearProgress variant={exportPct === null ? 'indeterminate' : 'determinate'} value={exportPct ?? 0} sx={{ mt: 1 }} />
        </Alert>
      )}
      {running && (
        <Alert severity="info" sx={{ mb: 2 }}>
          {sync?.step} — démarrée le {formatDateTime(sync?.started_at)}
          <LinearProgress variant="determinate" value={sync?.progress ?? 0} sx={{ mt: 1 }} />
        </Alert>
      )}
      {sync?.status === 'completed' && (
        <Alert severity="success" sx={{ mb: 2 }}>
          Dernier calcul le {formatDateTime(sync.finished_at)} : {sync.rows?.toLocaleString('fr-FR')} centres de coût.
        </Alert>
      )}
      {sync?.status === 'failed' && (
        <Alert severity="error" sx={{ mb: 2 }}>
          Synchronisation en échec le {formatDateTime(sync.finished_at)} : {sync.error}
        </Alert>
      )}
      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}

      <Box sx={{ display: 'flex', gap: 2, mb: 2, flexWrap: 'wrap', alignItems: 'center' }}>
        <TextField
          size="small"
          placeholder={vue === 'natures' ? 'Centre, compte, libellé du compte, rubrique IFS, responsable…' : 'Centre SAP ou IFS, libellé, responsable…'}
          value={saisie.search}
          onChange={(e) => changer('search', e.target.value)}
          onKeyDown={(e) => {
            if (e.key === 'Enter') appliquer();
          }}
          sx={{ minWidth: 340 }}
          InputProps={{ startAdornment: <InputAdornment position="start"><SearchIcon /></InputAdornment> }}
        />
        <FormControl size="small" sx={{ minWidth: 130 }}>
          <InputLabel>Année de</InputLabel>
          <Select label="Année de" value={saisie.annee_debut} onChange={(e) => changer('annee_debut', e.target.value)}>
            <MenuItem value="">Toutes</MenuItem>
            {annees.map((a) => <MenuItem key={a} value={String(a)}>{a}</MenuItem>)}
          </Select>
        </FormControl>
        <FormControl size="small" sx={{ minWidth: 130 }}>
          <InputLabel>Année à</InputLabel>
          <Select label="Année à" value={saisie.annee_fin} onChange={(e) => changer('annee_fin', e.target.value)}>
            <MenuItem value="">Toutes</MenuItem>
            {annees.map((a) => <MenuItem key={a} value={String(a)}>{a}</MenuItem>)}
          </Select>
        </FormControl>
        <FormControl size="small" sx={{ minWidth: 160 }}>
          <InputLabel>Centre IFS</InputLabel>
          <Select label="Centre IFS" value={saisie.ifs} onChange={(e) => changer('ifs', e.target.value)}>
            <MenuItem value="">Tous</MenuItem>
            <MenuItem value="avec">Avec centre IFS</MenuItem>
            <MenuItem value="sans">Sans centre IFS</MenuItem>
          </Select>
        </FormControl>
        <FormControl size="small" sx={{ minWidth: 130 }}>
          <InputLabel>Validité</InputLabel>
          <Select label="Validité" value={saisie.actif} onChange={(e) => changer('actif', e.target.value)}>
            <MenuItem value="">Tous</MenuItem>
            <MenuItem value="oui">Actifs</MenuItem>
            <MenuItem value="non">Expirés</MenuItem>
          </Select>
        </FormControl>
        <Button variant={modifie ? 'contained' : 'outlined'} startIcon={<FilterAltIcon />} onClick={() => appliquer()}
          disabled={loading && !modifie}>
          Filtrer
        </Button>
        <Button color="inherit" onClick={() => appliquer(FILTRES_VIDES)}
          disabled={estVide(saisie) && estVide(appliques)}>
          Réinitialiser
        </Button>
        {modifie && <Typography variant="caption" color="warning.main">Filtres modifiés : cliquer sur Filtrer pour les appliquer</Typography>}
      </Box>

      <Paper>
        {loading && <LinearProgress />}
        <TableContainer sx={{ maxHeight: 'calc(100vh - 480px)', minHeight: 300 }}>
          <Table size="small" stickyHeader>
            <TableHead>
              <TableRow>
                {colonnes.map((c) => (
                  <TableCell key={c.key} align={c.kind === 'montant' ? 'right' : 'left'} sx={{ fontWeight: 600, whiteSpace: 'nowrap' }}>
                    {c.label}
                  </TableCell>
                ))}
              </TableRow>
            </TableHead>
            <TableBody>
              {data?.rows.map((r) => (
                <TableRow key={`${r.perimetre_analytique}-${r.centre_cout}-${r.compte ?? ''}-${r.categorie_ecriture ?? ''}-${r.sens ?? ''}-${r.annee ?? ''}-${r.periode ?? ''}`} hover>
                  {colonnes.map((c) => (
                    <TableCell key={c.key} align={c.kind === 'montant' ? 'right' : 'left'} sx={{ whiteSpace: 'nowrap' }}>
                      {formatCell(r[c.key], c.kind)}
                    </TableCell>
                  ))}
                </TableRow>
              ))}
              {data?.rows.length === 0 && (
                <TableRow>
                  <TableCell colSpan={colonnes.length || 1} align="center">
                    Aucune ligne : lancer « Calculer » (ou « Synchroniser SAP » si COSP n'a jamais été extraite)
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
    </Box>
  );
};

export default FinanceCentresCout;
