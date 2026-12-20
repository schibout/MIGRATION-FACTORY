import {
    People as ClientIcon,
    PersonSearch as ManquantIcon,
    Rule as ControleIcon,
    Store as FournisseurIcon,
} from '@mui/icons-material';
import { Box, Card, CardActionArea, Grid, Typography } from '@mui/material';
import React from 'react';
import { useNavigate } from 'react-router-dom';

// Finance > Contrôles : une carte par domaine contrôlé (articles à venir)
const controles = [
  {
    title: 'Contrôle fournisseurs',
    path: '/finance/controles/fournisseurs',
    icon: <FournisseurIcon sx={{ fontSize: 48, color: '#6d4c41' }} />,
    description: 'Contradictions du périmètre fournisseurs (SAP, fichier validé, tables IFS chargées) à faire corriger '
      + 'avant le chargement dans IFS, rapport Excel pour les fonctionnels',
  },
  {
    title: 'Fournisseurs manquants',
    path: '/finance/controles/fournisseurs-manquants',
    icon: <ManquantIcon sx={{ fontSize: 48, color: '#c62828' }} />,
    description: 'Fournisseurs non exportés vers IFS mais seuls fournisseurs d\'articles exportés (lien article '
      + 'fournisseur) ou fournisseurs de commandes d\'achat ouvertes : tableau avec la cause, export Excel',
  },
  {
    title: 'Contrôle clients',
    path: '/finance/controles/clients',
    icon: <ClientIcon sx={{ fontSize: 48, color: '#1565c0' }} />,
    description: 'Contradictions des clients (fichiers des contrôleurs, SAP : N° IFS, TVA, SIREN, adresses, règlement) à '
      + 'faire corriger avant le chargement dans IFS, rapport Excel pour les fonctionnels',
  },
];

const FinanceControles: React.FC = () => {
  const navigate = useNavigate();

  return (
    <Box sx={{ width: '100%', p: 3 }}>
      <Box sx={{ display: 'flex', alignItems: 'center', mb: 4 }}>
        <ControleIcon sx={{ fontSize: 40, color: 'primary.main', mr: 2 }} />
        <Typography variant="h4" component="h1" sx={{ fontWeight: 600 }}>
          Contrôles
        </Typography>
      </Box>
      <Grid container spacing={3}>
        {controles.map((item) => (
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

export default FinanceControles;
