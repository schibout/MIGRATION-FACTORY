import { Close as CloseIcon, Email as MailIcon, LocalShipping as LivraisonIcon, Receipt as FacturationIcon } from '@mui/icons-material';
import {
    Alert,
    Box,
    Chip,
    Divider,
    Drawer,
    IconButton,
    LinearProgress,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableRow,
    Typography,
} from '@mui/material';
import React, { useEffect, useState } from 'react';
import api from '../../services/api';

// Fiche d'un client de l'écran Finance > Clients (GET /finance/clients/fiche?cle=).

type Valeur = string | number | null;
type Ligne = Record<string, Valeur>;

interface Fiche {
  client: Ligne;
  libelles: Record<string, string>;
  tva_libelle: string | null;
  tva_sap: string | null;
  terme_libelle: string | null;
  adresses: Ligne[];
  mails: Ligne[];
  correction: Ligne | null;
}

const SAP_CHAMPS = ['kunnr', 'account_group', 'company_code', 'reconciliation_account', 'payment_methods',
  'sales_organization', 'distribution_channel', 'division', 'pricing_procedure', 'incoterms_1', 'incoterms_2',
  'created_on', 'created_by', 'order_block', 'delivery_block', 'billing_block', 'central_block', 'deletion_flag'];
const COORDONNEES = ['street', 'postal_code', 'city', 'region', 'country', 'telephone', 'telephone_2', 'fax',
  'language', 'search_term', 'tax_number_1', 'tax_number_2', 'vat_number', 'siren'];

// Libellés de la fiche (les en-têtes de la liste reprennent ceux du fichier, souvent techniques)
const LIBELLES_FICHE: Record<string, string> = {
  name_1: 'Raison sociale', street: 'Rue', postal_code: 'Code postal', city: 'Ville', region: 'Région',
  country: 'Pays', telephone: 'Téléphone', telephone_2: 'Téléphone 2', fax: 'Fax', language: 'Langue',
  search_term: 'Critère de recherche', tax_number_1: 'N° fiscal 1 (SIRET)', tax_number_2: 'N° fiscal 2',
  vat_number: 'N° TVA intracommunautaire', siren: 'SIREN', kunnr: 'N° client SAP (KUNNR)',
  account_group: 'Groupe de comptes', company_code: 'Société (BUKRS)', reconciliation_account: 'Compte collectif',
  payment_methods: 'Modes de paiement', sales_organization: 'Organisation commerciale (VKORG)',
  distribution_channel: 'Canal de distribution', division: 'Secteur d\'activité', pricing_procedure: 'Schéma de calcul',
  incoterms_1: 'Incoterm', incoterms_2: 'Lieu incoterm', created_on: 'Créé le', created_by: 'Créé par',
  order_block: 'Blocage commande', delivery_block: 'Blocage livraison', billing_block: 'Blocage facturation',
  central_block: 'Blocage central', deletion_flag: 'Marqué pour suppression',
};

const vide = (v: Valeur | undefined) => v == null || v === '';

const Section: React.FC<{ titre: string; children: React.ReactNode }> = ({ titre, children }) => (
  <Box sx={{ mb: 3 }}>
    <Typography variant="subtitle1" sx={{ fontWeight: 600, mb: 1, color: 'primary.main' }}>{titre}</Typography>
    {children}
  </Box>
);

const Champs: React.FC<{ paires: [string, Valeur | undefined][] }> = ({ paires }) => {
  const remplies = paires.filter(([, v]) => !vide(v));
  if (!remplies.length) return <Typography variant="body2" color="text.secondary">Aucune donnée</Typography>;
  return (
    <Table size="small">
      <TableBody>
        {remplies.map(([l, v]) => (
          <TableRow key={l}>
            <TableCell sx={{ color: 'text.secondary', width: '45%', border: 0, py: 0.5 }}>{l}</TableCell>
            <TableCell sx={{ border: 0, py: 0.5 }}>{String(v)}</TableCell>
          </TableRow>
        ))}
      </TableBody>
    </Table>
  );
};

