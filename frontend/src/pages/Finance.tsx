import {
    AccountBalance as ImmobilisationIcon,
    AccountTree as ComptesIcon,
    MenuBook as GuideIcon,
    People as ClientIcon,
    ShoppingCart as CommandeAchatIcon,
    Store as FournisseurIcon,
    Timeline as HistoriqueIcon,
    Euro as FinanceIcon,
    Hub as CentreCoutIcon,
    Inventory2 as ArticleIcon,
    Rule as ControleIcon,
} from '@mui/icons-material';
import { Box, Card, CardActionArea, Grid, Typography } from '@mui/material';
import React from 'react';
import { useNavigate } from 'react-router-dom';

// Menu Finance : une carte par écran.
const financeItems = [
  {
    title: 'Immobilisations',
    path: '/finance/immobilisations',
    icon: <ImmobilisationIcon sx={{ fontSize: 48, color: '#5d4037' }} />,
    description: 'Immobilisations SAP STJN : comptes, amortissement, imputation, valeur d\'acquisition et VNC, synchronisables depuis SAP',
  },
  {
    title: 'Comptes des immobilisations',
    path: '/finance/comptes',
    icon: <ComptesIcon sx={{ fontSize: 48, color: '#5d4037' }} />,
    description: 'Conversion des comptes PCG SAP vers IFS et transco des comptes portés par les fiches immobilisations',
  },
  {
    title: 'Mode d\'emploi immobilisations',
    path: '/mode-emploi?guide=finance-immobilisations.html',
    icon: <GuideIcon sx={{ fontSize: 48, color: '#5d4037' }} />,
    description: 'Sources SAP, calculs (zone 02, VNC), Méthode de reprise IFS, utilisation des écrans Immobilisations et Comptes',
  },
  {
    title: 'Commandes d\'achat',
    path: '/finance/commandes-achat',
    icon: <CommandeAchatIcon sx={{ fontSize: 48, color: '#00897b' }} />,
    description: 'Commandes d\'achat SAP ouvertes (reliquat à livrer) au format de reprise IFS, synchronisables depuis SAP',
  },
  {
    title: 'Historique des coûts par projet',
    path: '/finance/historique-couts',
    icon: <HistoriqueIcon sx={{ fontSize: 48, color: '#3949ab' }} />,
    description: 'Réel, plan, budget annuel et engagements par projet SAP, année et période (RPSCO), synchronisables depuis SAP',
  },
  {
    title: 'Centres de coût',
    path: '/finance/centres-cout',
    icon: <CentreCoutIcon sx={{ fontSize: 48, color: '#7b1fa2' }} />,
    description: 'Centres de coût SAP et centre IFS correspondant, caractéristiques, dépenses et revenus réels par année et période (COSP), synchronisables depuis SAP',
  },
  {
    title: 'Fournisseurs',
    path: '/finance/fournisseurs',
    icon: <FournisseurIcon sx={{ fontSize: 48, color: '#6d4c41' }} />,
    description: 'Fournisseurs du fichier de sélection + créés dans SAP après la date d\'arrêté (paramétrable), synchronisables depuis SAP',
  },
  {
    title: 'Clients',
    path: '/finance/clients',
    icon: <ClientIcon sx={{ fontSize: 48, color: '#1565c0' }} />,
    description: 'Clients AS400 et SAP du fichier des contrôleurs de gestion : N° IFS, codes TVA, termes de règlement, synchronisables depuis SAP',
  },
  {
    title: 'Articles',
    path: '/finance/articles',
    icon: <ArticleIcon sx={{ fontSize: 48, color: '#00838f' }} />,
    description: 'Articles SAP (même table que Données SAP > Articles), marqués SAP_NOUVEAU si créés après la date d\'arrêté, import du fichier validé',
  },
  {
    title: 'Contrôles',
    path: '/finance/controles',
    icon: <ControleIcon sx={{ fontSize: 48, color: '#c62828' }} />,
    description: 'Contradictions à faire corriger en amont avant le chargement dans IFS : contrôle fournisseurs et clients, rapport Excel pour les fonctionnels',
  },
];

const Finance: React.FC = () => {
  const navigate = useNavigate();

  return (
    <Box sx={{ width: '100%', p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 4 }}>
        <FinanceIcon sx={{ fontSize: 40, color: 'primary.main', mr: 2 }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          FINANCE
        </Typography>
      </Box>

      <Grid container spacing={3}>
        {financeItems.map((item) => (
          <Grid item xs={12} md={6} lg={4} key={item.path}>
            <Card sx={{ height: '100%', transition: 'all 0.3s ease', '&:hover': { transform: 'translateY(-8px)', boxShadow: '0 12px 32px rgba(0,0,0,0.15)' } }}>
              <CardActionArea onClick={() => navigate(item.path)} sx={{ height: '100%', p: 4, textAlign: 'center' }}>
                <Box sx={{ mb: 2 }}>{item.icon}</Box>
                <Typography variant="h6" component="h2" sx={{ mb: 1, fontWeight: 600 }}>
                  {item.title}
                </Typography>
                <Typography variant="body2" color="text.secondary">
                  {item.description}
                </Typography>
              </CardActionArea>
            </Card>
          </Grid>
        ))}
      </Grid>
    </Box>
  );
};

export default Finance;
