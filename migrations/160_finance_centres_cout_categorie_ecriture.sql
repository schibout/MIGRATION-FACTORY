-- =====================================================
-- 160 : Finance > Centres de cout, categorie d'ecriture et sens debit / credit
--       dans le detail comptable (2026-12-21)
--
-- Demande des comptables : la categorie de l'ecriture. COSP porte l'operation CO
-- (VRGNG : COIN = ecriture venue de FI, RKU1 = report manuel de couts primaires...)
-- et l'indicateur debit / credit (BEKNZ S / H). Le detail comptable passe au grain
-- centre x nature x annee x operation x sens ; les totaux sont inchanges.
-- Pas de type ni de numero de piece : COSP est un cumul par periode (il faudrait COEP / COBK).
--
-- Idempotent. Rollback : rejouer la migration 157 apres
--   ALTER TABLE ... DROP COLUMN categorie_ecriture, sens, categorie_ecriture_libelle.
-- =====================================================

BEGIN;

ALTER TABLE clean_data.centre_cout_nature
    ADD COLUMN IF NOT EXISTS categorie_ecriture         varchar(4) NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS sens                       varchar(6) NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS categorie_ecriture_libelle text;

ALTER TABLE clean_data.centre_cout_nature DROP CONSTRAINT IF EXISTS centre_cout_nature_pkey;
TRUNCATE clean_data.centre_cout_nature;
ALTER TABLE clean_data.centre_cout_nature ADD CONSTRAINT centre_cout_nature_pkey
    PRIMARY KEY (perimetre_analytique, centre_cout, nature, annee, categorie_ecriture, sens);

CREATE OR REPLACE FUNCTION clean_data.alimenter_centre_cout_nature()
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_n integer;
BEGIN
    TRUNCATE clean_data.centre_cout_nature;

    INSERT INTO clean_data.centre_cout_nature
        (perimetre_analytique, centre_cout, nature, annee, categorie_ecriture, sens, categorie_ecriture_libelle, compte, libelle_nature, type_nature,
         type_nature_libelle, classe, compte_pcg_fr, libelle_pcg_fr,
         p01, p02, p03, p04, p05, p06, p07, p08, p09, p10, p11, p12, p13_16, total)
    WITH nature AS (   -- type de nature a la validite la plus recente
        SELECT DISTINCT ON (kokrs, kstar) kokrs, kstar, katyp
        FROM raw_data.cskb ORDER BY kokrs, kstar, datbi DESC),
    mt AS (
        SELECT c.perimetre_analytique, c.centre_cout, c.societe, p.kstar, p.gjahr::int AS annee,
               COALESCE(TRIM(p.vrgng), '') AS vrgng, COALESCE(TRIM(p.beknz), '') AS beknz, v.per,
               SUM(COALESCE(NULLIF(REPLACE(TRIM(v.val), ',', '.'), '')::numeric, 0)) AS m
        FROM raw_data.cosp p
        JOIN clean_data.centre_cout c ON 'KS' || rpad(c.perimetre_analytique, 4) || c.centre_cout = p.objnr
        CROSS JOIN LATERAL (VALUES
            (1,  p.wkg001), (2,  p.wkg002), (3,  p.wkg003), (4,  p.wkg004),
            (5,  p.wkg005), (6,  p.wkg006), (7,  p.wkg007), (8,  p.wkg008),
            (9,  p.wkg009), (10, p.wkg010), (11, p.wkg011), (12, p.wkg012),
            (13, p.wkg013), (14, p.wkg014), (15, p.wkg015), (16, p.wkg016)
        ) AS v(per, val)
        WHERE p.objnr LIKE 'KS%'
          AND p.lednr = '00'
          AND p.versn = '000'
          AND p.wrttp = '04'
        GROUP BY 1, 2, 3, 4, 5, 6, 7, 8)
    SELECT m.perimetre_analytique, m.centre_cout, m.kstar, m.annee, m.vrgng,
           CASE m.beknz WHEN 'S' THEN 'Débit' WHEN 'H' THEN 'Crédit' ELSE m.beknz END,
           CASE m.vrgng WHEN 'COIN' THEN 'Écriture de la comptabilité générale (FI)'
                        WHEN 'RKU1' THEN 'Report manuel de coûts primaires (CO)'
                        WHEN 'RKU2' THEN 'Report manuel de produits (CO)'
                        WHEN 'RKL'  THEN 'Imputation directe d''activités'
                        WHEN 'RKIU' THEN 'Répartition / ventilation périodique'
                        ELSE m.vrgng END,
           NULLIF(ltrim(m.kstar, '0'), ''),
           max(COALESCE(NULLIF(TRIM(u.ltext), ''), u.ktext)),
           max(n.katyp),
           max(CASE n.katyp
                   WHEN '01' THEN 'Coûts primaires / produits imputant les coûts'
                   WHEN '03' THEN 'Provisions (méthode du pourcentage)'
                   WHEN '04' THEN 'Provisions (méthode réel / plan)'
                   WHEN '11' THEN 'Produits'
                   WHEN '12' THEN 'Diminutions de produits'
                   WHEN '21' THEN 'Imputation interne'
                   WHEN '22' THEN 'Imputation externe'
                   WHEN '31' THEN 'Résultats d''ordres / de projets'
                   WHEN '41' THEN 'Frais généraux'
                   WHEN '42' THEN 'Répartition'
                   WHEN '43' THEN 'Imputation des activités'
                   WHEN '61' THEN 'Facturation'
                   WHEN '90' THEN 'Nature de bilan'
                   ELSE NULL END),
           CASE WHEN max(n.katyp) IN ('11', '12') THEN 'Revenu'
                WHEN max(n.katyp) IN ('01', '03', '04', '22', '90') THEN 'Dépense'
                ELSE 'Autre' END,
           max(NULLIF(ltrim(b.altkt, '0'), '')),
           max(s.txt50),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 1), 0),  COALESCE(SUM(m.m) FILTER (WHERE m.per = 2), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 3), 0),  COALESCE(SUM(m.m) FILTER (WHERE m.per = 4), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 5), 0),  COALESCE(SUM(m.m) FILTER (WHERE m.per = 6), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 7), 0),  COALESCE(SUM(m.m) FILTER (WHERE m.per = 8), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 9), 0),  COALESCE(SUM(m.m) FILTER (WHERE m.per = 10), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per = 11), 0), COALESCE(SUM(m.m) FILTER (WHERE m.per = 12), 0),
           COALESCE(SUM(m.m) FILTER (WHERE m.per >= 13), 0),
           SUM(m.m)
    FROM mt m
    LEFT JOIN nature n ON n.kokrs = m.perimetre_analytique AND n.kstar = m.kstar
    LEFT JOIN raw_data.t001 t ON t.bukrs = m.societe
    LEFT JOIN raw_data.csku u ON u.ktopl = t.ktopl AND u.spras = 'F' AND u.kstar = m.kstar
    LEFT JOIN raw_data.skb1 b ON b.bukrs = m.societe AND b.saknr = m.kstar
    LEFT JOIN raw_data.skat s ON s.ktopl = 'PCFR' AND s.spras = 'F' AND s.saknr = b.altkt
    GROUP BY m.perimetre_analytique, m.centre_cout, m.kstar, m.annee, m.vrgng, m.beknz
    HAVING bool_or(m.m <> 0);

    GET DIAGNOSTICS v_n = ROW_COUNT;
    RAISE NOTICE 'centre_cout_nature : % lignes', v_n;
    RETURN v_n;
END;
$$;

SELECT clean_data.alimenter_centre_cout_nature();

COMMIT;