const CarteAdresse: React.FC<{ a: Ligne; mails: Ligne[] }> = ({ a, mails }) => {
  const facturation = String(a.type_adresse ?? '').toLowerCase().includes('factur');
  return (
    <Paper variant="outlined" sx={{ p: 1.5, mb: 1.5, borderColor: facturation ? 'primary.light' : 'divider' }}>
      <Box sx={{ display: 'flex', alignItems: 'center', gap: 1, mb: 1, flexWrap: 'wrap' }}>
        {facturation ? <FacturationIcon color="primary" fontSize="small" /> : <LivraisonIcon color="action" fontSize="small" />}
        <Typography variant="body2" sx={{ fontWeight: 600 }}>{a.type_adresse} — ID {a.id_client}</Typography>
        {a.incoterm && <Chip size="small" label={`Incoterm ${a.incoterm}`} />}
        {a.code_transport && <Chip size="small" variant="outlined" label={`Transport ${a.code_transport}`} />}
        {a.code_tva_ifs && <Chip size="small" variant="outlined" label={`TVA ${a.code_tva_ifs}`} color={a.ecart_tva ? 'warning' : 'default'} />}
        {a.corrigee && <Chip size="small" color="info" label="Corrigée" />}
      </Box>
      <Typography variant="body2">{a.nom}</Typography>
      <Typography variant="body2">{[a.adresse, a.adresse_suite].filter((x) => !vide(x)).join(', ')}</Typography>
      <Typography variant="body2">{[a.code_postal, a.ville, a.pays].filter((x) => !vide(x)).join(' ')}</Typography>
      {a.corrigee && (
        <Typography variant="caption" color="text.secondary" component="div" sx={{ mt: 0.5, textDecoration: 'line-through' }}>
          Avant : {[a.nom_origine, a.adresse_origine, a.adresse_suite_origine, a.code_postal_origine, a.ville_origine]
            .filter((x) => !vide(x)).join(', ')}
        </Typography>
      )}
      {(a.siren || a.tva) && (
        <Typography variant="caption" color="text.secondary" component="div">
          {[a.siren && `SIREN ${a.siren}`, a.siret && `SIRET ${a.siret}`, a.tva && `TVA ${a.tva}`].filter(Boolean).join(' · ')}
        </Typography>
      )}
      {mails.length > 0 && (
        <Box sx={{ mt: 1 }}>
          {mails.map((m, i) => (
            <Box key={i} sx={{ display: 'flex', alignItems: 'center', gap: 1 }}>
              <MailIcon sx={{ fontSize: 16 }} color="action" />
              <Typography variant="caption">{[m.mail_1, m.mail_2].filter((x) => !vide(x)).join(' · ')}</Typography>
            </Box>
          ))}
        </Box>
      )}
    </Paper>
  );
};

