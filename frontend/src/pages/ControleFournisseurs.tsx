import {
    FileDownload as ExcelIcon,
    Refresh as RefreshIcon,
    Rule as ControleIcon,
    Search as SearchIcon,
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
    InputAdornment,
    LinearProgress,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableContainer,
    TableHead,
    TablePagination,
    TableRow,
    TextField,
    Typography,
} from '@mui/material';
import React, { useCallback, useEffect, useState } from 'react';
import api from '../services/api';

interface Controle {
  code: string;
  gravite: 'Bloquant' | 'À corriger' | 'À vérifier';
  groupe: string;
  controle: string;
  correction: string;
  nombre: number;
}

interface Synthese {
  controles: Controle[];
  total_fournisseurs: number;
  fournisseurs_en_anomalie: number;
  calcule_le: string;
}

interface Anomalie { n_sap: string | null; n_ifs: string | null; nom: string | null; pays: string | null; valeur: string | null }

const COULEUR: Record<Controle['gravite'], 'error' | 'warning' | 'info'> = {
  Bloquant: 'error',
  'À corriger': 'warning',
  'À vérifier': 'info',
};

const ControleFournisseurs: React.FC = () => {
  const [synthese, setSynthese] = useState<Synthese | null>(null);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [exporting, setExporting] = useState(false);
  // Détail d'un contrôle (fenêtre)
  const [ouvert, setOuvert] = useState<Controle | null>(null);
  const [lignes, setLignes] = useState<Anomalie[]>([]);
  const [total, setTotal] = useState(0);
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);
  const [search, setSearch] = useState('');
  const [searchInput, setSearchInput] = useState('');

  const charger = useCallback(async () => {
    try {
      setLoading(true);
      setError(null);
      const res = await api.get<Synthese>('/controles/fournisseurs');
      setSynthese(res.data);
    } catch (err) {
      console.error('Erreur contrôles fournisseurs:', err);
      setError('Erreur lors du calcul des contrôles');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    charger();
  }, [charger]);

  useEffect(() => {
    if (!ouvert) return;
    api.get<{ rows: Anomalie[]; total: number }>(`/controles/fournisseurs/${ouvert.code}`, {
      params: { search, page: page + 1, page_size: pageSize },
    }).then((res) => {
      setLignes(res.data.rows);
      setTotal(res.data.total);
    }).catch(() => setError('Erreur lors du chargement du détail'));
  }, [ouvert, search, page, pageSize]);

  const ouvrir = (c: Controle) => {
    setLignes([]);
    setTotal(0);
    setPage(0);
    setSearch('');
    setSearchInput('');
    setOuvert(c);
  };

  const handleExport = async () => {
    try {
      setExporting(true);
      setError(null);
      const res = await api.get('/controles/fournisseurs/export.xlsx', { responseType: 'blob' });
      const match = /filename="?([^";]+)"?/.exec(res.headers['content-disposition'] ?? '');
      const url = window.URL.createObjectURL(res.data);
      const link = document.createElement('a');
      link.href = url;
      link.download = match?.[1] ?? 'controle_fournisseurs.xlsx';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Erreur export contrôles:', err);
      setError("Erreur lors de l'export du rapport");
    } finally {
      setExporting(false);
    }
  };

  const controles = synthese?.controles ?? [];
  const parGravite = (g: Controle['gravite']) => controles.filter((c) => c.gravite === g && c.nombre > 0).length;

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2, flexWrap: 'wrap' }}>
        <ControleIcon sx={{ fontSize: 32, color: '#6d4c41' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Contrôle fournisseurs
        </Typography>
        <Box sx={{ ml: 'auto', display: 'flex', gap: 1 }}>
          <Button variant="outlined" startIcon={<RefreshIcon />} onClick={charger} disabled={loading}>
            Recalculer
          </Button>
          <Button variant="contained" color="success" startIcon={<ExcelIcon />} onClick={handleExport} disabled={exporting || !synthese}>
            {exporting ? 'Export…' : 'Rapport Excel'}
          </Button>
        </Box>
      </Box>

      <Alert severity="info" sx={{ mb: 2 }}>
        Contradictions à faire corriger en amont (SAP, fichier validé) avant le chargement dans IFS, calculées en direct
        sur le périmètre de l&apos;écran Finance &gt; Fournisseurs. Les contrôles « Tables IFS chargées » portent sur le
        dernier « Charger les tables IFS ». Le rapport Excel contient la synthèse et une ligne par fournisseur et contrôle,
        avec la correction attendue.
      </Alert>

      {loading && <LinearProgress sx={{ mb: 2 }} />}
      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}

      {synthese && (
        <Box sx={{ display: 'flex', gap: 1, mb: 2, flexWrap: 'wrap' }}>
          <Chip label={`${synthese.total_fournisseurs.toLocaleString('fr-FR')} fournisseurs dans le périmètre`} color="primary" />
          <Chip label={`${synthese.fournisseurs_en_anomalie.toLocaleString('fr-FR')} fournisseurs en anomalie`} />
          <Chip label={`${parGravite('Bloquant')} contrôles bloquants en échec`} color="error" />
          <Chip label={`${parGravite('À corriger')} à corriger`} color="warning" />
          <Chip label={`${parGravite('À vérifier')} à vérifier`} color="info" />
          <Chip label={`Calculé le ${new Date(synthese.calcule_le).toLocaleString('fr-FR')}`} variant="outlined" />
        </Box>
      )}

      <TableContainer component={Paper}>
        <Table size="small">
          <TableHead>
            <TableRow>
              <TableCell>Gravité</TableCell>
              <TableCell>Groupe</TableCell>
              <TableCell>Contrôle</TableCell>
              <TableCell align="right">Fournisseurs</TableCell>
              <TableCell>Correction attendue</TableCell>
            </TableRow>
          </TableHead>
          <TableBody>
            {controles.map((c) => (
              <TableRow
                key={c.code}
                hover={c.nombre > 0}
                onClick={() => c.nombre > 0 && ouvrir(c)}
                sx={{ cursor: c.nombre > 0 ? 'pointer' : 'default', opacity: c.nombre > 0 ? 1 : 0.55 }}
              >
                <TableCell><Chip size="small" label={c.gravite} color={c.nombre > 0 ? COULEUR[c.gravite] : 'default'} /></TableCell>
                <TableCell>{c.groupe}</TableCell>
                <TableCell>{c.controle}</TableCell>
                <TableCell align="right" sx={{ fontWeight: c.nombre > 0 ? 600 : 400 }}>{c.nombre.toLocaleString('fr-FR')}</TableCell>
                <TableCell sx={{ color: 'text.secondary' }}>{c.correction}</TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </TableContainer>

      <Dialog open={!!ouvert} onClose={() => setOuvert(null)} maxWidth="lg" fullWidth>
        <DialogTitle>{ouvert?.controle} — {total.toLocaleString('fr-FR')} fournisseurs</DialogTitle>
        <DialogContent>
          <Typography variant="body2" color="text.secondary" sx={{ mb: 2 }}>{ouvert?.correction}</Typography>
          <TextField
            size="small"
            placeholder="Rechercher (N° SAP, N° IFS, nom, valeur)"
            value={searchInput}
            onChange={(e) => setSearchInput(e.target.value)}
            onKeyDown={(e) => { if (e.key === 'Enter') { setSearch(searchInput); setPage(0); } }}
            InputProps={{ startAdornment: <InputAdornment position="start"><SearchIcon /></InputAdornment> }}
            sx={{ mb: 2, width: 420 }}
          />
          <TableContainer component={Paper} variant="outlined">
            <Table size="small">
              <TableHead>
                <TableRow>
                  <TableCell>N° fournisseur SAP</TableCell>
                  <TableCell>N° IFS</TableCell>
                  <TableCell>Nom</TableCell>
                  <TableCell>Pays</TableCell>
                  <TableCell>Valeur en cause</TableCell>
                </TableRow>
              </TableHead>
              <TableBody>
                {lignes.map((l, i) => (
                  <TableRow key={`${l.n_sap}-${i}`}>
                    <TableCell>{l.n_sap}</TableCell>
                    <TableCell>{l.n_ifs}</TableCell>
                    <TableCell>{l.nom}</TableCell>
                    <TableCell>{l.pays}</TableCell>
                    <TableCell>{l.valeur}</TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
          <TablePagination
            component="div"
            count={total}
            page={page}
            onPageChange={(_, p) => setPage(p)}
            rowsPerPage={pageSize}
            onRowsPerPageChange={(e) => { setPageSize(parseInt(e.target.value, 10)); setPage(0); }}
            rowsPerPageOptions={[25, 50, 100, 500]}
            labelRowsPerPage="Lignes par page"
          />
        </DialogContent>
        <DialogActions>
          <Button onClick={() => setOuvert(null)}>Fermer</Button>
        </DialogActions>
      </Dialog>
    </Box>
  );
};

export default ControleFournisseurs;
