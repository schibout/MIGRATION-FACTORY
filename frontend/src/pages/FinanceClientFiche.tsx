import {
    Add as AddIcon,
    ArrowBack as BackIcon,
    Email as MailIcon,
    LocalShipping as LivraisonIcon,
    Receipt as FacturationIcon,
    Save as SaveIcon,
} from '@mui/icons-material';
import {
    Alert,
    Box,
    Button,
    Chip,
    IconButton,
    LinearProgress,
    Paper,
    Table,
    TableBody,
    TableCell,
    TableRow,
    TextField,
    Tooltip,
    Typography,
} from '@mui/material';
import React, { useCallback, useEffect, useState } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import api from '../services/api';

// Fiche d'un client de Finance > Clients, modifiable par les contrôleurs de gestion
// (GET / PUT /finance/clients/fiche, migration 153) : la saisie écran l'emporte sur le fichier et SAP.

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

// Champs modifiables (CLI_EDITABLES, CLI_ADR_EDITABLES côté backend)
const IDENTITE = ['name_1', 'name_2', 'name_3', 'name_4', 'search_term', 'language'];
const COORDONNEES = ['street', 'postal_code', 'city', 'region', 'country', 'telephone', 'telephone_2', 'fax'];
const FISCAL = ['tax_number_1', 'tax_number_2', 'vat_number', 'siren'];
const FINANCE = ['code_tva_ifs', 'terme_reglement', 'payment_methods', 'incoterms_1', 'incoterms_2',
  'nom_plateforme', 'email_demat', 'email_contact'];
const ADRESSE = ['nom', 'adresse', 'adresse_suite', 'code_postal', 'ville', 'pays', 'incoterm', 'code_transport',
  'siren', 'siret', 'tva', 'code_tva_ifs'];
const SAP_LECTURE = ['kunnr', 'account_group', 'company_code', 'reconciliation_account', 'sales_organization',
  'distribution_channel', 'division', 'pricing_procedure', 'created_on', 'created_by', 'order_block',
  'delivery_block', 'billing_block', 'central_block', 'deletion_flag'];

const LIBELLES: Record<string, string> = {
  name_1: 'Raison sociale', name_2: 'Nom 2', name_3: 'Nom 3', name_4: 'Nom 4', street: 'Rue',
  postal_code: 'Code postal', city: 'Ville', region: 'Région', country: 'Pays', telephone: 'Téléphone',
  telephone_2: 'Téléphone 2', fax: 'Fax', language: 'Langue', search_term: 'Critère de recherche',
  tax_number_1: 'N° fiscal 1 (SIRET)', tax_number_2: 'N° fiscal 2', vat_number: 'N° TVA intracommunautaire',
  siren: 'SIREN', code_tva_ifs: 'Code TVA IFS', terme_reglement: 'Terme de règlement',
  payment_methods: 'Modes de paiement', incoterms_1: 'Incoterm', incoterms_2: 'Lieu incoterm',
  nom_plateforme: 'Plateforme démat', email_demat: 'Adresse électronique démat', email_contact: 'Mail de contact',
  kunnr: 'N° client SAP (KUNNR)', account_group: 'Groupe de comptes', company_code: 'Société (BUKRS)',
  reconciliation_account: 'Compte collectif', sales_organization: 'Organisation commerciale (VKORG)',
  distribution_channel: 'Canal de distribution', division: "Secteur d'activité", pricing_procedure: 'Schéma de calcul',
  created_on: 'Créé le', created_by: 'Créé par', order_block: 'Blocage commande', delivery_block: 'Blocage livraison',
  billing_block: 'Blocage facturation', central_block: 'Blocage central', deletion_flag: 'Marqué pour suppression',
  nom: 'Nom', adresse: 'Adresse', adresse_suite: 'Adresse suite', code_postal: 'Code postal', ville: 'Ville',
  pays: 'Pays', incoterm: 'Incoterm', code_transport: 'Code transport', siret: 'SIRET', tva: 'TVA',
  mail_1: 'Mail 1', mail_2: 'Mail 2',
};