const FicheClient: React.FC<{ cle: string | null; onClose: () => void }> = ({ cle, onClose }) => {
  const [fiche, setFiche] = useState<Fiche | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!cle) return;
    setFiche(null);
    setError(null);
    api.get<Fiche>('/finance/clients/fiche', { params: { cle } })
      .then((res) => setFiche(res.data))
      .catch((err) => setError(err?.response?.data?.error ?? 'Erreur lors du chargement de la fiche'));
  }, [cle]);

  const c = fiche?.client;
  const lib = (k: string) => LIBELLES_FICHE[k] ?? fiche?.libelles[k] ?? k;
  const paires = (cles: string[]): [string, Valeur | undefined][] => cles.map((k) => [lib(k), c?.[k]]);
  const idsAdresses = new Set((fiche?.adresses ?? []).map((a) => String(a.id_client)));
  const mailsDe = (id: Valeur) => (fiche?.mails ?? []).filter((m) => String(m.id_client) === String(id));
  const mailsOrphelins = (fiche?.mails ?? []).filter((m) => !idsAdresses.has(String(m.id_client)));

  return (
    <Drawer anchor="right" open={!!cle} onClose={onClose} PaperProps={{ sx: { width: { xs: '100%', md: 640 } } }}>
      <Box sx={{ p: 3 }}>
        <Box sx={{ display: 'flex', alignItems: 'flex-start', mb: 2 }}>
          <Box sx={{ flex: 1 }}>
            <Typography variant="h5" sx={{ fontWeight: 600 }}>{c?.name_1 ?? cle}</Typography>
            {c && (
              <Box sx={{ display: 'flex', gap: 1, mt: 1, flexWrap: 'wrap' }}>
                <Chip size="small" color="primary" label={`N° IFS ${c.numero_ifs ?? 'à attribuer'}`} />
                <Chip size="small" label={`${c.origine} ${c.cle}`} />
                {c.source === 'SAP_NOUVEAU' && <Chip size="small" color="warning" label="SAP_NOUVEAU" />}
                {c.mnemonique && <Chip size="small" variant="outlined" label={`Mnémo (ID AS400) ${c.mnemonique}`} />}
                {c.type_presta && <Chip size="small" variant="outlined" label={`Presta ${c.type_presta}`} />}
                {c.statut_sap && (
                  <Chip size="small" label={`SAP : ${c.statut_sap}`}
                    color={c.statut_sap === 'Trouvé' ? 'success' : c.statut_sap === 'Absent de SAP' ? 'error' : 'warning'} />
                )}
              </Box>
            )}
          </Box>
          <IconButton onClick={onClose} aria-label="Fermer"><CloseIcon /></IconButton>
        </Box>
        <Divider sx={{ mb: 2 }} />
        {error && <Alert severity="error">{error}</Alert>}
        {!fiche && !error && <LinearProgress />}
        {fiche && c && (<>
          <Section titre="Finance">
            <Champs paires={[
              ['Code TVA IFS', [c.code_tva_ifs, fiche.tva_libelle].filter((x) => !vide(x)).join(' — ')],
              ['Code TVA SAP', fiche.tva_sap],
              ['Terme de règlement', [c.terme_reglement, fiche.terme_libelle].filter((x) => !vide(x)).join(' — ')],
              ['Nom de la plateforme (démat)', c.nom_plateforme],
              ['Adresse électronique démat', c.email_demat],
              ['Mail de contact', c.email_contact],
              ['Ajout en', c.ajout_en],
            ]} />
          </Section>
          <Section titre="Coordonnées (liste des clients)">
            <Champs paires={[[lib('name_1'), [c.name_1, c.name_2, c.name_3, c.name_4].filter((x) => !vide(x)).join(' ')],
              ...paires(COORDONNEES)]} />
          </Section>
          <Section titre={`Adresses (${fiche.adresses.length})`}>
            {fiche.correction && (
              <Alert severity="info" sx={{ mb: 1.5 }}>
                Adresse de facturation corrigée par les contrôleurs : {[fiche.correction.name_1, fiche.correction.name_2,
                  fiche.correction.street, fiche.correction.postal_code, fiche.correction.city, fiche.correction.country]
                  .filter((x) => !vide(x)).join(', ')}
              </Alert>
            )}
            {fiche.adresses.length === 0 && (
              <Typography variant="body2" color="text.secondary">Aucune adresse dans le fichier des adresses.</Typography>
            )}
            {fiche.adresses.map((a) => <CarteAdresse key={String(a.id)} a={a} mails={mailsDe(a.id_client)} />)}
            {mailsOrphelins.length > 0 && (
              <Paper variant="outlined" sx={{ p: 1.5 }}>
                <Typography variant="body2" sx={{ fontWeight: 600, mb: 1 }}>Mails sans adresse correspondante</Typography>
                {mailsOrphelins.map((m, i) => (
                  <Typography key={i} variant="caption" component="div">
                    ID {m.id_client} : {[m.mail_1, m.mail_2].filter((x) => !vide(x)).join(' · ')}
                  </Typography>
                ))}
              </Paper>
            )}
          </Section>
          <Section titre={c.origine === 'SAP' ? 'SAP (KNA1 / KNB1 / KNVV)' : 'Données SAP du fichier'}>
            <Champs paires={paires(SAP_CHAMPS)} />
          </Section>
        </>)}
      </Box>
    </Drawer>
  );
};

export default FicheClient;
