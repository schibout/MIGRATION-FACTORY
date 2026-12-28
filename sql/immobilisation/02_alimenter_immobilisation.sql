-- ============================================================================
-- clean_data.alimenter_immobilisation : immobilisations SAP au format de
-- l'extraction transmise aux metiers.
-- ============================================================================
-- Reprise fidele des deux scripts Hermes qui ont produit le fichier du
-- 18/08/2026 (/root/.hermes/exports/regenerer_immo_complet.py puis
-- /root/.hermes/rebuild_immo_statutory.py) :
--   * perimetre : societe STJN, toutes les immobilisations ANLA (sorties et
--     desactivees comprises) -> 7 725 lignes ;
--   * comptes : T095 zone 02 du plan comptable de la societe (T001) ;
--   * ANLB : une zone par immobilisation, priorite 03 > 73 > 02 > 60 > 01,
--     puis BDATU la plus recente ; duree = NDJAR*12 + NDPER mois, fin estimee
--     = AFABG + duree - 1 jour, taux = 1200 / duree ;
--   * ANLZ : periode en cours (BDATU 99991231), sinon la plus recente ;
--   * valeurs (passe « statutaire ») : zone 02, exercice p_gjahr (2027 = SAP
--     ouvert le 01/07/2026), ARRETEES A LA DERNIERE CLOTURE MENSUELLE (les
--     immobilisations sont arretees chaque fin de mois ; jusqu'au 2026-10-07
--     seule l'ouverture d'exercice etait reprise, mouvements et dotation a 0) :
--       debut   = KANSW (ouverture) ;
--       entrees = ANSWL si positif, sorties = ANSWL si negatif (ANSWL est le
--                 net des mouvements de l'annee ; ABGAN n'est pas alimente) ;
--       fin     = KANSW + ANSWL ;
--       dotation = |NAFAG+SAFAG+AAFAG+MAFAG| (comptabilisee a l'arrete) ;
--       amort. cumules = |cumul ouverture (K*AFA) + dotation (*AFAG)
--                 + part des sorties (*AFAV, *AFAL) + reintegrations (ZUS*)| ;
--       VNC     = fin - amort. cumules.
--     Controle : la cloture 2026 ainsi calculee egale l'ouverture 2027 au
--     centime (300 323 895,07 / 174 088 108,19). Tout a NULL si
--     l'immobilisation n'a pas de ligne ANLC sur cette zone et cet exercice ;
--   * date_arrete : fin du mois de la derniere periode d'amortissement
--     comptabilisee (max ANLP-PERAF de l'exercice, periode 1 = juillet) ;
--   * coupure a la date d'arrete (2026-12-28) : ANLC cumule tout ce qui est
--     saisi a l'extraction, y compris les mouvements dates apres l'arrete
--     (ex. acquisitions au 31/12 saisies en novembre). Les postes ANEP dont la
--     BZDAT depasse date_arrete sont retires des entrees/sorties, et leur part
--     des amortissements sortis (*AFAV, *AFAL) retiree des amort. cumules ;
--   * libelles : langue F, puis E, puis le reste.
-- Seul ecart volontaire : libelle_complementaire = ANLA-TXA50 (le script y
-- recopiait TXT50).
--
-- Colonnes de REPRISE IFS (migration 098, onglets Methode / Travail /
-- Conversion cpte general du classeur metier du 18/08/2026) :
--   * reprise_ifs : pas de date de sortie (ABGDT), ou sortie > date de bascule
--     (p_date_bascule, sinon etl_default_values date_bascule_ifs, sinon
--     2026-06-30). Une sortie posterieure a la bascule est reprise, sa date de
--     sortie n'est pas a envoyer a IFS (etape 2 de la Methode) ;
--   * comptes IFS : transcodification FA_ACCOUNT (SAP -> IFS) des comptes T095 ;
--   * object_group_id : FA_OBJECT_GROUP_IMMO par numero d'immobilisation
--     (exceptions fiche par fiche), sinon FA_OBJECT_GROUP par classe ;
--   * site_ifs : division 9200 -> SJ, 9000 -> CS, sans division : secteur
--     9030 Fonderie Castel -> CS sinon SJ ;
--   * element_otp / libelle_otp : ANLA-POSNR -> raw_data.prps (POSID, POST1),
--     reponse a la question « code projet des fiches » (ANLA-PROJN est vide).
--   * numero_projet_sn : PRPS-PSPHI -> PROJ-PSPID ; projet_id : project_number
--     SharePoint dont le code correspond (migration 123).
--   Les transcodifications sont resolues par valeur DISTINCTE (petites CTE),
--   jamais par ligne.
-- DELETE + INSERT (idempotent). Retour : lignes chargees. DELETE et non
-- TRUNCATE : TRUNCATE prend un verrou ACCESS EXCLUSIVE et attend la fin de
-- toute lecture en cours (export Excel, ecran...) ; avec lock_timeout = 30 s
-- sur la base, le rechargement echouait « canceling statement due to lock
-- timeout » (2026-10-06 18:42). Sur 7 700 lignes le DELETE est immediat et ne
-- bloque personne (MVCC).
-- ============================================================================

-- Date SAP 'YYYYMMDD' -> date (NULL si vide ou 00000000).
CREATE OR REPLACE FUNCTION clean_data.immo_to_date(p_txt text)
RETURNS date
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE WHEN TRIM(p_txt) ~ '^[0-9]{8}$' AND TRIM(p_txt) <> '00000000'
                THEN TO_DATE(TRIM(p_txt), 'YYYYMMDD') END;
$$;

-- Premiere version (sans parametre) : sinon l'appel sans argument est ambigu.
DROP FUNCTION IF EXISTS clean_data.alimenter_immobilisation();

DROP FUNCTION IF EXISTS clean_data.alimenter_immobilisation(text);

CREATE OR REPLACE FUNCTION clean_data.alimenter_immobilisation(
    p_gjahr        text DEFAULT '2027',
    p_date_bascule date DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
AS $$
DECLARE
    v_nb       integer;
    v_bascule  date;
    v_reprise  integer;
    v_exclues  integer;
    v_sans_cpt integer;
    v_sans_grp integer;
    v_arrete   date;
    v_arrete_txt text;
    v_ecart    numeric;
BEGIN
    -- Derniere periode d'amortissement comptabilisee ; exercice N = 01/07/N-1 -> 30/06/N
    SELECT (make_date(p_gjahr::int - 1, 7, 1)
            + make_interval(months => max(TRIM(peraf)::int)) - interval '1 day')::date
    INTO v_arrete
    FROM raw_data.anlp
    WHERE bukrs = 'STJN' AND TRIM(afaber) = '02' AND TRIM(gjahr) = p_gjahr
      AND TRIM(peraf) ~ '^[0-9]+$';
    v_arrete_txt := to_char(v_arrete, 'YYYYMMDD');

    -- ANEP doit etre extraite en meme temps qu'ANLC : sinon les mouvements
    -- posterieurs a l'arrete ne sont pas tous retires.
    SELECT COALESCE((SELECT SUM(answl) FROM raw_data.anlc
                     WHERE bukrs = 'STJN' AND TRIM(afabe) = '02' AND TRIM(gjahr) = p_gjahr), 0)
         - COALESCE((SELECT SUM(anbtr) FROM raw_data.anep
                     WHERE bukrs = 'STJN' AND TRIM(afabe) = '02' AND TRIM(gjahr) = p_gjahr), 0)
    INTO v_ecart;
    IF v_ecart <> 0 THEN
        RAISE WARNING 'ANEP et ANLC desynchronisees (ecart % sur l''exercice %) : extraire ANEP avec ANLC',
            v_ecart, p_gjahr;
    END IF;

    v_bascule := COALESCE(
        p_date_bascule,
        NULLIF(public.get_default_value('clean_data.immobilisation', 'date_bascule_ifs', 'STANDARD'), '')::date,
        DATE '2026-06-30');

    DELETE FROM clean_data.immobilisation;

    INSERT INTO clean_data.immobilisation
    WITH company AS (
        SELECT DISTINCT ON (bukrs) bukrs, ktopl FROM raw_data.t001 ORDER BY bukrs
    ), class_txt AS (
        SELECT DISTINCT ON (anlkl) anlkl,
               COALESCE(NULLIF(txt50, ''), NULLIF(txk50, ''), NULLIF(txk20, '')) AS txt
        FROM raw_data.ankt
        ORDER BY anlkl, CASE spras WHEN 'F' THEN 1 WHEN 'E' THEN 2 ELSE 9 END
    ), ktogr_txt AS (
        SELECT DISTINCT ON (ktogr) ktogr, ktgrtx FROM raw_data.t095t
        ORDER BY ktogr, CASE spras WHEN 'F' THEN 1 WHEN 'E' THEN 2 ELSE 9 END
    ), t095 AS (
        -- Comptes IFS resolus ici : une ligne par (plan, groupe de comptes), pas par fiche
        SELECT ktopl, ktogr, ktansw, ktanza, ktaufg,
               public.get_transcodification('FA_ACCOUNT', ktansw, 'SAP', 'IFS') AS ktansw_ifs,
               public.get_transcodification('FA_ACCOUNT', ktanza, 'SAP', 'IFS') AS ktanza_ifs
        FROM (
            SELECT DISTINCT ON (ktopl, ktogr) ktopl, ktogr,
                   NULLIF(LTRIM(ktansw::text, '0'), '') AS ktansw,
                   NULLIF(LTRIM(ktanza::text, '0'), '') AS ktanza,
                   NULLIF(LTRIM(ktaufg::text, '0'), '') AS ktaufg
            FROM raw_data.t095 WHERE TRIM(afabe) = '02' ORDER BY ktopl, ktogr
        ) t
    ), grp_classe AS (
        SELECT anlkl, public.get_transcodification('FA_OBJECT_GROUP', anlkl, 'SAP', 'IFS') AS grp
        FROM (SELECT DISTINCT anlkl FROM raw_data.anla WHERE bukrs = 'STJN') c
    ), grp_immo AS (
        -- Exceptions fiche par fiche : lecture directe (une jointure, pas 7 700 appels)
        SELECT source_value AS anln1, target_value AS grp
        FROM public."TranscodificationTable"
        WHERE category = 'FA_OBJECT_GROUP_IMMO' AND source_system = 'SAP'
          AND target_system = 'IFS' AND is_active
    ), otp AS (
        SELECT DISTINCT ON (p.pspnr) p.pspnr, p.posid, p.post1, j.pspid
        FROM raw_data.prps p
        LEFT JOIN raw_data.proj j ON j.pspnr = p.psphi
        ORDER BY p.pspnr
    ), sp AS (
        -- Projet IFS : code SharePoint 'SN.16044' = PSPID 'SN16044' ; doublons
        -- (3 codes) : projet non annule, puis le plus recent
        SELECT DISTINCT ON (1) upper(regexp_replace(code, '[^A-Za-z0-9]', '', 'g')) AS pspid,
               project_number
        FROM raw_data.sharepoint_projets
        WHERE COALESCE(code, '') <> '' AND COALESCE(project_number, '') <> ''
        ORDER BY 1, (global_status = 'Annulé'), project_number DESC
    ), anlc AS (
        SELECT TRIM(bukrs) AS bukrs, TRIM(anln1) AS anln1, TRIM(anln2) AS anln2,
               SUM(COALESCE(kansw, 0)) AS acq,
               SUM(COALESCE(answl, 0)) AS mvt,
               ABS(SUM(COALESCE(nafag, 0) + COALESCE(safag, 0)
                     + COALESCE(aafag, 0) + COALESCE(mafag, 0))) AS dot,
               SUM(COALESCE(knafa, 0) + COALESCE(ksafa, 0) + COALESCE(kaafa, 0) + COALESCE(kmafa, 0)
                     + COALESCE(nafag, 0) + COALESCE(safag, 0) + COALESCE(aafag, 0) + COALESCE(mafag, 0)
                     + COALESCE(nafav, 0) + COALESCE(safav, 0) + COALESCE(aafav, 0) + COALESCE(mafav, 0)
                     + COALESCE(nafal, 0) + COALESCE(safal, 0) + COALESCE(aafal, 0) + COALESCE(mafal, 0)
                     + COALESCE(zusna, 0) + COALESCE(zussa, 0) + COALESCE(zusaa, 0) + COALESCE(zusma, 0)) AS cum_signe,
               SUM(COALESCE(nafav, 0) + COALESCE(safav, 0) + COALESCE(aafav, 0) + COALESCE(mafav, 0)
                     + COALESCE(nafal, 0) + COALESCE(safal, 0) + COALESCE(aafal, 0) + COALESCE(mafal, 0)) AS amo_mvt
        FROM raw_data.anlc
        WHERE bukrs = 'STJN' AND TRIM(afabe) = '02' AND TRIM(gjahr) = p_gjahr
        GROUP BY 1, 2, 3
    ), anep AS (
        -- Mouvements saisis dans SAP mais dates apres l'arrete (BZDAT > date_arrete) :
        -- ANLC les cumule deja, ils sont retires. part_apres = part des sorties et
        -- transferts (hors 1xx) posterieure, appliquee aux amortissements sortis.
        -- ponytail: prorata exact tant qu'une fiche n'a pas de sorties des deux cotes
        -- de l'arrete ; sinon extraire ANEA (amortissements par ligne d'ANEP).
        SELECT TRIM(anln1) AS anln1, TRIM(anln2) AS anln2,
               SUM(anbtr) FILTER (WHERE bzdat > v_arrete_txt) AS mvt_apres,
               SUM(ABS(anbtr)) FILTER (WHERE TRIM(bwasl) !~ '^1' AND bzdat > v_arrete_txt)
                 / NULLIF(SUM(ABS(anbtr)) FILTER (WHERE TRIM(bwasl) !~ '^1'), 0) AS part_apres
        FROM raw_data.anep
        WHERE bukrs = 'STJN' AND TRIM(afabe) = '02' AND TRIM(gjahr) = p_gjahr
          AND v_arrete_txt IS NOT NULL
        GROUP BY 1, 2
    ), anlb AS (
        SELECT * FROM (
            SELECT b.*, ROW_NUMBER() OVER (PARTITION BY bukrs, anln1, anln2 ORDER BY
                CASE TRIM(afabe) WHEN '03' THEN 1 WHEN '73' THEN 2 WHEN '02' THEN 3
                                 WHEN '60' THEN 4 WHEN '01' THEN 5 ELSE 9 END,
                bdatu DESC NULLS LAST) AS rn
            FROM raw_data.anlb b WHERE bukrs = 'STJN'
        ) x WHERE rn = 1
    ), anlz AS (
        SELECT * FROM (
            SELECT z.*, ROW_NUMBER() OVER (PARTITION BY bukrs, anln1, anln2 ORDER BY
                CASE WHEN bdatu IN ('99991231', '9999-12-31') THEN 0 ELSE 1 END,
                bdatu DESC NULLS LAST) AS rn
            FROM raw_data.anlz z WHERE bukrs = 'STJN'
        ) x WHERE rn = 1
    ), cc AS (
        SELECT DISTINCT ON (kostl) kostl,
               COALESCE(NULLIF(ltext, ''), NULLIF(ktext, ''), NULLIF(mctxt, '')) AS txt
        FROM raw_data.cskt
        ORDER BY kostl, CASE spras WHEN 'F' THEN 1 WHEN 'E' THEN 2 ELSE 9 END, datbi DESC NULLS LAST
    ), gs AS (
        SELECT DISTINCT ON (gsber) gsber, gtext FROM raw_data.tgsbt
        ORDER BY gsber, CASE spras WHEN 'F' THEN 1 WHEN 'E' THEN 2 ELSE 9 END
    ), dep AS (
        SELECT DISTINCT ON (afasl) afasl, afatxt FROM raw_data.t090nat
        ORDER BY afasl, CASE spras WHEN 'F' THEN 1 WHEN 'E' THEN 2 ELSE 9 END
    ), base AS (
        SELECT a.bukrs, a.anln1, a.anln2, a.txt50, a.txa50, a.anlkl, a.xloev, a.sernr,
               a.land1, a.ord41, a.ord42, a.ord43, a.ord44, a.projn, a.ktogr,
               a.aktiv, a.zugdt, a.aibn1, a.aibn2, a.aibdt, a.invnr, a.herst, a.typbz,
               a.lifnr, a.menge, a.meins, a.eaufn, a.xspeb, a.abgdt, a.deakt,
               ct.txt AS famille, kt.ktgrtx, t.ktansw, t.ktanza, t.ktaufg,
               t.ktansw_ifs, t.ktanza_ifs,
               COALESCE(gi.grp, gc.grp) AS object_group_id,
               CASE WHEN z.werks = '9000' THEN 'CS' WHEN z.werks = '9200' THEN 'SJ'
                    WHEN z.gsber = '9030' THEN 'CS' ELSE 'SJ' END AS site_ifs,
               o.posid AS element_otp, o.post1 AS libelle_otp,
               o.pspid AS numero_projet_sn, LEFT(sp.project_number, 10) AS projet_id,
               clean_data.immo_to_date(a.abgdt) AS date_sortie,
               b.afabg, b.ndjar, b.ndper, b.afabe AS b_afabe, b.afasl, d.afatxt,
               COALESCE(NULLIF(b.ndjar, '')::int, 0) * 12
                 + COALESCE(NULLIF(b.ndper, '')::int, 0) AS duree,
               z.kostl, cc.txt AS kostl_txt, z.werks, z.gsber, gs.gtext, z.stort,
               c.acq, c.dot,
               c.mvt - COALESCE(e.mvt_apres, 0) AS mvt,
               ABS(c.cum_signe - c.amo_mvt * COALESCE(e.part_apres, 0)) AS cum
        FROM raw_data.anla a
        LEFT JOIN class_txt ct ON ct.anlkl = a.anlkl
        LEFT JOIN company co   ON co.bukrs = a.bukrs
        LEFT JOIN ktogr_txt kt ON kt.ktogr = a.ktogr
        LEFT JOIN t095 t       ON t.ktopl = co.ktopl AND t.ktogr = a.ktogr
        LEFT JOIN anlc c       ON c.bukrs = a.bukrs AND c.anln1 = a.anln1 AND c.anln2 = a.anln2
        LEFT JOIN anep e       ON e.anln1 = c.anln1 AND e.anln2 = c.anln2
        LEFT JOIN anlb b       ON b.bukrs = a.bukrs AND b.anln1 = a.anln1 AND b.anln2 = a.anln2
        LEFT JOIN anlz z       ON z.bukrs = a.bukrs AND z.anln1 = a.anln1 AND z.anln2 = a.anln2
        LEFT JOIN cc           ON cc.kostl = z.kostl
        LEFT JOIN gs           ON gs.gsber = z.gsber
        LEFT JOIN dep d        ON d.afasl = b.afasl
        LEFT JOIN grp_classe gc ON gc.anlkl = a.anlkl
        LEFT JOIN grp_immo gi   ON gi.anln1 = a.anln1
        LEFT JOIN otp o         ON o.pspnr = a.posnr AND COALESCE(a.posnr, '') <> ''
        LEFT JOIN sp            ON sp.pspid = o.pspid
        WHERE a.bukrs = 'STJN'
    )
    SELECT bukrs, anln1, anln2, CONCAT(bukrs, '-', anln1, '-', anln2),
           txt50, NULLIF(txa50, ''), anlkl, famille,
           xloev, sernr, land1, ord41, ord42, ord43, ord44, projn,
           ktogr, ktgrtx, ktansw, ktanza, ktaufg,
           clean_data.immo_to_date(aktiv), clean_data.immo_to_date(zugdt),
           clean_data.immo_to_date(afabg),
           CASE WHEN duree > 0 THEN (clean_data.immo_to_date(afabg)
                + (duree || ' months')::interval - interval '1 day')::date END,
           ndjar, ndper, duree, b_afabe, afasl, afatxt,
           CASE WHEN duree > 0 THEN ROUND(1200.0 / duree, 4) END,
           kostl, kostl_txt, werks, gsber, gtext, stort,
           aibn1, aibn2, clean_data.immo_to_date(aibdt),
           invnr, herst, typbz, lifnr, menge, meins, eaufn,
           '02', p_gjahr,
           acq,
           GREATEST(mvt, 0),
           LEAST(mvt, 0),
           acq + mvt,
           cum,
           acq + mvt - cum,
           dot,
           xspeb, date_sortie, clean_data.immo_to_date(deakt),
           -- reprise IFS
           (date_sortie IS NULL OR date_sortie > v_bascule),
           CASE WHEN date_sortie <= v_bascule
                THEN 'Sortie le ' || to_char(date_sortie, 'DD/MM/YYYY')
                     || ' <= bascule IFS ' || to_char(v_bascule, 'DD/MM/YYYY') END,
           ktansw_ifs, ktanza_ifs, object_group_id, site_ifs, element_otp, libelle_otp,
           v_arrete, numero_projet_sn, projet_id
    FROM base;

    GET DIAGNOSTICS v_nb = ROW_COUNT;

    IF v_nb = 0 THEN
        RAISE WARNING 'clean_data.immobilisation vide : raw_data.anla (STJN) non extraite ?';
    END IF;

    SELECT count(*) FILTER (WHERE reprise_ifs),
           count(*) FILTER (WHERE NOT reprise_ifs),
           count(*) FILTER (WHERE reprise_ifs AND compte_immobilisation IS NOT NULL AND compte_immobilisation_ifs IS NULL),
           count(*) FILTER (WHERE reprise_ifs AND object_group_id IS NULL)
    INTO v_reprise, v_exclues, v_sans_cpt, v_sans_grp
    FROM clean_data.immobilisation;
    IF v_arrete IS NULL THEN
        RAISE WARNING 'date_arrete inconnue : aucune ligne raw_data.anlp (zone 02, exercice %)', p_gjahr;
    END IF;

    RAISE NOTICE 'Immobilisations : % lignes, % a reprendre, % exclues (sortie <= %), % sans compte IFS, % sans groupe objet',
        v_nb, v_reprise, v_exclues, to_char(v_bascule, 'DD/MM/YYYY'), v_sans_cpt, v_sans_grp;

    RETURN v_nb;
END;
$$;