const vide = (v: Valeur | undefined) => v == null || v === '';
const texte = (v: Valeur | undefined) => (v == null ? '' : String(v));
const modifie = (l: Ligne) => (l.modifie_le
  ? `Modifié par ${l.modifie_par ?? '?'} le ${new Date(String(l.modifie_le)).toLocaleString('fr-FR')}` : null);
// Lignes ajoutées à l'écran, pas encore enregistrées : clé locale négative, pas d'id
let prochaineCle = -1;

const Section: React.FC<{ titre: string; action?: React.ReactNode; children: React.ReactNode }> = ({ titre, action, children }) => (
  <Paper variant="outlined" sx={{ p: 2, mb: 2 }}>
    <Box sx={{ display: 'flex', alignItems: 'center', mb: 1.5 }}>
      <Typography variant="subtitle1" sx={{ fontWeight: 600, color: 'primary.main', flex: 1 }}>{titre}</Typography>
      {action}
    </Box>
    {children}
  </Paper>
);

const Champs: React.FC<{ cles: string[]; ligne: Ligne; origine: Ligne; onChange: (k: string, v: string) => void }> = (
  { cles, ligne, origine, onChange },
) => (
  <Box sx={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(220px, 1fr))', gap: 1.5 }}>
    {cles.map((k) => (
      <TextField key={k} size="small" label={LIBELLES[k] ?? k} value={texte(ligne[k])}
        onChange={(e) => onChange(k, e.target.value)}
        color={texte(ligne[k]) !== texte(origine[k]) ? 'warning' : undefined}
        focused={texte(ligne[k]) !== texte(origine[k]) || undefined} />
    ))}
  </Box>
);

