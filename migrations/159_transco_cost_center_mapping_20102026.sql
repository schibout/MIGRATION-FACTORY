-- =====================================================
-- 159 : Transcodification COST_CENTER alignee sur le fichier des controleurs (2026-12-21)
--
-- Source : docs/DocsFinanceTreso/Mapping Anciens CC _ Nouveaux CC 20102026.xlsx,
-- feuille « Liste CC SAP 20102026 » (centre SAP -> CC IFS, aucune contradiction interne).
-- 54 centres SAP pointaient vers un autre centre IFS : toutes les nouvelles cibles
-- sont dans la feuille « Liste finale CC IFS » (5 anciennes cibles n'y figurent plus).
-- 1 centre absent ajoute. Non repris : 6 lignes dont la cible est une note
-- (« Voir avec Kherdine... ») et non un centre IFS ; 32 centres de la transco absents
-- du fichier restent inchanges.
-- Garde-fou : la mise a jour ne touche une ligne que si sa cible est encore l'ancienne
-- valeur (une correction faite depuis dans l'ecran Transcodification est conservee).
-- Le centre IFS des ecrans Finance est recalcule par clean_data.alimenter_centre_cout().
--
-- Idempotent. Rollback : UPDATE ... SET target_value = v.ancien FROM (VALUES ci-dessous) v
--   WHERE source_value = v.centre AND target_value = v.nouveau ;
--   DELETE ... WHERE category = 'COST_CENTER' AND created_by = 'migration_159'.
-- =====================================================

BEGIN;

UPDATE public."TranscodificationTable" t
SET target_value = v.nouveau, description = v.libelle,
    updated_by = 'migration_159', updated_at = CURRENT_TIMESTAMP
FROM (VALUES
    ('90D958539', '90C130000', '90I230000', 'Am.Fonderie CS'),
    ('90D958540', '90C130000', '90I230000', 'Am.Fonderie CS'),
    ('90D959539', '90C130000', '90I230000', 'Am.Fonderie CS'),
    ('90S319000', '90S110000', '90C319000', 'Réseaux Air Castel'),
    ('90S319150', '90S110000', '90C319150', 'Réseau Eau Castel'),
    ('92D958490', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958520', '92S210000', '92I210000', 'Am.Anodes'),
    ('92D958521', '92S220010', '92I220010', 'Am.Electrolyse'),
    ('92D958522', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958523', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958528', '92S220010', '92I220010', 'Am.Electrolyse'),
    ('92D958530', '92S220010', '92I220010', 'Am.Electrolyse'),
    ('92D958531', '92S230000', '92I232000', 'Am.Fond Plq'),
    ('92D958532', '92S230000', '92I233035', 'Am.Fond Fil'),
    ('92D958535', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958538', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D958539', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D958540', '92S230000', '92I232000', 'Am.Fond Plq'),
    ('92D958545', '92S230000', '92I233035', 'Am.Fond Fil'),
    ('92D958550', '92S210000', '92I210000', 'Am.Anodes'),
    ('92D958590', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958595', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958680', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D958681', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D958690', '92C130000', '92I130000', 'Am.Communs'),
    ('92D958691', '92C130000', '92I130000', 'Am.Communs'),
    ('92D959490', '92C130000', '92I130000', 'Am.Communs'),
    ('92D959520', '92S210000', '92I210000', 'Am.Anodes SJ'),
    ('92D959521', '92S220010', '92I220010', 'Am.Electrolyse'),
    ('92D959522', '92C130000', '92I130000', 'Am.Communs'),
    ('92D959523', '92C130000', '92I130000', 'Am.Communs'),
    ('92D959528', '92S220010', '92I220010', 'Am.Electrolyse'),
    ('92D959531', '92S230000', '92I232000', 'Am.Fond Plq SJ'),
    ('92D959532', '92S230000', '92I233035', 'Am.Fond Fil SJ'),
    ('92D959538', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D959539', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D959590', '92C130000', '92I130000', 'Am.Communs'),
    ('92D959681', '92S230000', '92I230000', 'Am.Fond Commun.à répartir'),
    ('92D959691', '92C130000', '92I130000', 'Am.Communs'),
    ('92D999106', '92C139999', '92I130000', 'Am.Communs'),
    ('92E210900', '92E210960', '92E210900', 'Gros Entretiens Carbone'),
    ('92E251000', '92S220010', '92E220010', 'Frais Communs Electrolyse'),
    ('92E310900', '92E310940', '92E310910', 'Gros Entretiens ATC'),
    ('92E312100', '92A310030', '92E312030', 'FCSM SST'),
    ('92E319010', '92C319150', '92E319150', 'Réseau Eau Industrielle'),
    ('92E319020', '92C319150', '92E319150', 'Réseau Eau Industrielle'),
    ('92E319030', '92C319150', '92E319150', 'Réseau Eau Industrielle'),
    ('92E319040', '92E319000', '92E319100', 'Entretien voierie'),
    ('92S110100', '92S110100', '92C110100', 'Communication'),
    ('92S120160', '92S120160', '92C120160', 'Restaurant d''entreprise'),
    ('92S121000', '92S121000', '92C121000', 'Foyer'),
    ('92S130000', '92S130000', '92C130000', 'Finances production'),
    ('92S210025', '92E210025', '92S210025', 'Concassage recyclés'),
    ('92S319250', '92S319250', '92C319250', 'Reseau Gaz')
) AS v(centre, ancien, nouveau, libelle)
WHERE t.category = 'COST_CENTER' AND t.source_system = 'SAP' AND t.target_system = 'IFS'
  AND t.source_value = v.centre AND t.target_value = v.ancien;

INSERT INTO public."TranscodificationTable"
    (category, source_system, target_system, source_value, target_value, description, created_by, updated_by, is_active)
SELECT 'COST_CENTER', 'SAP', 'IFS', v.centre, v.cible, v.libelle, 'migration_159', 'migration_159', true
FROM (VALUES
    ('92D997004', '92C139999', 'Finances Hors Production')
) AS v(centre, cible, libelle)
ON CONFLICT (category, source_system, target_system, source_value) DO NOTHING;

COMMIT;
