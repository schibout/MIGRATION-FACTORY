import React, { useEffect, useState } from 'react';
import {
  Box, Typography, Button, Chip, Paper, Table, TableBody, TableCell, TableContainer, TableHead,
  TableRow, TablePagination, TextField, Stack, LinearProgress, Alert,
} from '@mui/material';
import { ArrowBack, FileDownload } from '@mui/icons-material';
import { useNavigate, useSearchParams } from 'react-router-dom';
import api from '../services/api';
import { nb, telecharger } from '../components/data/facettes';

// Controle Maintenance > Centres de couts : postes techniques et equipements actifs
// de la structure IH02 avec leur centre de couts, export pour le controle de gestion.
interface Ligne {
  object_type: 'FUNC_LOC' | 'EQUIPMENT';
  code: string;
  designation: string | null;
  parent_code: string | null;
  parent_designation: string | null;
  plant: string | null;
  centre_couts: string | null;
  centre_couts_libelle: string | null;
  centre_couts_ifs: string | null;
  parent_centre_couts: string | null;
  parent_centre_couts_libelle: string | null;
}
interface Compteurs { postes: number; equipements: number; postes_sans_cc: number; equipements_sans_cc: number }

const TYPES: Record<string, string> = { FUNC_LOC: 'Poste technique', EQUIPMENT: 'Équipement' };
const TYPES_SANS_CC: Record<string, string> = {
  FUNC_LOC: 'Postes techniques sans centre de coûts', EQUIPMENT: 'Équipements sans centre de coûts',
};

