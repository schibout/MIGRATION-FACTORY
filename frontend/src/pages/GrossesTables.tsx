import {
    Add as AddIcon,
    AutoFixHigh as ProposerIcon,
    PlayArrow as LancerIcon,
    Refresh as RelancerIcon,
    Settings as ConfigIcon,
    Stop as StopIcon,
    Storage as GrosseTableIcon,
    ViewColumn as ChampsIcon,
} from '@mui/icons-material';
import {
    Alert,
    Box,
    Button,
    Checkbox,
    Chip,
    Dialog,
    DialogActions,
    DialogContent,
    DialogTitle,
    FormControl,
    FormControlLabel,
    IconButton,
    InputLabel,
    LinearProgress,
    MenuItem,
    Paper,
    Select,
    Slider,
    Table,
    TableBody,
    TableCell,
    TableContainer,
    TableHead,
    TableRow,
    TextField,
    Tooltip,
    Typography,
} from '@mui/material';
import React, { useCallback, useEffect, useMemo, useState } from 'react';
import api from '../services/api';

// Extraction > Grosses tables (migration 155, backend/api/grosses_tables.py) : tables SAP
// volumineuses extraites en tranches parallèles (une connexion SAP par tranche) par
// l'extracteur pyrfc_app, et sélection des champs extraits.

interface Tranche {
  table_name: string;
  tranche: number;
  condition: string;
  status: string;
  rows_extracted: number | null;
  start_time: string | null;
  end_time: string | null;
  error_message: string | null;
}

interface Job {
  job_id: string;
  status: string;
  started_at: string;
  completed_at: string | null;
  rows_extracted: number | null;
  duration_seconds: number | null;
  error_message: string | null;
  tranches: Tranche[];
}

interface GrosseTable {
  table_name: string;
  champ_decoupage: string;
  bornes: string[];
  workers: number;
  description: string | null;
  champs: string[] | null;
  champs_ddic: number;
  lignes_estimees: number;
  nb_tranches: number;
  dernier_job: Job | null;
}

interface Champ {
  champ: string;
  cle: boolean;
  libelle: string | null;
  abap_type: string;
  length: number;
  selectionne: boolean;
  remplissage: number | null;
}

interface ChampsResponse {
  table_name: string;
  selection_personnalisee: boolean;
  modifie_le: string | null;
  modifie_par: string | null;
  champs: Champ[];
}

const EN_COURS = ['pending', 'running'];
const COULEUR: Record<string, 'default' | 'info' | 'success' | 'warning' | 'error'> = {
  pending: 'default', running: 'info', completed: 'success', completed_with_errors: 'warning',
  failed: 'error', cancelled: 'warning',
};
const LIBELLE: Record<string, string> = {
  pending: 'En attente', running: 'En cours', completed: 'Terminé', completed_with_errors: 'Terminé avec erreurs',
  failed: 'Échec', cancelled: 'Annulé',
};

