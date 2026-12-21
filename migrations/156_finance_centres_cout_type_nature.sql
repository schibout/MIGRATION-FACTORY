-- =====================================================
-- 156 : Finance > Centres de cout, depenses / revenus par type de nature CSKB (2026-12-21)
--
-- La regle de la migration 154 (nature commencant par 6 = depense, 7 = revenu,
-- plan PCG) classait tout en « autres » : les natures CO de Trimet sont celles
-- du plan groupe PCOG (0080..., 0091..., CC..., NS...) et un prefixe 8 peut etre
-- un produit (115 natures de type 11 sur STJN). Classement par le type de nature
-- SAP CSKB-KATYP, validite la plus recente (raw_data.cskb, extraite le 2026-12-21) :
--   revenus  = KATYP 11 (produits) et 12 (diminutions de produits), signe inverse
--   depenses = natures primaires de couts : 01, 03, 04, 22, 90
--   autres   = natures secondaires (21, 31, 41, 42, 43...) ou absentes de CSKB
-- Objet CO = 'KS' || KOKRS sur 4 caracteres || KOSTL : le perimetre AMT ('KSAMT 20A...')
-- n'etait pas rattache en 154.
-- CSKB est ajoutee a la synchronisation SAP de l'ecran (backend/api/finance.py).
--
-- Idempotent. Rollback : rejouer la fonction de la migration 154.
-- =====================================================

BEGIN;

CREATE OR REPLACE FUNCTION clean_data.alimenter_centre_cout()
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_n integer;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM raw_data.csks LIMIT 1) THEN
        RAISE WARNING 'raw_data.csks est vide : centres de cout non recharges';
        RETURN 0;
    END IF;

    TRUNCATE clean_data.centre_cout, clean_data.centre_cout_montant;

    INSERT INTO clean_data.centre_cout
        (perimetre_analytique, centre_cout, libelle, description, societe, categorie, responsable,
         service, division, secteur, centre_profit, devise, valide_du, valide_au, actif, bloque_reel,
         centre_cout_ifs, libelle_ifs)
    SELECT c.kokrs, c.kostl, t.ktext, t.ltext, c.bukrs, c.kosar, NULLIF(TRIM(c.verak), ''),
           NULLIF(TRIM(c.abtei), ''), NULLIF(TRIM(c.werks), ''), NULLIF(TRIM(c.gsber), ''),
           NULLIF(TRIM(c.prctr), ''), c.waers,
           to_date(NULLIF(c.datab, '00000000'), 'YYYYMMDD'),
           to_date(NULLIF(c.datbi, '00000000'), 'YYYYMMDD'),
           c.datbi >= to_char(current_date, 'YYYYMMDD'),
           COALESCE(c.bkzkp, '') = 'X',
           tr.target_value, tr.description
    FROM (SELECT DISTINCT ON (kokrs, kostl) * FROM raw_data.csks
          ORDER BY kokrs, kostl, datbi DESC) c
    LEFT JOIN LATERAL (
        SELECT ktext, ltext FROM raw_data.cskt x
        WHERE x.kokrs = c.kokrs AND x.kostl = c.kostl AND x.spras = 'F'
        ORDER BY x.datbi DESC LIMIT 1) t ON true
    LEFT JOIN public."TranscodificationTable" tr
           ON tr.category = 'COST_CENTER' AND tr.is_active AND tr.source_value = c.kostl;

    INSERT INTO clean_data.centre_cout_montant
        (perimetre_analytique, centre_cout, annee, periode, depenses, revenus, autres)
    WITH nature AS (   -- type de nature a la validite la plus recente
        SELECT DISTINCT ON (kokrs, kstar) kokrs, kstar, katyp
        FROM raw_data.cskb ORDER BY kokrs, kstar, datbi DESC)
    SELECT c.perimetre_analytique, c.centre_cout, p.gjahr::int, v.per,
           COALESCE(SUM(v.mt) FILTER (WHERE v.classe = 'D'), 0),
           -COALESCE(SUM(v.mt) FILTER (WHERE v.classe = 'R'), 0),
           COALESCE(SUM(v.mt) FILTER (WHERE v.classe = 'A'), 0)
    FROM raw_data.cosp p
    JOIN clean_data.centre_cout c ON 'KS' || rpad(c.perimetre_analytique, 4) || c.centre_cout = p.objnr  -- KOKRS sur 4 car. ('KSAMT 20A...')
    CROSS JOIN LATERAL (VALUES
        (1,  p.wkg001), (2,  p.wkg002), (3,  p.wkg003), (4,  p.wkg004),
        (5,  p.wkg005), (6,  p.wkg006), (7,  p.wkg007), (8,  p.wkg008),
        (9,  p.wkg009), (10, p.wkg010), (11, p.wkg011), (12, p.wkg012),
        (13, p.wkg013), (14, p.wkg014), (15, p.wkg015), (16, p.wkg016)
    ) AS v0(per, val)
    LEFT JOIN nature n ON n.kokrs = c.perimetre_analytique AND n.kstar = p.kstar
    CROSS JOIN LATERAL (SELECT v0.per,
        COALESCE(NULLIF(REPLACE(TRIM(v0.val), ',', '.'), '')::numeric, 0) AS mt,
        CASE WHEN n.katyp IN ('11', '12') THEN 'R'
             WHEN n.katyp IN ('01', '03', '04', '22', '90') THEN 'D'
             ELSE 'A' END AS classe) v
    WHERE p.objnr LIKE 'KS%'
      AND p.lednr = '00'
      AND p.versn = '000'
      AND p.wrttp = '04'
    GROUP BY c.perimetre_analytique, c.centre_cout, p.gjahr, v.per
    HAVING bool_or(v.mt <> 0);

    SELECT count(*) INTO v_n FROM clean_data.centre_cout;
    RAISE NOTICE 'centre_cout : % centres', v_n;
    RETURN v_n;
END;
$$;

COMMIT;
