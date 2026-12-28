import {
    FileDownload as ExcelIcon,
    PersonSearch as ManquantIcon,
    PlayArrow as GenererIcon,
    Search as SearchIcon,
} from '@mui/icons-material';
import {
    Alert,
    Box,
    Button,
    Chip,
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
    Tooltip,
    Typography,
} from '@mui/material';
import React, { useMemo, useState } from 'react';
import api from '../services/api';

interface Ligne {
  numero_sap: string;
  nom: string | null;
  date_creation: string | null;
  pays: string | null;
  ville: string | null;
  siret: string | null;
  siren: string | null;
  tva: string | null;
  groupe_comptes: string | null;
  statut_sap: string | null;
  situation: string;
  meme_identifiant: string | null;
  nb_articles: number;
  articles: string | null;
  nb_commandes: number;
  nb_lignes_commande: number;
  derniere_commande: string | null;
  commandes: string | null;
  nb_commandes_facturation: number;
  cause: string;
  correction: string;
}

interface Reponse {
  rows: Ligne[];
  stats: { fournisseurs: number; articles: number; commandes: number; meme_identifiant: number };
  calcule_le: string;
}

const date = (v: string | null) => (v ? new Date(v).toLocaleDateString('fr-FR') : '');

// Finance > Contrôles > Fournisseurs manquants : fournisseurs non exportés dont IFS aura besoin
// (seuls fournisseurs d'articles exportés, commandes d'achat ouvertes exportées)
const FournisseursManquants: React.FC = () => {
  const [data, setData] = useState<Reponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);

  const generer = async () => {
    try {
      setLoading(true);
      setError(null);
      const res = await api.get<Reponse>('/controles/fournisseurs-manquants');
      setData(res.data);
      setPage(0);
    } catch (err) {
      console.error('Erreur fournisseurs manquants:', err);
      setError('Erreur lors de la génération');
    } finally {
      setLoading(false);
    }
  };

  const handleExport = async () => {
    try {
      setExporting(true);
      setError(null);
      const res = await api.get('/controles/fournisseurs-manquants/export.xlsx', { responseType: 'blob' });
      const match = /filename="?([^";]+)"?/.exec(res.headers['content-disposition'] ?? '');
      const url = window.URL.createObjectURL(res.data);
      const link = document.createElement('a');
      link.href = url;
      link.download = match?.[1] ?? 'fournisseurs_manquants.xlsx';
      document.body.appendChild(link);
      link.click();
      link.remove();
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error('Erreur export fournisseurs manquants:', err);
      setError("Erreur lors de l'export Excel");
    } finally {
      setExporting(false);
    }
  };

  const lignes = useMemo(() => {
    const s = search.trim().toLowerCase();
    const rows = data?.rows ?? [];
    return s ? rows.filter((r) => [r.numero_sap, r.nom, r.siret, r.siren, r.tva, r.meme_identifiant, r.cause, r.articles, r.commandes]
      .some((v) => (v ?? '').toLowerCase().includes(s))) : rows;
  }, [data, search]);

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2, flexWrap: 'wrap' }}>
        <ManquantIcon sx={{ fontSize: 32, color: '#6d4c41' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Fournisseurs manquants
        </Typography>
        <Box sx={{ ml: 'auto', display: 'flex', gap: 1 }}>
          <Button variant="contained" startIcon={<GenererIcon />} onClick={generer} disabled={loading}>
            {loading ? 'Génération…' : 'Générer'}
          </Button>
          <Button variant="outlined" color="success" startIcon={<ExcelIcon />} onClick={handleExport} disabled={exporting || !data}>
            {exporting ? 'Export…' : 'Exporter Excel'}
          </Button>
        </Box>
      </Box>

      <Alert severity="info" sx={{ mb: 2 }}>
        Fournisseurs non exportés vers IFS (absents du périmètre de Finance &gt; Fournisseurs ou sans N° IFS) dont IFS
        aura besoin : seuls fournisseurs (fiche info-achat EINA/EINE) d&apos;articles exportés qu&apos;aucun fournisseur
        exporté ne couvre, ou fournisseurs (y compris de facturation) de commandes d&apos;achat ouvertes exportées.
        L&apos;export Excel ajoute la ville, le groupe de comptes, la liste des articles et des N° de commande.
      </Alert>

      {loading && <LinearProgress sx={{ mb: 2 }} />}
      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}

      {data && (
        <>
          <Box sx={{ display: 'flex', gap: 1, mb: 2, flexWrap: 'wrap', alignItems: 'center' }}>
            <Chip label={`${data.stats.fournisseurs.toLocaleString('fr-FR')} fournisseurs manquants`} color="error" />
            <Chip label={`${data.stats.articles.toLocaleString('fr-FR')} absents du lien article fournisseur`} color="warning" />
            <Chip label={`${data.stats.commandes.toLocaleString('fr-FR')} avec des commandes d'achat`} color="warning" />
            <Chip label={`${data.stats.meme_identifiant.toLocaleString('fr-FR')} avec le même SIRET / SIREN / TVA qu'un fournisseur validé`} color="info" />
            <Chip label={`Généré le ${new Date(data.calcule_le).toLocaleString('fr-FR')}`} variant="outlined" />
            <TextField
              size="small"
              placeholder="Rechercher (N° SAP, nom, SIRET, TVA, article, commande, cause)"
              value={search}
              onChange={(e) => { setSearch(e.target.value); setPage(0); }}
              InputProps={{ startAdornment: <InputAdornment position="start"><SearchIcon /></InputAdornment> }}
              sx={{ ml: 'auto', width: 380 }}
            />
          </Box>

          <TableContainer component={Paper}>
            <Table size="small">
              <TableHead>
                <TableRow>
                  <TableCell>N° SAP</TableCell>
                  <TableCell>Nom</TableCell>
                  <TableCell>Création SAP</TableCell>
                  <TableCell>Pays</TableCell>
                  <TableCell>SIRET</TableCell>
                  <TableCell>SIREN</TableCell>
                  <TableCell>N° de TVA</TableCell>
                  <TableCell>Statut SAP</TableCell>
                  <TableCell>Situation</TableCell>
                  <TableCell>Même SIRET / SIREN / TVA dans le périmètre validé</TableCell>
                  <TableCell align="right">Articles sans autre fournisseur</TableCell>
                  <TableCell align="right">Commandes ouvertes</TableCell>
                  <TableCell>Dernière commande</TableCell>
                  <TableCell>Cause</TableCell>
                </TableRow>
              </TableHead>
              <TableBody>
                {lignes.slice(page * pageSize, (page + 1) * pageSize).map((r) => (
                  <TableRow key={r.numero_sap} hover>
                    <TableCell>{r.numero_sap}</TableCell>
                    <TableCell>{r.nom}</TableCell>
                    <TableCell>{date(r.date_creation)}</TableCell>
                    <TableCell>{r.pays}</TableCell>
                    <TableCell>{r.siret}</TableCell>
                    <TableCell>{r.siren}</TableCell>
                    <TableCell>{r.tva}</TableCell>
                    <TableCell sx={{ color: r.statut_sap ? 'error.main' : undefined }}>{r.statut_sap}</TableCell>
                    <TableCell>{r.situation}</TableCell>
                    <TableCell sx={{ color: 'info.main' }}>{r.meme_identifiant}</TableCell>
                    <TableCell align="right">
                      <Tooltip title={r.articles ?? ''}><span>{r.nb_articles || ''}</span></Tooltip>
                    </TableCell>
                    <TableCell align="right">
                      <Tooltip title={r.commandes ?? ''}>
                        <span>{r.nb_commandes || ''}{r.nb_commandes_facturation ? ` (+${r.nb_commandes_facturation} en facturation)` : ''}</span>
                      </Tooltip>
                    </TableCell>
                    <TableCell>{date(r.derniere_commande)}</TableCell>
                    <TableCell>
                      <Tooltip title={r.correction}><Typography variant="body2" color="error.main">{r.cause}</Typography></Tooltip>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </TableContainer>
          <TablePagination
            component="div"
            count={lignes.length}
            page={page}
            onPageChange={(_, p) => setPage(p)}
            rowsPerPage={pageSize}
            onRowsPerPageChange={(e) => { setPageSize(parseInt(e.target.value, 10)); setPage(0); }}
            rowsPerPageOptions={[25, 50, 100, 500]}
            labelRowsPerPage="Lignes par page"
          />
        </>
      )}
    </Box>
  );
};

export default FournisseursManquants;
