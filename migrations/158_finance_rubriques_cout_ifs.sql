-- =====================================================
-- 158 : Finance > Centres de cout, correspondance compte SAP -> rubrique de couts IFS (2026-12-21)
--
-- public.ifs_rubrique_cout : referentiel des rubriques de couts IFS par site (SJ, CS ;
--   site '' quand le fichier ne le donne pas), repris du classeur des controleurs
--   « Rubriques secondaires deversement analytique.xlsx » (docs/DocsFinanceTreso).
-- Correspondance compte -> rubrique = transcodification categorie COST_BUCKET
--   (source_value = compte / nature SAP sans zeros de tete, target_value = rubrique IFS),
--   modifiable dans Parametrage > Transcodification.
-- clean_data.proposer_rubrique_cout() : propose une rubrique aux comptes de
--   clean_data.centre_cout_nature qui n'en ont pas (regles sur le compte PCG France
--   et le libelle). Propositions : created_by = 'proposition_auto', updated_by NULL ;
--   une ligne modifiee dans l'ecran (updated_by renseigne) est consideree validee.
--   ON CONFLICT DO NOTHING : une correspondance existante n'est jamais remplacee.
-- Comptes sans proposition : produits (7), financier / exceptionnel / provisions
--   (66, 67, 686-687), impot sur les benefices et participation (69), comptes de tiers.
--
-- Idempotent. Rollback : DELETE FROM public."TranscodificationTable"
--   WHERE category = 'COST_BUCKET' AND created_by = 'proposition_auto' AND updated_by IS NULL;
--   DROP FUNCTION clean_data.proposer_rubrique_cout(); DROP TABLE public.ifs_rubrique_cout;
-- =====================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.ifs_rubrique_cout (
    code           varchar(10) NOT NULL,
    site           varchar(5)  NOT NULL DEFAULT '',
    description    text,
    site_libelle   text,
    type_rubrique  text,
    type_cout      text,
    approprie      text,
    direct         text,
    variable       text,
    PRIMARY KEY (code, site)
);

INSERT INTO public.ifs_rubrique_cout
    (code, site, description, site_libelle, type_rubrique, type_cout, approprie, direct, variable)
