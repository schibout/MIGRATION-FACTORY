-- =====================================================
-- 157 : Finance > Centres de cout, detail comptable par compte (nature) (2026-12-21)
--
-- Demande des comptables : compte comptable et nature pour chaque montant.
-- clean_data.centre_cout_nature = une ligne par centre de cout x nature CO x annee,
-- montants COSP par periode (P01..P12, P13-16 = periodes speciales de cloture) et total.
--   - compte      = nature CO (KSTAR) sans les zeros de tete ; pour les natures
--                   primaires c'est le compte general du plan PCOG (meme numero) ;
--   - libelle     = CSKU (plan de comptes de la societe du centre, T001-KTOPL, langue F) ;
--   - type        = CSKB-KATYP (validite la plus recente) et son libelle ;
--   - classe      = meme regle que la migration 156 (Depense / Revenu / Autre) ;
--   - compte PCG France = SKB1-ALTKT (compte alternatif de la societe), libelle SKAT
--                   plan PCFR ; vides tant que SKB1 / SKAT ne sont pas extraites.
-- Montants au signe SAP : debit positif, credit negatif (pas d'inversion des produits).
-- Memes filtres que centre_cout_montant : ledger 00, version 000, valeur 04 (reel).
--
-- Idempotent. Rollback : DROP FUNCTION clean_data.alimenter_centre_cout_nature();
--                        DROP TABLE clean_data.centre_cout_nature;
-- =====================================================

BEGIN;

CREATE TABLE IF NOT EXISTS clean_data.centre_cout_nature (
    perimetre_analytique varchar(4)  NOT NULL,
    centre_cout          varchar(10) NOT NULL,
    nature               varchar(10) NOT NULL,
    annee                integer     NOT NULL,
    compte               varchar(10),
    libelle_nature       text,
    type_nature          varchar(2),
    type_nature_libelle  text,
    classe               varchar(10) NOT NULL,
    compte_pcg_fr        varchar(10),
    libelle_pcg_fr       text,
    p01 numeric(18, 2) NOT NULL DEFAULT 0, p02 numeric(18, 2) NOT NULL DEFAULT 0,
    p03 numeric(18, 2) NOT NULL DEFAULT 0, p04 numeric(18, 2) NOT NULL DEFAULT 0,
    p05 numeric(18, 2) NOT NULL DEFAULT 0, p06 numeric(18, 2) NOT NULL DEFAULT 0,
    p07 numeric(18, 2) NOT NULL DEFAULT 0, p08 numeric(18, 2) NOT NULL DEFAULT 0,
    p09 numeric(18, 2) NOT NULL DEFAULT 0, p10 numeric(18, 2) NOT NULL DEFAULT 0,
    p11 numeric(18, 2) NOT NULL DEFAULT 0, p12 numeric(18, 2) NOT NULL DEFAULT 0,
    p13_16 numeric(18, 2) NOT NULL DEFAULT 0,
    total  numeric(18, 2) NOT NULL DEFAULT 0,
    PRIMARY KEY (perimetre_analytique, centre_cout, nature, annee)
);

CREATE OR REPLACE FUNCTION clean_data.alimenter_centre_cout_nature()
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_n integer;
BEGIN
    TRUNCATE clean_data.centre_cout_nature;

    INSERT INTO clean_data.centre_cout_nature
        (perimetre_analytique, centre_cout, nature, annee, compte, libelle_nature, type_nature,
         type_nature_libelle, classe, compte_pcg_fr, libelle_pcg_fr,
         p01, p02, p03, p04, p05, p06, p07, p08, p09, p10, p11, p12, p13_16, total)
    WITH nature AS (   -- type de nature a la validite la plus recente
        SELECT DISTINCT ON (kokrs, kstar) kokrs, kstar, katyp
        FROM raw_data.cskb ORDER BY kokrs, kstar, datbi DESC),
    mt AS (
        SELECT c.perimetre_analytique, c.centre_cout, c.societe, p.kstar, p.gjahr::int AS annee, v.per,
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
        GROUP BY 1, 2, 3, 4, 5, 6)
    SELECT m.perimetre_analytique, m.centre_cout, m.kstar, m.annee,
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
    GROUP BY m.perimetre_analytique, m.centre_cout, m.kstar, m.annee
    HAVING bool_or(m.m <> 0);

    GET DIAGNOSTICS v_n = ROW_COUNT;
    RAISE NOTICE 'centre_cout_nature : % lignes', v_n;
    RETURN v_n;
END;
$$;

COMMIT;