const nombre = (v: number | null | undefined) => (v == null ? '—' : v.toLocaleString('fr-FR'));
const dateHeure = (iso?: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR') : '');
const duree = (debut?: string | null, fin?: string | null) => {
  if (!debut) return '';
  const s = Math.round(((fin ? new Date(fin) : new Date()).getTime() - new Date(debut).getTime()) / 1000);
  return s < 60 ? `${s} s` : s < 3600 ? `${Math.floor(s / 60)} min ${s % 60} s` : `${Math.floor(s / 3600)} h ${Math.floor((s % 3600) / 60)} min`;
};
const erreurApi = (err: any, defaut: string) => err?.response?.data?.error ?? defaut;
const Statut: React.FC<{ s: string }> = ({ s }) => <Chip size="small" label={LIBELLE[s] ?? s} color={COULEUR[s] ?? 'default'} />;

// ---------------------------------------------------------------------------
// Configuration du découpage (création ou modification)
// ---------------------------------------------------------------------------
const DialogueConfig: React.FC<{ table: GrosseTable | null; ouvert: boolean; onClose: (recharger: boolean) => void }> = ({ table, ouvert, onClose }) => {
  const [nom, setNom] = useState('');
  const [description, setDescription] = useState('');
  const [champ, setChamp] = useState('');
  const [bornes, setBornes] = useState('');
  const [workers, setWorkers] = useState(8);
  const [ddic, setDdic] = useState<Champ[]>([]);
  const [info, setInfo] = useState<string | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    if (!ouvert) return;
    setNom(table?.table_name ?? '');
    setDescription(table?.description ?? '');
    setChamp(table?.champ_decoupage ?? '');
    setBornes((table?.bornes ?? []).join('\n'));
    setWorkers(table?.workers ?? 8);
    setInfo(null);
    setErreur(null);
    setDdic([]);
  }, [ouvert, table]);

  // Champs du dictionnaire SAP pour choisir le champ de découpage
  useEffect(() => {
    if (!ouvert || nom.length < 3) return undefined;
    const t = setTimeout(async () => {
      try {
        const res = await api.get<ChampsResponse>(`/extraction/grosses-tables/${encodeURIComponent(nom)}/champs`);
        setDdic(res.data.champs);
      } catch {
        setDdic([]);
      }
    }, 400);
    return () => clearTimeout(t);
  }, [ouvert, nom]);

  const listeBornes = bornes.split(/[\s,;]+/).map((b) => b.trim()).filter(Boolean);

  const proposer = async () => {
    try {
      setErreur(null);
      const res = await api.get<{ bornes: string[]; info: string | null }>(
        `/extraction/grosses-tables/${encodeURIComponent(nom)}/bornes`, { params: { champ, n: 16 } });
      if (res.data.bornes.length) setBornes(res.data.bornes.join('\n'));
      setInfo(res.data.info ?? `${res.data.bornes.length} bornes proposées : 16 tranches de volume voisin d'après les données déjà chargées.`);
    } catch (err) {
      setErreur(erreurApi(err, 'Impossible de proposer des bornes'));
    }
  };

  const enregistrer = async () => {
    try {
      setErreur(null);
      await api.put(`/extraction/grosses-tables/${encodeURIComponent(nom)}`, {
        champ_decoupage: champ, bornes: listeBornes, workers, description,
      });
      onClose(true);
    } catch (err) {
      setErreur(erreurApi(err, "Erreur lors de l'enregistrement"));
    }
  };

  const retirer = async () => {
    try {
      await api.delete(`/extraction/grosses-tables/${encodeURIComponent(nom)}`);
      onClose(true);
    } catch (err) {
      setErreur(erreurApi(err, 'Erreur lors de la suppression'));
    }
  };

  return (
    <Dialog open={ouvert} onClose={() => onClose(false)} maxWidth="sm" fullWidth>
      <DialogTitle>{table ? `Découpage de ${table.table_name}` : 'Ajouter une grosse table'}</DialogTitle>
      <DialogContent sx={{ display: 'flex', flexDirection: 'column', gap: 2, pt: '8px !important' }}>
        <TextField label="Table SAP" value={nom} disabled={!!table} size="small"
                   onChange={(e) => setNom(e.target.value.toUpperCase().trim())}
                   helperText={!table ? 'Ses métadonnées doivent être chargées (Extraction > Chargement des métadonnées)' : undefined} />
        <TextField label="Description" value={description} size="small" onChange={(e) => setDescription(e.target.value)} />
        <FormControl size="small">
          <InputLabel>Champ de découpage</InputLabel>
          <Select label="Champ de découpage" value={ddic.some((f) => f.champ === champ) ? champ : ''} onChange={(e) => setChamp(e.target.value)}>
            {ddic.map((f) => (
              <MenuItem key={f.champ} value={f.champ}>{f.champ} — {f.libelle}{f.cle ? ' (clé)' : ''}</MenuItem>
            ))}
          </Select>
        </FormControl>
        <Box>
          <Box sx={{ display: 'flex', alignItems: 'center', mb: 1 }}>
            <Typography variant="subtitle2" sx={{ flexGrow: 1 }}>
              Bornes ({listeBornes.length} bornes → {listeBornes.length + 1} tranches)
            </Typography>
            <Button size="small" startIcon={<ProposerIcon />} onClick={proposer} disabled={!champ}>Proposer</Button>
          </Box>
          <TextField multiline minRows={4} maxRows={10} fullWidth size="small" value={bornes}
                     onChange={(e) => setBornes(e.target.value)} placeholder="Une valeur par ligne (ex. 2015, 2016…)" />
          <Typography variant="caption" color="text.secondary">
            Tranches : {champ || 'champ'} &lt; 1re borne, puis entre deux bornes, puis ≥ dernière borne : toutes les valeurs sont couvertes.
            Comparaison de texte SAP : garder des valeurs de même longueur (ex. n° de commande sur 10 chiffres).
          </Typography>
        </Box>
        <Box>
          <Typography variant="subtitle2">Connexions SAP en parallèle par défaut : {workers}</Typography>
          <Slider value={workers} min={1} max={16} step={1} marks onChange={(_, v) => setWorkers(v as number)} valueLabelDisplay="auto" />
        </Box>
        {info && <Alert severity="info">{info}</Alert>}
        {erreur && <Alert severity="error">{erreur}</Alert>}
      </DialogContent>
      <DialogActions>
        {table && <Button color="error" onClick={retirer} sx={{ mr: 'auto' }}>Retirer de la liste</Button>}
        <Button onClick={() => onClose(false)}>Annuler</Button>
        <Button variant="contained" onClick={enregistrer} disabled={!nom || !champ || !listeBornes.length}>Enregistrer</Button>
      </DialogActions>
    </Dialog>
  );
};

