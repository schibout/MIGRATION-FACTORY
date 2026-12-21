-- =====================================================
-- 154 : ecran Finance > Centres de cout (2026-12-21)
--
-- Centres de cout SAP (CSKS / CSKT), centre de cout IFS correspondant
-- (public."TranscodificationTable", categorie COST_CENTER) et montants reels
-- par annee / periode depuis les cumuls CO primaires (COSP).
--   clean_data.centre_cout          une ligne par centre (validite la plus recente)
--   clean_data.centre_cout_montant  une ligne par centre / annee / periode
--   clean_data.alimenter_centre_cout()  recharge les deux tables (bouton
--     Calculer de l'ecran ; Synchroniser SAP re-extrait CSKS, CSKT, COSP avant)
-- Regles COSP : objets KS (centres de cout), ledger 00, version 000, reel
-- (WRTTP 04), montants en devise du perimetre analytique (WKG001..016).
--   depenses = natures commencant par 6 (PCG), revenus = natures 7 (signe
--   inverse : un produit est credite, donc negatif dans SAP), autres = le reste.
-- ponytail: classement par 1er chiffre de la nature, a remplacer par CSKA /
--   CSKB (type de nature) si la finance le demande ; ni l'une ni l'autre n'est
--   extraite aujourd'hui.
--
-- Idempotent. Rollback : DROP FUNCTION clean_data.alimenter_centre_cout();
--   DROP TABLE clean_data.centre_cout_montant, clean_data.centre_cout;
-- =====================================================

BEGIN;

CREATE TABLE IF NOT EXISTS clean_data.centre_cout (
    perimetre_analytique text NOT NULL,      -- CSKS-KOKRS
    centre_cout          text NOT NULL,      -- CSKS-KOSTL
    libelle              text,               -- CSKT-KTEXT
    description          text,               -- CSKT-LTEXT
    societe              text,               -- CSKS-BUKRS
    categorie            text,               -- CSKS-KOSAR
    responsable          text,               -- CSKS-VERAK
    service              text,               -- CSKS-ABTEI
    division             text,               -- CSKS-WERKS
    secteur              text,               -- CSKS-GSBER
    centre_profit        text,               -- CSKS-PRCTR
    devise               text,               -- CSKS-WAERS
    valide_du            date,               -- CSKS-DATAB
    valide_au            date,               -- CSKS-DATBI
    actif                boolean,            -- valide_au >= date du calcul
    bloque_reel          boolean,            -- CSKS-BKZKP = X (blocage couts primaires reels)
    centre_cout_ifs      text,               -- transco COST_CENTER
    libelle_ifs          text,               -- description de la transco
    calcule_le           timestamp NOT NULL DEFAULT now(),
    PRIMARY KEY (perimetre_analytique, centre_cout)
);

CREATE TABLE IF NOT EXISTS clean_data.centre_cout_montant (
    perimetre_analytique text    NOT NULL,
    centre_cout          text    NOT NULL,
    annee                integer NOT NULL,
    periode              integer NOT NULL,   -- 1..12, 13..16 = periodes speciales
    depenses             numeric NOT NULL DEFAULT 0,
    revenus              numeric NOT NULL DEFAULT 0,
    autres               numeric NOT NULL DEFAULT 0,
    PRIMARY KEY (perimetre_analytique, centre_cout, annee, periode)
);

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
    SELECT c.perimetre_analytique, c.centre_cout, p.gjahr::int, v.per,
           COALESCE(SUM(v.mt) FILTER (WHERE v.classe = '6'), 0),
           -COALESCE(SUM(v.mt) FILTER (WHERE v.classe = '7'), 0),
           COALESCE(SUM(v.mt) FILTER (WHERE v.classe NOT IN ('6', '7')), 0)
    FROM raw_data.cosp p
    JOIN clean_data.centre_cout c ON 'KS' || c.perimetre_analytique || c.centre_cout = p.objnr
    CROSS JOIN LATERAL (VALUES
        (1,  p.wkg001), (2,  p.wkg002), (3,  p.wkg003), (4,  p.wkg004),
        (5,  p.wkg005), (6,  p.wkg006), (7,  p.wkg007), (8,  p.wkg008),
        (9,  p.wkg009), (10, p.wkg010), (11, p.wkg011), (12, p.wkg012),
        (13, p.wkg013), (14, p.wkg014), (15, p.wkg015), (16, p.wkg016)
    ) AS v0(per, val)
    CROSS JOIN LATERAL (SELECT v0.per,
        COALESCE(NULLIF(REPLACE(TRIM(v0.val), ',', '.'), '')::numeric, 0) AS mt,
        left(ltrim(p.kstar, '0'), 1) AS classe) v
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