VALUES
    ('ANSCB', 'SJ', 'ANODE SCELLEE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('NS021', 'SJ', 'ELECTRICITE REPARTIE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS022', 'SJ', 'COMBUSTIBLES', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS023', 'SJ', 'MO REPARTI', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS024', 'SJ', 'FOURNITURES', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS025', 'SJ', 'PRESTATION & SOUS TRAITANCE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS026', 'SJ', 'Prestation Interne', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS027', 'SJ', 'MAINTENANCE REPARTIE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS210', '', 'MO A REPARTIR', NULL, NULL, NULL, NULL, NULL, NULL),
    ('ALLIA', 'SJ', 'CONSO. ALLIAGES', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('MAGNE', 'SJ', 'CONSO. MAGNESIUM', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('SILIC', 'SJ', 'CONSO. SILICIUM', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ELECT', 'SJ', 'CONSO. METAL ELECTROLYSE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('TIERM', 'SJ', 'CONSO. METAL TIER', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('AUTRE', 'SJ', 'CONSO. AUTRES', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('METAL', 'SJ', 'CONSOMMATION METAL', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('BRAI', 'SJ', '+ CONSOMMATION BRAI', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('COKE', 'SJ', '+ CONSOMMATION COKE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('PDTCA', 'SJ', 'Produits Intermédiaires Anodes', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('RECYC', 'SJ', 'Produits résiduels recyclés anodes', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ALUMI', 'SJ', 'STK MP & FOURN - ALUMINE CALCINEE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('FLUOR', 'SJ', 'STK MP & FOURN-FLUORURE D''ALU ALF3', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('PDTEL', 'SJ', '+ CONSOMMATION MATIE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ANODE', 'SJ', '+ CONSOMMATION ANODE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('NS021', 'CS', 'ELECTRICITE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS022', 'CS', 'COMBUSTIBLES', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS023', 'CS', 'MOD', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS024', 'CS', 'FOURNITURES', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS025', 'CS', 'PRESTATION & SOUS TRAITANCE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS027', 'CS', 'MAINTENANCE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS400', 'CS', 'FRAIS GENERAUX', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS401', 'CS', 'AMORTISSEMENTS', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS402', 'CS', 'IMPOTS & TAXES', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('ALLIA', 'CS', 'CONSO. ALLIAGES', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('MAGNE', 'CS', 'CONSO. MAGNESIUM', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('SILIC', 'CS', 'CONSO. SILICIUM', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ELECT', 'CS', 'CONSO. METAL ELECTROLYSE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('TIERM', 'CS', 'CONSO. METAL TIER', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('AUTRE', 'CS', 'CONSO. AUTRES', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('METAL', 'CS', 'CONSOMMATION METAL', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('BRAI', 'CS', '+ CONSOMMATION BRAI', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('COKE', 'CS', '+ CONSOMMATION COKE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('PDTCA', 'CS', 'Produits Intermédiaires Anodes', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('RECYC', 'CS', 'Produits résiduels recyclés anodes', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ALUMI', 'CS', 'STK MP & FOURN - ALUMINE CALCINEE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('FLUOR', 'CS', 'STK MP & FOURN-FLUORURE D''ALU ALF3', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('PDTEL', 'CS', '+ CONSOMMATION MATIE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('ANODE', 'CS', '+ CONSOMMATION ANODE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Variable'),
    ('MPRI', 'SJ', 'METAL PRIMAIRE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('MSEC', 'SJ', 'METAL SECONDAIRE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('REFU', 'SJ', 'REFUSION REBUTS INTERNE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('RTSJ', 'SJ', 'REBUTS DE SAINT JEAN', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('MPRI', 'CS', 'METAL PRIMAIRE', 'Castelsarrasin', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('MSEC', 'CS', 'METAL SECONDAIRE', 'Castelsarrasin', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('REFU', 'CS', 'REFUSION REBUTS INTERNE', 'Castelsarrasin', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('RTSJ', 'CS', 'REBUTS DE SAINT JEAN', 'Castelsarrasin', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('NS026', 'CS', 'Prestation Interne', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('ANCRB', 'SJ', 'ANODE CRUE BIS', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('ANCUB', 'SJ', 'ANODE CUITE BIS', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('ANREC', 'SJ', 'ANODE RECYCLEE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('NS211', '', 'MO ETT A REPARTIR', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS221', 'CS', 'Traitement du bain', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS222', 'CS', 'Chantier scellement', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS223', 'CS', 'Captation', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS224', 'CS', 'Traitement du bain', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS226', 'CS', 'Exploitation série', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS227', 'CS', 'Four à chambre', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS228', 'CS', 'FC Gazetterie', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS235', 'CS', 'Preconcassage', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS236', 'CS', 'TOUR A PATE', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS246', 'CS', 'FS Atelier carbon', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('CARSO', 'SJ', 'CARBONATE DE SOUDE', 'St Jean de Maurienne', 'Rubrique éléments', 'Non utilisé', 'Approprié', 'Indirect', 'Variable'),
    ('110', 'CS', 'Estimated Material Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('120', 'CS', 'Latest Purchase Price', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('130', 'CS', 'Average Purchase Price', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('140', 'CS', 'Planned Purchase Price', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('160', 'CS', 'Purchase Additional Cost Amount', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('170', 'CS', 'Purch Charge on Supplier for Part', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('510', 'CS', 'Inter-site Material Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('200', 'CS', 'Labor Runtime Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('201', 'CS', 'Labor Setup Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('221', 'CS', 'Labor Overhead Cost', 'Castelsarrasin', 'Rubrique éléments', 'Frais généraux main-d''œuvre', 'Irrécupérable', 'Indirect', 'Variable'),
    ('250', 'CS', 'Contract Labor Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('300', 'CS', 'Machine Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût de machine', 'Approprié', 'Direct', 'Variable'),
    ('321', 'CS', 'Machine Overhead1 Cost', 'Castelsarrasin', 'Rubrique éléments', 'Frais généraux machine1', 'Irrécupérable', 'Indirect', 'Variable'),
    ('322', 'CS', 'Machine Overhead2 Cost', 'Castelsarrasin', 'Rubrique éléments', 'Frais généraux machine2', 'Irrécupérable', 'Indirect', 'Variable'),
    ('400', 'CS', 'Sub-contracting Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût sous-traitance', 'Irrécupérable', 'Indirect', 'Variable'),
    ('421', 'CS', 'Sub-contracting Overhead Cost', 'Castelsarrasin', 'Rubrique éléments', 'Frais généraux sous-traitance', 'Irrécupérable', 'Indirect', 'Variable'),
    ('150', 'CS', 'DOP Purchased Material Cost', 'Castelsarrasin', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('110', 'SJ', 'Estimated Material Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('120', 'SJ', 'Latest Purchase Price', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('130', 'SJ', 'Average Purchase Price', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('140', 'SJ', 'Planned Purchase Price', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('160', 'SJ', 'Purchase Additional Cost Amount', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('170', 'SJ', 'Purch Charge on Supplier for Part', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('510', 'SJ', 'Inter-site Material Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('200', 'SJ', 'Labor Runtime Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('201', 'SJ', 'Labor Setup Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('221', 'SJ', 'Labor Overhead Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Frais généraux main-d''œuvre', 'Irrécupérable', 'Indirect', 'Variable'),
    ('250', 'SJ', 'Contract Labor Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût main-d''œuvre', 'Approprié', 'Direct', 'Variable'),
    ('300', 'SJ', 'Machine Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût de machine', 'Approprié', 'Direct', 'Variable'),
    ('321', 'SJ', 'Machine Overhead1 Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Frais généraux machine1', 'Irrécupérable', 'Indirect', 'Variable'),
    ('322', 'SJ', 'Machine Overhead2 Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Frais généraux machine2', 'Irrécupérable', 'Indirect', 'Variable'),
    ('400', 'SJ', 'Sub-contracting Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût sous-traitance', 'Irrécupérable', 'Indirect', 'Variable'),
    ('421', 'SJ', 'Sub-contracting Overhead Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Frais généraux sous-traitance', 'Irrécupérable', 'Indirect', 'Variable'),
    ('150', 'SJ', 'DOP Purchased Material Cost', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût matériel', 'Approprié', 'Direct', 'Variable'),
    ('NS212', '', 'MO MAINTENANCE POINTEE A REPARTIR', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS220', '', 'ELECTRICITE A REPARTIR', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS229', 'CS', 'Brasquage', 'Castelsarrasin', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS221', 'SJ', 'Traitement du bain', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS222', 'SJ', 'Chantier scellement', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS223', 'SJ', 'Captation', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS224', 'SJ', 'Traitement du bain', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS226', 'SJ', 'Exploitation série', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS227', 'SJ', 'Four à chambre', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS228', 'SJ', 'FC Gazetterie', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS229', 'SJ', 'Brasquage', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS229', '', 'Eau potable & Industrielle', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS231', '', 'Air Comprimé', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS235', 'SJ', 'Preconcassage', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS236', 'SJ', 'TOUR A PATE', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS240', '', 'Point Labo', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS246', 'SJ', 'FS Atelier carbon', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS250', '', 'GAZ A REPARTIR', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS280', '', 'Bureau d''Etude', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS300', '', 'FCSM Maintenance', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS310', '', 'Commun Maintenance à répartir', NULL, NULL, NULL, NULL, NULL, NULL),
    ('NS400', 'SJ', 'FRAIS GENERAUX', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS401', 'SJ', 'AMORTISSEMENTS', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe'),
    ('NS402', 'SJ', 'IMPOTS & TAXES', 'St Jean de Maurienne', 'Rubrique éléments', 'Coût total', 'Approprié', 'Indirect', 'Fixe')
ON CONFLICT (code, site) DO UPDATE SET
    description = EXCLUDED.description, site_libelle = EXCLUDED.site_libelle,
    type_rubrique = EXCLUDED.type_rubrique, type_cout = EXCLUDED.type_cout,
    approprie = EXCLUDED.approprie, direct = EXCLUDED.direct, variable = EXCLUDED.variable;

CREATE OR REPLACE FUNCTION clean_data.proposer_rubrique_cout()
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_n integer;
BEGIN
    INSERT INTO public."TranscodificationTable"
        (category, source_system, target_system, source_value, target_value, description, created_by, is_active)
    SELECT 'COST_BUCKET', 'SAP', 'IFS', p.compte, p.rubrique,
           'Proposition automatique (' || p.regle || ') : ' || COALESCE(p.libelle, '') || ' - à valider',
           'proposition_auto', true
    FROM (
        SELECT DISTINCT ON (n.compte) n.compte, n.libelle_nature AS libelle, r.rubrique, r.regle
        FROM clean_data.centre_cout_nature n
        CROSS JOIN LATERAL (SELECT COALESCE(n.compte_pcg_fr, '') AS pcg,
                                   COALESCE(n.libelle_pcg_fr, '') || ' ' || COALESCE(n.libelle_nature, '') AS lib) x
        CROSS JOIN LATERAL (SELECT * FROM (VALUES
            -- premiere regle satisfaite : ordre du plus specifique au plus general
            (1,  x.pcg ~ '^606' AND x.lib ~* 'ELECTRICITE' AND x.lib !~* 'ENTRETIEN|RECHANGE', 'NS021', 'électricité'),
            (2,  x.pcg ~ '^60' AND x.lib ~* 'GAZ|FIOUL|FUEL|COMBUST|CARBURANT|PROPANE|GASOIL', 'NS022', 'combustibles'),
            (3,  x.pcg ~ '^6'  AND x.lib ~* 'ALUMINE',                                'ALUMI', 'alumine'),
            (4,  x.pcg ~ '^6'  AND x.lib ~* 'FLUORURE|ALF3',                          'FLUOR', 'fluorure'),
            (5,  x.pcg ~ '^6'  AND x.lib ~* '\mBRAI\M',                               'BRAI',  'brai'),
            (6,  x.pcg ~ '^6'  AND x.lib ~* '\mCOKE\M',                               'COKE',  'coke'),
            (7,  x.pcg ~ '^6'  AND x.lib ~* 'MAGNESIUM',                              'MAGNE', 'magnésium'),
            (8,  x.pcg ~ '^6'  AND x.lib ~* 'SILICIUM',                               'SILIC', 'silicium'),
            (9,  x.pcg ~ '^6'  AND x.lib ~* 'ALLIAGE',                                'ALLIA', 'alliages'),
            (10, x.pcg ~ '^6'  AND x.lib ~* 'ANODE',                                  'ANODE', 'anodes'),
            (11, x.pcg ~ '^60' AND x.lib ~* 'METAL',                                  'METAL', 'métal'),
            (12, x.pcg ~ '^615' OR (x.pcg ~ '^6' AND x.lib ~* 'MAINTENANCE|ENTRETIEN'), 'NS027', 'PCG 615 / maintenance'),
            (13, x.pcg ~ '^6(21|4[1-9])',                                             'NS023', 'PCG 621, 641-649 personnel'),
            (14, x.pcg ~ '^63',                                                       'NS402', 'PCG 63 impôts et taxes'),
            (15, x.pcg ~ '^681' AND x.lib ~* 'AMORT',                                 'NS401', 'PCG 681 amortissements'),
            (16, x.pcg ~ '^6(04|11|17)',                                              'NS025', 'PCG 604, 611, 617 prestations'),
            (17, x.pcg ~ '^60[1-8]',                                                  'NS024', 'PCG 60 fournitures'),
            (18, x.pcg ~ '^6(1[2-8]|2[2-8]|5[1-8])',                                  'NS400', 'PCG 61-62, 65 frais généraux')
        ) AS v(ordre, ok, rubrique, regle) WHERE v.ok ORDER BY v.ordre LIMIT 1) r
        ORDER BY n.compte, n.perimetre_analytique DESC   -- STJN avant AMT
    ) p
    ON CONFLICT (category, source_system, target_system, source_value) DO NOTHING;

    GET DIAGNOSTICS v_n = ROW_COUNT;
    RAISE NOTICE 'COST_BUCKET : % propositions ajoutees', v_n;
    RETURN v_n;
END;
$$;

SELECT clean_data.proposer_rubrique_cout();

COMMIT;