// ---------------------------------------------------------------------------
// Sélection des champs extraits
// ---------------------------------------------------------------------------
const DialogueChamps: React.FC<{ table: string | null; onClose: (recharger: boolean) => void }> = ({ table, onClose }) => {
  const [data, setData] = useState<ChampsResponse | null>(null);
  const [choisis, setChoisis] = useState<Set<string>>(new Set());
  const [filtre, setFiltre] = useState('');
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);

  useEffect(() => {
    if (!table) return;
    setData(null);
    setFiltre('');
    setConfirmer(false);
    setErreur(null);
    api.get<ChampsResponse>(`/extraction/grosses-tables/${encodeURIComponent(table)}/champs`)
      .then((res) => {
        setData(res.data);
        setChoisis(new Set(res.data.champs.filter((c) => c.selectionne).map((c) => c.champ)));
      })
      .catch((err) => setErreur(erreurApi(err, 'Erreur lors du chargement des champs')));
  }, [table]);

  const champs = data?.champs ?? [];
  const visibles = champs.filter((c) => !filtre || `${c.champ} ${c.libelle ?? ''}`.toLowerCase().includes(filtre.toLowerCase()));
  // Champs aujourd'hui remplis dans raw_data qu'on cesserait d'extraire : colonnes vidées au prochain rechargement
  const remplisRetires = champs.filter((c) => !choisis.has(c.champ) && (c.remplissage ?? 0) > 0);

  const basculer = (c: Champ) => {
    if (c.cle) return;
    const s = new Set(choisis);
    if (s.has(c.champ)) s.delete(c.champ);
    else s.add(c.champ);
    setChoisis(s);
    setConfirmer(false);
  };

  const tout = (valeur: boolean) => {
    const s = new Set(choisis);
    visibles.forEach((c) => { if (!c.cle) { if (valeur) s.add(c.champ); else s.delete(c.champ); } });
    setChoisis(s);
    setConfirmer(false);
  };

  const enregistrer = async (champsEnvoyes: string[] | null) => {
    if (champsEnvoyes && remplisRetires.length && !confirmer) {
      setConfirmer(true);
      return;
    }
    try {
      await api.put(`/extraction/grosses-tables/${encodeURIComponent(table ?? '')}/champs`, { champs: champsEnvoyes });
      onClose(true);
    } catch (err) {
      setErreur(erreurApi(err, "Erreur lors de l'enregistrement"));
    }
  };

  return (
    <Dialog open={!!table} onClose={() => onClose(false)} maxWidth="md" fullWidth>
      <DialogTitle>Champs extraits de {table} — {choisis.size} / {champs.length}</DialogTitle>
      <DialogContent>
        <Alert severity="info" sx={{ mb: 2 }}>
          Cette sélection s'applique à toutes les extractions de la table (chargement des données, boutons
          « Synchroniser SAP » des écrans, grosses tables). Un champ non extrait reste une colonne vide dans raw_data.
          Les champs de la clé sont toujours extraits. Moins de champs = moins de passages sur la table dans SAP.
          {data && !data.selection_personnalisee && ' Aucune sélection enregistrée : la liste par défaut de l\'extracteur est utilisée.'}
          {data?.modifie_le && ` Dernière modification le ${dateHeure(data.modifie_le)}.`}
        </Alert>
        <Box sx={{ display: 'flex', gap: 1, mb: 1, alignItems: 'center' }}>
          <TextField size="small" placeholder="Filtrer (champ ou libellé)" value={filtre} onChange={(e) => setFiltre(e.target.value)} sx={{ flexGrow: 1 }} />
          <Button size="small" onClick={() => tout(true)}>Tout cocher</Button>
          <Button size="small" onClick={() => tout(false)}>Tout décocher</Button>
        </Box>
        {!data && !erreur && <LinearProgress />}
        <TableContainer sx={{ maxHeight: 420 }}>
          <Table size="small" stickyHeader>
            <TableHead>
              <TableRow>
                <TableCell padding="checkbox" />
                <TableCell>Champ</TableCell>
                <TableCell>Libellé</TableCell>
                <TableCell>Type</TableCell>
                <TableCell align="right">Rempli aujourd'hui</TableCell>
              </TableRow>
            </TableHead>
            <TableBody>
              {visibles.map((c) => (
                <TableRow key={c.champ} hover onClick={() => basculer(c)} sx={{ cursor: c.cle ? 'default' : 'pointer' }}>
                  <TableCell padding="checkbox"><Checkbox size="small" checked={choisis.has(c.champ)} disabled={c.cle} /></TableCell>
                  <TableCell sx={{ fontFamily: 'monospace' }}>{c.champ}{c.cle && <Chip size="small" label="clé" sx={{ ml: 1 }} />}</TableCell>
                  <TableCell>{c.libelle}</TableCell>
                  <TableCell>{c.abap_type} {c.length}</TableCell>
                  <TableCell align="right">{c.remplissage == null ? '—' : `${Math.round(c.remplissage * 100)} %`}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </TableContainer>
        {confirmer && (
          <Alert severity="warning" sx={{ mt: 2 }}>
            {remplisRetires.length} champ(s) aujourd'hui rempli(s) ne seront plus extraits et seront vides après le prochain
            rechargement complet : {remplisRetires.slice(0, 15).map((c) => c.champ).join(', ')}{remplisRetires.length > 15 ? '…' : ''}.
            Vérifier qu'aucun traitement ne les lit, puis cliquer à nouveau sur Enregistrer.
          </Alert>
        )}
        {erreur && <Alert severity="error" sx={{ mt: 2 }}>{erreur}</Alert>}
      </DialogContent>
      <DialogActions>
        {data?.selection_personnalisee && (
          <Button onClick={() => enregistrer(null)} sx={{ mr: 'auto' }}>Revenir à la liste par défaut</Button>
        )}
        <Button onClick={() => onClose(false)}>Annuler</Button>
        <Button variant="contained" color={confirmer ? 'warning' : 'primary'} disabled={!data}
                onClick={() => enregistrer(champs.filter((c) => choisis.has(c.champ)).map((c) => c.champ))}>
          {confirmer ? 'Enregistrer quand même' : 'Enregistrer'}
        </Button>
      </DialogActions>
    </Dialog>
  );
};

// ---------------------------------------------------------------------------
// Lancement
// ---------------------------------------------------------------------------
const DialogueLancer: React.FC<{ table: GrosseTable | null; tranches: number[] | null; onClose: (lance: boolean) => void }> = ({ table, tranches, onClose }) => {
  const [workers, setWorkers] = useState(8);
  const [complet, setComplet] = useState(true);
  const [erreur, setErreur] = useState<string | null>(null);
  const [envoi, setEnvoi] = useState(false);

  useEffect(() => {
    if (!table) return;
    setWorkers(table.workers);
    setComplet(true);
    setErreur(null);
  }, [table]);

  const lancer = async () => {
    try {
      setEnvoi(true);
      setErreur(null);
      await api.post(`/extraction/grosses-tables/${encodeURIComponent(table?.table_name ?? '')}/lancer`, {
        workers, rechargement_complet: complet, tranches,
      });
      onClose(true);
    } catch (err) {
      setErreur(erreurApi(err, 'Impossible de lancer l\'extraction'));
    } finally {
      setEnvoi(false);
    }
  };

  const champs = table?.champs ? `${table.champs.length} champs sélectionnés` : 'liste de champs par défaut';
  return (
    <Dialog open={!!table} onClose={() => onClose(false)} maxWidth="sm" fullWidth>
      <DialogTitle>
        {tranches ? `Relancer ${tranches.length} tranche(s) de ${table?.table_name}` : `Extraire ${table?.table_name}`}
      </DialogTitle>
      <DialogContent sx={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
        <Typography variant="body2">
          {tranches ? `Tranches ${tranches.join(', ')}` : `${table?.nb_tranches} tranches sur ${table?.champ_decoupage}`}, {champs}.
        </Typography>
        <Box>
          <Typography variant="subtitle2">Connexions SAP en parallèle : {workers}</Typography>
          <Slider value={workers} min={1} max={16} step={1} marks onChange={(_, v) => setWorkers(v as number)} valueLabelDisplay="auto" />
        </Box>
        {!tranches && (
          <FormControlLabel
            control={<Checkbox checked={complet} onChange={(e) => setComplet(e.target.checked)} />}
            label="Rechargement complet : vider la table avant (sinon ajout / mise à jour par clé, les lignes supprimées dans SAP restent)"
          />
        )}
        {tranches && (
          <Alert severity="info">Rejeu sans vidage : les lignes des tranches relancées sont ajoutées ou mises à jour par clé.</Alert>
        )}
        <Alert severity={workers > 8 ? 'warning' : 'info'}>
          Chaque connexion occupe une session de dialogue SAP pendant toute sa tranche. Au-delà de 8, vérifier avec la Basis
          les quotas RFC et préférer les heures creuses. La table reste lisible pendant l'extraction{complet && !tranches ? ', mais vide jusqu\'au chargement des tranches' : ''}.
        </Alert>
        {erreur && <Alert severity="error">{erreur}</Alert>}
      </DialogContent>
      <DialogActions>
        <Button onClick={() => onClose(false)}>Annuler</Button>
        <Button variant="contained" startIcon={<LancerIcon />} onClick={lancer} disabled={envoi}>Lancer</Button>
      </DialogActions>
    </Dialog>
  );
};

// ---------------------------------------------------------------------------
// Écran
// ---------------------------------------------------------------------------
const GrossesTables: React.FC = () => {
  const [tables, setTables] = useState<GrosseTable[]>([]);
  const [chargement, setChargement] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [selection, setSelection] = useState<string | null>(null);
  const [config, setConfig] = useState<{ ouvert: boolean; table: GrosseTable | null }>({ ouvert: false, table: null });
  const [champsDe, setChampsDe] = useState<string | null>(null);
  const [lancement, setLancement] = useState<{ table: GrosseTable | null; tranches: number[] | null }>({ table: null, tranches: null });

  const charger = useCallback(async () => {
    try {
      setChargement(true);
      const res = await api.get<GrosseTable[]>('/extraction/grosses-tables');
      setTables(res.data);
      setErreur(null);
    } catch (err) {
      setErreur(erreurApi(err, 'Erreur lors du chargement des grosses tables'));
    } finally {
      setChargement(false);
    }
  }, []);

  useEffect(() => { charger(); }, [charger]);

  const enCours = tables.some((t) => t.dernier_job && EN_COURS.includes(t.dernier_job.status));
  useEffect(() => {
    if (!enCours) return undefined;
    const timer = setInterval(charger, 5000);
    return () => clearInterval(timer);
  }, [enCours, charger]);

  const detail = useMemo(() => tables.find((t) => t.table_name === selection) ?? null, [tables, selection]);
  const job = detail?.dernier_job ?? null;
  const tranchesEnEchec = job?.tranches.filter((tr) => ['failed', 'cancelled'].includes(tr.status)).map((tr) => tr.tranche) ?? [];

  const arreter = async (jobId: string) => {
    try {
      await api.post(`/extraction/stop/${jobId}`, { reason: 'Arrêt depuis Grosses tables' });
      charger();
    } catch (err) {
      setErreur(erreurApi(err, "Impossible d'arrêter l'extraction"));
    }
  };

  return (
    <Box sx={{ p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 2, gap: 2 }}>
        <GrosseTableIcon sx={{ fontSize: 32, color: '#6a1b9a' }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>Grosses tables</Typography>
        <Button variant="outlined" startIcon={<AddIcon />} sx={{ ml: 'auto' }} onClick={() => setConfig({ ouvert: true, table: null })}>
          Ajouter une table
        </Button>
      </Box>

      <Alert severity="info" sx={{ mb: 2 }}>
        Chaque table est découpée en tranches sur un champ (exercice, n° de document) ; chaque tranche est extraite
        par sa propre connexion SAP, jusqu'à 16 en parallèle. Une tranche en échec est signalée et peut être relancée seule.
        Le bouton Champs réduit la liste des champs extraits : c'est souvent le gain le plus important (COSP : 145 → 32 champs).
        Une table dont la clé PostgreSQL diffère de la clé SAP est refusée (jamais de recréation par DROP CASCADE).
      </Alert>
      {erreur && <Alert severity="error" sx={{ mb: 2 }}>{erreur}</Alert>}

      <Paper sx={{ mb: 3 }}>
        {chargement && <LinearProgress />}
        <TableContainer>
          <Table size="small">
            <TableHead>
              <TableRow>
                <TableCell>Table</TableCell>
                <TableCell>Description</TableCell>
                <TableCell align="right">Lignes (raw_data)</TableCell>
                <TableCell>Découpage</TableCell>
                <TableCell>Champs</TableCell>
                <TableCell>Dernière extraction</TableCell>
                <TableCell align="right">Actions</TableCell>
              </TableRow>
            </TableHead>
            <TableBody>
              {tables.map((t) => {
                const j = t.dernier_job;
                const fini = j?.tranches.filter((tr) => !EN_COURS.includes(tr.status)).length ?? 0;
                return (
                  <TableRow key={t.table_name} hover selected={t.table_name === selection}
                            onClick={() => setSelection(t.table_name)} sx={{ cursor: 'pointer' }}>
                    <TableCell sx={{ fontFamily: 'monospace', fontWeight: 600 }}>{t.table_name}</TableCell>
                    <TableCell>{t.description}</TableCell>
                    <TableCell align="right">{nombre(t.lignes_estimees)}</TableCell>
                    <TableCell>{t.champ_decoupage} · {t.nb_tranches} tranches · {t.workers} connexions</TableCell>
                    <TableCell>{t.champs ? `${t.champs.length} / ${t.champs_ddic}` : `par défaut (${t.champs_ddic} au DDIC)`}</TableCell>
                    <TableCell>
                      {j ? (
                        <Box sx={{ display: 'flex', alignItems: 'center', gap: 1 }}>
                          <Statut s={j.status} />
                          <Typography variant="caption">
                            {EN_COURS.includes(j.status)
                              ? `${fini}/${j.tranches.length} tranches · ${nombre(j.tranches.reduce((s, tr) => s + (tr.rows_extracted ?? 0), 0))} lignes`
                              : `${dateHeure(j.started_at)} · ${nombre(j.rows_extracted)} lignes · ${duree(j.started_at, j.completed_at)}`}
                          </Typography>
                        </Box>
                      ) : 'Jamais'}
                    </TableCell>
                    <TableCell align="right" sx={{ whiteSpace: 'nowrap' }} onClick={(e) => e.stopPropagation()}>
                      <Tooltip title="Champs extraits"><IconButton size="small" onClick={() => setChampsDe(t.table_name)}><ChampsIcon /></IconButton></Tooltip>
                      <Tooltip title="Découpage"><IconButton size="small" onClick={() => setConfig({ ouvert: true, table: t })}><ConfigIcon /></IconButton></Tooltip>
                      {j && EN_COURS.includes(j.status) ? (
                        <Tooltip title="Arrêter"><IconButton size="small" color="error" onClick={() => arreter(j.job_id)}><StopIcon /></IconButton></Tooltip>
                      ) : (
                        <Tooltip title="Lancer l'extraction"><IconButton size="small" color="primary" onClick={() => setLancement({ table: t, tranches: null })}><LancerIcon /></IconButton></Tooltip>
                      )}
                    </TableCell>
                  </TableRow>
                );
              })}
              {!tables.length && !chargement && (
                <TableRow><TableCell colSpan={7} align="center">Aucune grosse table : « Ajouter une table »</TableCell></TableRow>
              )}
            </TableBody>
          </Table>
        </TableContainer>
      </Paper>

      {detail && (
        <Paper sx={{ p: 2 }}>
          <Box sx={{ display: 'flex', alignItems: 'center', gap: 2, mb: 1 }}>
            <Typography variant="h6">Tranches de {detail.table_name}</Typography>
            {job && <Statut s={job.status} />}
            {job && <Typography variant="body2" color="text.secondary">démarrée le {dateHeure(job.started_at)} · {duree(job.started_at, job.completed_at)}</Typography>}
            {job && !EN_COURS.includes(job.status) && tranchesEnEchec.length > 0 && (
              <Button size="small" variant="outlined" color="warning" startIcon={<RelancerIcon />} sx={{ ml: 'auto' }}
                      onClick={() => setLancement({ table: detail, tranches: tranchesEnEchec })}>
                Relancer les {tranchesEnEchec.length} tranche(s) en échec
              </Button>
            )}
          </Box>
          {job?.error_message && <Alert severity="error" sx={{ mb: 1 }}>{job.error_message}</Alert>}
          {!job ? (
            <Typography variant="body2" color="text.secondary">Aucune extraction parallèle pour cette table.</Typography>
          ) : (
            <TableContainer sx={{ maxHeight: 420 }}>
              <Table size="small" stickyHeader>
                <TableHead>
                  <TableRow>
                    <TableCell>N°</TableCell>
                    <TableCell>Condition SAP</TableCell>
                    <TableCell>Statut</TableCell>
                    <TableCell align="right">Lignes</TableCell>
                    <TableCell>Durée</TableCell>
                    <TableCell>Erreur</TableCell>
                  </TableRow>
                </TableHead>
                <TableBody>
                  {job.tranches.map((tr) => (
                    <TableRow key={tr.tranche}>
                      <TableCell>{tr.tranche}</TableCell>
                      <TableCell sx={{ fontFamily: 'monospace' }}>{tr.condition}</TableCell>
                      <TableCell><Statut s={tr.status} /></TableCell>
                      <TableCell align="right">{nombre(tr.rows_extracted)}</TableCell>
                      <TableCell>{tr.status === 'pending' ? '' : duree(tr.start_time, tr.end_time)}</TableCell>
                      <TableCell sx={{ color: 'error.main', maxWidth: 420 }}>{tr.error_message}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </TableContainer>
          )}
        </Paper>
      )}

      <DialogueConfig ouvert={config.ouvert} table={config.table} onClose={(r) => { setConfig({ ouvert: false, table: null }); if (r) charger(); }} />
      <DialogueChamps table={champsDe} onClose={(r) => { setChampsDe(null); if (r) charger(); }} />
      <DialogueLancer table={lancement.table} tranches={lancement.tranches}
                      onClose={(l) => { const t = lancement.table; setLancement({ table: null, tranches: null }); if (l) { if (t) setSelection(t.table_name); charger(); } }} />
    </Box>
  );
};

export default GrossesTables;
