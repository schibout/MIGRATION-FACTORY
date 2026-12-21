-- =====================================================
-- 155 : ecran Extraction > Grosses tables (2026-12-21)
--
-- public.extraction_champs : champs SAP a extraire par table. Lue par
--   l'extracteur pyrfc_app pour TOUTE extraction de la table (standard,
--   synchronisations des ecrans, grosses tables) ; absente = liste de
--   table_config.py (ou toute la table d'apres le DDIC). Un champ non extrait
--   reste une colonne entierement NULL dans raw_data.
-- public.extraction_grosse_table : decoupage d'une table en tranches extraites
--   en parallele (une connexion SAP par tranche) : champ de decoupage et bornes
--   triees b1..bn -> tranches [< b1], [>= b1, < b2], ..., [>= bn], qui couvrent
--   toutes les valeurs (valeur blanche comprise).
-- Seeds : COSP (champs utiles aux centres de cout, tranches par exercice),
--   EKKO / EKPO / EKET (16 quantiles du n° de commande d'EKKO), EBAN (16 quantiles
--   du n° de DA), EKBE (exercice). MKPF et RSEG exclues : leur cle PostgreSQL
--   differe de la cle SAP (l'extracteur les recreerait par DROP CASCADE).
--
-- Idempotent (les seeds ne remplacent pas une configuration existante).
-- Rollback : DROP TABLE public.extraction_grosse_table, public.extraction_champs;
-- =====================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.extraction_champs (
    table_name  text PRIMARY KEY CHECK (table_name = upper(table_name)),
    champs      text[] NOT NULL CHECK (cardinality(champs) > 0),
    modifie_le  timestamp NOT NULL DEFAULT now(),
    modifie_par text
);

CREATE TABLE IF NOT EXISTS public.extraction_grosse_table (
    table_name      text PRIMARY KEY CHECK (table_name = upper(table_name)),
    champ_decoupage text NOT NULL,
    bornes          text[] NOT NULL CHECK (cardinality(bornes) > 0),
    workers         integer NOT NULL DEFAULT 4 CHECK (workers BETWEEN 1 AND 16),
    description     text,
    modifie_le      timestamp NOT NULL DEFAULT now(),
    modifie_par     text
);

INSERT INTO public.extraction_champs (table_name, champs, modifie_par)
SELECT 'COSP', ARRAY['MANDT', 'LEDNR', 'OBJNR', 'GJAHR', 'WRTTP', 'VERSN', 'KSTAR', 'HRKFT', 'VRGNG',
                     'VBUND', 'PARGB', 'BEKNZ', 'TWAER', 'PERBL', 'MEINH', 'BELTP']
              || ARRAY(SELECT 'WKG' || lpad(g::text, 3, '0') FROM generate_series(1, 16) g),
       'migration 155'
ON CONFLICT (table_name) DO NOTHING;

INSERT INTO public.extraction_grosse_table (table_name, champ_decoupage, bornes, workers, description, modifie_par)
SELECT t, 'GJAHR', ARRAY(SELECT g::text FROM generate_series(2000, 2027) g), 8, d, 'migration 155'
FROM (VALUES ('COSP', 'Cumuls CO coûts primaires (centres de coût, ordres, OTP)'),
             ('EKBE', 'Historique des commandes d''achat')) v(t, d)
ON CONFLICT (table_name) DO NOTHING;

-- Bornes = 15 quantiles des numeros deja charges (16 tranches de volume voisin).
INSERT INTO public.extraction_grosse_table (table_name, champ_decoupage, bornes, workers, description, modifie_par)
SELECT v.t, 'EBELN', q.b, 8, v.d, 'migration 155'
FROM (VALUES ('EKKO', 'En-têtes de commande d''achat'),
             ('EKPO', 'Postes de commande d''achat'),
             ('EKET', 'Échéances de commande d''achat')) v(t, d)
CROSS JOIN (SELECT percentile_disc(ARRAY(SELECT g / 16.0 FROM generate_series(1, 15) g))
                   WITHIN GROUP (ORDER BY ebeln)::text[] AS b
            FROM raw_data.ekko WHERE ebeln ~ '^[0-9]{10}$') q
WHERE q.b IS NOT NULL
ON CONFLICT (table_name) DO NOTHING;

INSERT INTO public.extraction_grosse_table (table_name, champ_decoupage, bornes, workers, description, modifie_par)
SELECT 'EBAN', 'BANFN', b, 8, 'Demandes d''achat', 'migration 155'
FROM (SELECT percentile_disc(ARRAY(SELECT g / 16.0 FROM generate_series(1, 15) g))
             WITHIN GROUP (ORDER BY banfn)::text[] AS b
      FROM raw_data.eban WHERE banfn ~ '^[0-9]{10}$') q
WHERE b IS NOT NULL
ON CONFLICT (table_name) DO NOTHING;

COMMIT;