const MaintenanceCentresCoutsPage: React.FC = () => {
  const navigate = useNavigate();
  const [urlParams] = useSearchParams();  // cartes Controles : ?type=FUNC_LOC|EQUIPMENT&sans_cc=1
  // Ouverte depuis une carte : liste dediee a un seul type d'objet.
  const typeFixe = TYPES_SANS_CC[urlParams.get('type') ?? ''] ? urlParams.get('type')! : '';
  const [type, setType] = useState(typeFixe);
  const [sansCc, setSansCc] = useState(urlParams.get('sans_cc') === '1');
  const [search, setSearch] = useState('');
  const [searchDebounced, setSearchDebounced] = useState('');
  const [page, setPage] = useState(0);
  const [pageSize, setPageSize] = useState(50);
  const [rows, setRows] = useState<Ligne[]>([]);
  const [total, setTotal] = useState(0);
  const [compteurs, setCompteurs] = useState<Compteurs | null>(null);
  const [loading, setLoading] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    const t = setTimeout(() => setSearchDebounced(search), 300);
    return () => clearTimeout(t);
  }, [search]);
  useEffect(() => setPage(0), [type, sansCc, searchDebounced]);

  const filtres = (): Record<string, string> => {
    const p: Record<string, string> = {};
    if (type) p.type = type;
    if (sansCc) p.sans_cc = '1';
    if (searchDebounced) p.search = searchDebounced;
    return p;
  };

  useEffect(() => {
    setLoading(true);
    api.get('/maintenance/equipment-browser/centres-couts', { params: { ...filtres(), page: page + 1, page_size: pageSize } })
      .then((res) => { setRows(res.data.rows); setTotal(res.data.total); setCompteurs(res.data.compteurs); setError(''); })
      .catch(() => setError('Chargement impossible.'))
      .finally(() => setLoading(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [type, sansCc, searchDebounced, page, pageSize]);

  const exporter = async (params: Record<string, string>) => {
    setExporting(true);
    try {
      await telecharger('/maintenance/equipment-browser/centres-couts.xlsx', params, 'centres_couts.xlsx');
    } catch {
      setError('Export impossible.');
    } finally {
      setExporting(false);
    }
  };

  const chip = (label: string, actif: boolean, onClick: () => void, color: 'primary' | 'warning' = 'primary') => (
    <Chip label={label} onClick={onClick} color={actif ? color : 'default'} variant={actif ? 'filled' : 'outlined'} />
  );

  return (
    <Box sx={{ p: 3 }}>
      <Button startIcon={<ArrowBack />} onClick={() => navigate('/maintenance/controles')} sx={{ mb: 1 }}>Contrôles maintenance</Button>
      <Typography variant="h4" sx={{ fontWeight: 600, mb: 1 }}>{TYPES_SANS_CC[typeFixe] ?? 'Centres de coûts'}</Typography>
      <Typography variant="body1" color="text.secondary" sx={{ mb: 3 }}>
        {typeFixe === 'FUNC_LOC' ? 'Postes techniques' : typeFixe === 'EQUIPMENT' ? 'Équipements' : 'Postes techniques et équipements'}
        {' '}de la structure de maintenance envoyée à IFS, avec leur centre de coûts.
      </Typography>

      <Stack direction="row" spacing={1} sx={{ mb: 2, flexWrap: 'wrap', gap: 1 }} alignItems="center">
        {!typeFixe && <>
          {chip(`Tous · ${nb(compteurs ? compteurs.postes + compteurs.equipements : 0)}`, !type, () => setType(''))}
          {chip(`Postes techniques · ${nb(compteurs?.postes)}`, type === 'FUNC_LOC', () => setType('FUNC_LOC'))}
          {chip(`Équipements · ${nb(compteurs?.equipements)}`, type === 'EQUIPMENT', () => setType('EQUIPMENT'))}
        </>}
        {chip(`Sans centre de coûts · ${nb(!compteurs ? 0 : typeFixe === 'FUNC_LOC' ? compteurs.postes_sans_cc
          : typeFixe === 'EQUIPMENT' ? compteurs.equipements_sans_cc : compteurs.postes_sans_cc + compteurs.equipements_sans_cc)}`,
          sansCc, () => setSansCc(!sansCc), 'warning')}
        <TextField size="small" placeholder="Rechercher (code, désignation, centre de coûts…)" value={search}
          onChange={(e) => setSearch(e.target.value)} sx={{ minWidth: 320 }} />
        <Box sx={{ flexGrow: 1 }} />
        <Button variant="outlined" startIcon={<FileDownload />} disabled={exporting} onClick={() => exporter(filtres())}>
          Exporter la liste
        </Button>
        <Button variant="contained" color="warning" startIcon={<FileDownload />} disabled={exporting}
          onClick={() => exporter(type ? { type } : {})}>
          Exporter toutes les lignes
        </Button>
        <Button variant="contained" startIcon={<FileDownload />} disabled={exporting} onClick={() => exporter({})}>
          Export complet (postes et équipements)
        </Button>
      </Stack>

      {error && <Alert severity="error" sx={{ mb: 2 }}>{error}</Alert>}
      <Paper variant="outlined">
        {loading && <LinearProgress />}
        <TableContainer sx={{ maxHeight: 'calc(100vh - 330px)' }}>
          <Table size="small" stickyHeader>
            <TableHead>
              <TableRow>
                {[...(typeFixe ? [] : ['Type']), 'Code', 'Désignation', 'Parent dans la structure', 'Désignation du parent', 'Division', 'Centre de coûts', 'Libellé centre de coûts', 'Centre de coûts IFS (Transco)',
                  'Centre de coûts du parent', 'Libellé centre de coûts du parent']
                  .map((h) => <TableCell key={h} sx={{ fontWeight: 600 }}>{h}</TableCell>)}
              </TableRow>
            </TableHead>
            <TableBody>
              {rows.map((r) => (
                <TableRow key={`${r.object_type}-${r.code}`} hover>
                  {!typeFixe && <TableCell>{TYPES[r.object_type]}</TableCell>}
                  <TableCell sx={{ fontFamily: 'monospace' }}>{r.code}</TableCell>
                  <TableCell>{r.designation}</TableCell>
                  <TableCell sx={{ fontFamily: 'monospace' }}>{r.parent_code}</TableCell>
                  <TableCell>{r.parent_designation}</TableCell>
                  <TableCell>{r.plant}</TableCell>
                  <TableCell sx={{ fontFamily: 'monospace' }}>
                    {r.centre_couts ?? <Chip size="small" color="warning" label="Aucun" />}
                  </TableCell>
                  <TableCell>{r.centre_couts_libelle}</TableCell>
                  <TableCell sx={{ fontFamily: 'monospace' }}>{r.centre_couts_ifs}</TableCell>
                  <TableCell sx={{ fontFamily: 'monospace' }}>{r.parent_centre_couts}</TableCell>
                  <TableCell>{r.parent_centre_couts_libelle}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </TableContainer>
        <TablePagination component="div" count={total} page={page} rowsPerPage={pageSize}
          onPageChange={(_, p) => setPage(p)} rowsPerPageOptions={[50, 100, 200, 500]}
          onRowsPerPageChange={(e) => { setPageSize(Number(e.target.value)); setPage(0); }}
          labelRowsPerPage="Lignes par page" labelDisplayedRows={({ from, to, count }) => `${from}–${to} sur ${nb(count)}`} />
      </Paper>
    </Box>
  );
};

export default MaintenanceCentresCoutsPage;