const FinanceClientFiche: React.FC = () => {
  const { cle = '' } = useParams();
  const navigate = useNavigate();
  const [fiche, setFiche] = useState<Fiche | null>(null);
  const [client, setClient] = useState<Ligne>({});
  const [adresses, setAdresses] = useState<Ligne[]>([]);
  const [mails, setMails] = useState<Ligne[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const charger = useCallback(() => {
    setError(null);
    api.get<Fiche>('/finance/clients/fiche', { params: { cle } })
      .then((res) => {
        setFiche(res.data);
        setClient(res.data.client);
        setAdresses(res.data.adresses);
        setMails(res.data.mails);
      })
      .catch((err) => setError(err?.response?.data?.error ?? 'Erreur lors du chargement de la fiche'));
  }, [cle]);

  useEffect(() => { setFiche(null); charger(); }, [charger]);

  const origine = (liste: Ligne[], l: Ligne) => liste.find((o) => o.id === l.id) ?? {};
  const ecarts = (l: Ligne, o: Ligne, cles: string[]) =>
    Object.fromEntries(cles.filter((k) => texte(l[k]) !== texte(o[k])).map((k) => [k, l[k]]));

  // Seules les valeurs modifiées partent : une ligne non touchée n'est pas marquée « modifiée à l'écran »
  const changements = () => {
    if (!fiche) return null;
    const c = ecarts(client, fiche.client, [...IDENTITE, ...COORDONNEES, ...FISCAL, ...FINANCE]);
    const a: Ligne[] = adresses.map((l) => (l.id
      ? { id: l.id, ...ecarts(l, origine(fiche.adresses, l), ADRESSE) }
      : { id_client: l.id_client, ...ecarts(l, {}, ADRESSE) }))
      .filter((l: Ligne) => !l.id || Object.keys(l).length > 1);
    const m = mails.map((l) => (l.id
      ? { id: l.id, mail_1: l.mail_1, mail_2: l.mail_2, change: !!Object.keys(ecarts(l, origine(fiche.mails, l), ['mail_1', 'mail_2'])).length }
      : { id_client: l.id_client, mail_1: l.mail_1, mail_2: l.mail_2, change: true }))
      .filter((l) => l.change).map(({ change: _, ...l }) => l);
    return Object.keys(c).length || a.length || m.length ? { cle: fiche.client.cle, client: c, adresses: a, mails: m } : null;
  };
  const aEnregistrer = changements();

  const enregistrer = async () => {
    if (!aEnregistrer) return;
    if (adresses.some((l) => !l.id && vide(l.id_client))) {
      setError("Renseigner l'ID de chaque nouvelle adresse (1 = facturation, autre = livraison)");
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await api.put('/finance/clients/fiche', aEnregistrer);
      setMessage('Modifications enregistrées');
      charger();
    } catch (err: any) {
      setError(err?.response?.data?.error ?? "Erreur lors de l'enregistrement");
    } finally {
      setSaving(false);
    }
  };

  const majAdresse = (cleLocale: Valeur, k: string, v: string) =>
    setAdresses((l) => l.map((a) => ((a.id ?? a._cle) === cleLocale ? { ...a, [k]: v } : a)));
  const majMail = (cleLocale: Valeur, k: string, v: string) =>
    setMails((l) => l.map((m) => ((m.id ?? m._cle) === cleLocale ? { ...m, [k]: v } : m)));
  const ajouterMail = (idClient: Valeur) => setMails((l) => [...l, { _cle: prochaineCle--, id_client: idClient, mail_1: '', mail_2: '' }]);

  const c = fiche?.client;
  const idsAdresses = new Set(adresses.map((a) => texte(a.id_client)));
  const mailsDe = (id: Valeur) => mails.filter((m) => texte(m.id_client) === texte(id));
  const mailsOrphelins = mails.filter((m) => !idsAdresses.has(texte(m.id_client)));

  // Fonction de rendu, pas un composant : un composant déclaré ici serait recréé à chaque frappe (perte du focus)
  const champsMails = (liste: Ligne[]) => (
    <>
      {liste.map((m) => {
        const k = m.id ?? m._cle;
        return (
          <Box key={String(k)} sx={{ display: 'flex', alignItems: 'center', gap: 1, mt: 1 }}>
            <MailIcon fontSize="small" color="action" />
            {['mail_1', 'mail_2'].map((f) => (
              <TextField key={f} size="small" type="email" label={LIBELLES[f]} value={texte(m[f])} sx={{ flex: 1 }}
                onChange={(e) => majMail(k, f, e.target.value)} />
            ))}
          </Box>
        );
      })}
    </>
  );

  return (
    <Box sx={{ p: 3, maxWidth: 1400 }}>
      <Box sx={{ display: 'flex', alignItems: 'flex-start', gap: 1, mb: 2 }}>
        <Tooltip title="Retour à la liste des clients">
          <IconButton onClick={() => navigate('/finance/clients')}><BackIcon /></IconButton>
        </Tooltip>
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
              {modifie(c) && <Chip size="small" color="info" label={modifie(c)} />}
            </Box>
          )}
        </Box>
        <Button disabled={!aEnregistrer || saving} onClick={charger}>Annuler</Button>
        <Button variant="contained" startIcon={<SaveIcon />} disabled={!aEnregistrer || saving} onClick={enregistrer}>
          Enregistrer
        </Button>
      </Box>
      {saving && <LinearProgress sx={{ mb: 1 }} />}
      {error && <Alert severity="error" sx={{ mb: 2 }} onClose={() => setError(null)}>{error}</Alert>}
      {message && <Alert severity="success" sx={{ mb: 2 }} onClose={() => setMessage(null)}>{message}</Alert>}
      {!fiche && !error && <LinearProgress />}
      {fiche && c && (<>
        <Alert severity="info" sx={{ mb: 2 }}>
          Les modifications enregistrées ici l'emportent sur le fichier des contrôleurs (réimport) et sur SAP.
          Un client SAP modifié n'est plus relu de KNA1 / KNB1 / KNVV.
        </Alert>
        <Section titre="Identification">
          <Champs cles={IDENTITE} ligne={client} origine={fiche.client} onChange={(k, v) => setClient({ ...client, [k]: v })} />
        </Section>
        <Section titre="Coordonnées">
          <Champs cles={[...COORDONNEES, ...FISCAL]} ligne={client} origine={fiche.client}
            onChange={(k, v) => setClient({ ...client, [k]: v })} />
        </Section>
        <Section titre="Finance">
          <Champs cles={FINANCE} ligne={client} origine={fiche.client} onChange={(k, v) => setClient({ ...client, [k]: v })} />
          <Typography variant="caption" color="text.secondary" component="div" sx={{ mt: 1 }}>
            {[fiche.tva_libelle && `TVA IFS : ${fiche.tva_libelle}`, fiche.tva_sap && `Code TVA SAP : ${fiche.tva_sap}`,
              fiche.terme_libelle && `Terme : ${fiche.terme_libelle}`].filter(Boolean).join(' · ')}
          </Typography>
        </Section>
        <Section
          titre={`Adresses (${adresses.length})`}
          action={(
            <Tooltip title={c.numero_ifs ? '' : 'Client sans N° IFS : adresses impossibles à rattacher'}>
              <span>
                <Button size="small" startIcon={<AddIcon />} disabled={!c.numero_ifs}
                  onClick={() => setAdresses((l) => [...l, { _cle: prochaineCle--, id_client: '' }])}>
                  Ajouter une adresse
                </Button>
              </span>
            </Tooltip>
          )}
        >
          {fiche.correction && (
            <Alert severity="info" sx={{ mb: 1.5 }}>
              Adresse de facturation corrigée par les contrôleurs (fichier) : {[fiche.correction.name_1, fiche.correction.name_2,
                fiche.correction.street, fiche.correction.postal_code, fiche.correction.city, fiche.correction.country]
                .filter((x) => !vide(x)).join(', ')}
            </Alert>
          )}
          {adresses.length === 0 && (
            <Typography variant="body2" color="text.secondary">Aucune adresse dans le fichier des adresses.</Typography>
          )}
          {adresses.map((a) => {
            const k = a.id ?? a._cle;
            const facturation = texte(a.id_client) === '1';
            return (
              <Paper key={String(k)} variant="outlined" sx={{ p: 1.5, mb: 1.5, borderColor: facturation ? 'primary.light' : 'divider' }}>
                <Box sx={{ display: 'flex', alignItems: 'center', gap: 1, mb: 1.5, flexWrap: 'wrap' }}>
                  {facturation ? <FacturationIcon color="primary" fontSize="small" /> : <LivraisonIcon color="action" fontSize="small" />}
                  {a.id ? (
                    <Typography variant="body2" sx={{ fontWeight: 600 }}>
                      {facturation ? 'Facturation et document' : 'Livraison'} — ID {a.id_client}
                    </Typography>
                  ) : (
                    <TextField size="small" label="ID adresse (1 = facturation)" value={texte(a.id_client)} required
                      onChange={(e) => majAdresse(k, 'id_client', e.target.value)} />
                  )}
                  {a.corrigee && <Chip size="small" color="info" label="Corrigée (fichier)" />}
                  {a.ecart_tva && <Chip size="small" color="warning" label="Écart TVA avec le client" />}
                  {modifie(a) && <Chip size="small" color="info" variant="outlined" label={modifie(a)} />}
                  <Box sx={{ flex: 1 }} />
                  <Button size="small" startIcon={<AddIcon />} disabled={vide(a.id_client)} onClick={() => ajouterMail(a.id_client)}>
                    Mail
                  </Button>
                </Box>
                <Champs cles={ADRESSE} ligne={a} origine={a.id ? origine(fiche.adresses, a) : {}}
                  onChange={(f, v) => majAdresse(k, f, v)} />
                {champsMails(mailsDe(a.id_client))}
              </Paper>
            );
          })}
          {mailsOrphelins.length > 0 && (
            <Paper variant="outlined" sx={{ p: 1.5 }}>
              <Typography variant="body2" sx={{ fontWeight: 600 }}>Mails sans adresse correspondante</Typography>
              {champsMails(mailsOrphelins)}
            </Paper>
          )}
        </Section>
        <Section titre={c.origine === 'SAP' ? 'SAP (KNA1 / KNB1 / KNVV), lecture seule' : 'Données SAP du fichier, lecture seule'}>
          <Table size="small">
            <TableBody>
              {SAP_LECTURE.filter((k) => !vide(c[k])).map((k) => (
                <TableRow key={k}>
                  <TableCell sx={{ color: 'text.secondary', width: 320, border: 0, py: 0.5 }}>{LIBELLES[k]}</TableCell>
                  <TableCell sx={{ border: 0, py: 0.5 }}>{texte(c[k])}</TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        </Section>
      </>)}
    </Box>
  );
};

export default FinanceClientFiche;
