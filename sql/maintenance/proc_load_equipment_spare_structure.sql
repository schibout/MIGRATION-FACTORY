-- =============================================================
-- Procédure stockée : clean_data.load_equipment_spare_structure
-- Objectif  : Alimenter la structure kit -> composants depuis la
--             NOMENCLATURE MATIÈRE PRÉPARÉE DANS L'ÉCRAN IH02
--             (clean_data.maintenance_object : BOM_ITEM actif sous un
--             ARTICLE, article composant via ref_object_id).
-- Mode FULL : TRUNCATE + INSERT complet
-- Mode DELTA: suppression + réinjection d'un sous-arbre (ou tous)
--
-- SOURCE (2026-09-18) : maintenance_object et NON raw_data (mast/stko/stpo).
--   Jusque-là cette procédure repartait de SAP brut : les ajouts,
--   suppressions et déplacements faits dans IH02 sur la nomenclature d'un
--   article (routes /article-bom-component, /move-bom-item) n'atteignaient
--   jamais l'export IFS, contrairement aux deux autres étapes du module
--   (equipment_functional, equipment_object_spare) déjà basées sur IH02.
--   Conséquence assumée : le contrat est hérité de la RACINE
--   (equipment_object_spare.contract, mono-site 'SJ') sur tout le sous-arbre ;
--   les lignes 'CS' issues des nomenclatures de la division 2200 (312 lignes
--   au 18/09, invisibles dans IH02 qui charge une seule nomenclature par
--   article, division 9200 en priorité) ne sont plus produites.
--   Un composant DÉSACTIVÉ à l'écran (is_active = false) ne sort plus.
--
-- RÈGLE MÉTIER (2026-11-17) : equipment_object_spare s'arrête aux articles
--   PARENTS rattachés à un poste technique ou un équipement ; cette table
--   porte la structure de ces parents avec leurs enfants (kit -> composants).
--
-- RÈGLE MÉTIER (2026-11-20) : pièces détachées DÉCONNECTÉES = TOUTES les
--   nomenclatures d'articles de la structure IH02, sans exception (plus de
--   restriction aux pièces parents rattachées ni à la catégorie 'L').
--   Seuls les parents restent connectés (equipment_object_spare, inchangé).
--
-- PÉRIMÈTRE (Finance > Articles, clean_data.article_perimetre) :
--   Racines = kits qui ne sont composant d'aucun autre kit ; on explose leur
--   nomenclature de façon RÉCURSIVE pour calculer le niveau (parents d'abord).
--   Une ligne exige un kit ET un composant (colonnes NOT NULL) : un article
--   sans nomenclature ni parent ne sort pas. Parent et composant doivent être
--   dans le périmètre, donc dans part_catalog.
--   2026-11-27 : filtre sur clean_data.v_article_perimetre_sap (présents dans SAP,
--   non marqués pour suppression), base de part_catalog : sans cela 35 kits ou
--   composants hors catalogue étaient exportés.
--
-- Toutes catégories de poste (L, N, X...), comme equipment_object_spare.
--   Un même composant à plusieurs positions d'une
--   nomenclature donne 1 seule ligne, quantités SOMMÉES.
--
-- Hiérarchie : le spare_seq est ordonné par niveau = profondeur MAXIMALE
--   (un kit peut être à la fois racine et composant d'un autre) -> les PARENTS
--   sont insérés AVANT les composants.
-- =============================================================

-- ─────────────────────────────────────────────────────────────
-- 1. PROCÉDURE PRINCIPALE
-- ─────────────────────────────────────────────────────────────

CREATE OR REPLACE PROCEDURE clean_data.load_equipment_spare_structure(
    p_mode        VARCHAR DEFAULT 'FULL',    -- 'FULL' | 'DELTA'
    p_spare_id    VARCHAR DEFAULT NULL       -- DELTA : recharger un sous-arbre précis
                                             --         (racine B = spare_id) ; NULL = tous
)
LANGUAGE plpgsql
AS $$
DECLARE
    -- Compteurs
    v_nb_inserted   BIGINT  := 0;
    v_nb_updated    BIGINT  := 0;
    v_nb_deleted    BIGINT  := 0;
    v_nb_rejected   BIGINT  := 0;
    v_nb_src        BIGINT  := 0;

    -- Exécution
    v_start_ts      TIMESTAMP := CLOCK_TIMESTAMP();
    v_log_id        BIGINT;
    v_err_msg       TEXT;
    v_proc          CONSTANT VARCHAR := 'load_equipment_spare_structure';

BEGIN

    -- ── Validation paramètre ─────────────────────────────────
    IF p_mode NOT IN ('FULL', 'DELTA') THEN
        RAISE EXCEPTION 'Paramètre p_mode invalide : %. Valeurs acceptées : FULL, DELTA', p_mode;
    END IF;

    -- ── Ouverture du log ─────────────────────────────────────
    INSERT INTO clean_data.etl_log (procedure_name, mode, status)
    VALUES (v_proc, p_mode, 'RUNNING')
    RETURNING id INTO v_log_id;

    RAISE NOTICE '[%] ══ Début % (mode=%, spare_id=%)',
        TO_CHAR(v_start_ts, 'HH24:MI:SS'), v_proc, p_mode,
        COALESCE(p_spare_id, 'TOUS');


    -- ═══════════════════════════════════════════════════════════
    -- MODE FULL — Rechargement complet
    -- ═══════════════════════════════════════════════════════════
    IF p_mode = 'FULL' THEN

        RAISE NOTICE '[%] Truncate de la table cible…',
            TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS');

        TRUNCATE TABLE clean_data.equipment_spare_structure;

        -- ── Insertion complète ────────────────────────────────
        WITH RECURSIVE
        -- Arêtes kit -> composant = nomenclature matière de l'écran IH02
        -- (code = matnr sans zéros de tête, comme spare_id)
        all_edges AS (
            SELECT
                a.code                                         AS parent_id,
                c.code                                         AS child_id,
                ROUND(SUM(b.quantity), 0)                      AS qty
            FROM clean_data.maintenance_object b
            JOIN clean_data.maintenance_object a
              ON a.id = b.parent_id AND a.object_type = 'ARTICLE' AND a.is_active
            JOIN clean_data.maintenance_object c
              ON c.id = b.ref_object_id AND c.object_type = 'ARTICLE'
            WHERE b.object_type = 'BOM_ITEM'
              AND b.is_active
              AND b.quantity IS NOT NULL
              AND a.code IN (SELECT part_no FROM clean_data.v_article_perimetre_sap)
              AND c.code IN (SELECT part_no FROM clean_data.v_article_perimetre_sap)
            GROUP BY a.code, c.code
        ),
        edges AS (SELECT * FROM all_edges),
        -- Racines = kits qui ne sont composant d'aucun autre kit (mono-site SJ)
        roots AS (
            SELECT DISTINCT e.parent_id AS matnr, 'SJ' AS contract FROM edges e
            WHERE NOT EXISTS (SELECT 1 FROM edges x WHERE x.child_id = e.parent_id)
        ),
        -- Descente récursive depuis les racines B (parents avant composants),
        -- le contrat de la racine suit tout le sous-arbre
        hier AS (
            SELECT r.matnr AS matnr, r.contract, 1 AS lvl, ARRAY[r.matnr] AS path
            FROM roots r
            UNION ALL
            SELECT e.child_id, h.contract, h.lvl + 1, h.path || e.child_id
            FROM hier h
            JOIN edges e ON e.parent_id = h.matnr
            WHERE e.child_id <> ALL (h.path)   -- anti-cycle
              AND h.lvl < 50                    -- garde-fou de profondeur
        ),
        kit_level AS (
            SELECT matnr, contract, MAX(lvl) AS lvl FROM hier GROUP BY matnr, contract
        ),
        source AS (
            SELECT
                ROW_NUMBER() OVER (
                    ORDER BY COALESCE(kl.lvl, 1), e.parent_id, e.child_id
                )                                                   AS spare_seq,
                'SJ'                                                AS spare_contract,
                e.parent_id                                         AS spare_id,
                e.child_id                                          AS component_spare_id,
                'SJ'                                                AS component_spare_contract,
                e.qty                                               AS qty
            FROM edges e
            -- TOUTES les arêtes sortent ; un kit pris uniquement dans un cycle
            -- n'est atteint par aucune racine -> niveau 1.
            -- ponytail: ordre parent/enfant non garanti sous un cycle (cas pathologique)
            LEFT JOIN kit_level kl ON kl.matnr = e.parent_id
        )
        INSERT INTO clean_data.equipment_spare_structure (
            spare_seq,
            spare_contract,
            spare_id,
            component_spare_id,
            component_spare_contract,
            qty,
            part_ownership_db,
            created_at,
            updated_at
        )
        SELECT
            src.spare_seq,
            src.spare_contract,
            src.spare_id,
            src.component_spare_id,
            src.component_spare_contract,
            src.qty,
            'COMPANY OWNED',
            CURRENT_TIMESTAMP,
            CURRENT_TIMESTAMP
        FROM source src
        WHERE src.qty IS NOT NULL       -- Exclure les quantités non convertibles
          AND src.qty > 0;             -- Exclure les quantités nulles ou négatives

        GET DIAGNOSTICS v_nb_inserted = ROW_COUNT;
        v_nb_src := v_nb_inserted;   -- pas de rejet métier ici (on insère tout l'arbre)

        RAISE NOTICE '[%] FULL terminé — insérés: %',
            TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS'), v_nb_inserted;


    -- ═══════════════════════════════════════════════════════════
    -- MODE DELTA — Rechargement ciblé (sous-arbre d'une racine B)
    -- ═══════════════════════════════════════════════════════════
    ELSIF p_mode = 'DELTA' THEN

        -- Supprimer le sous-arbre existant concerné
        IF p_spare_id IS NULL THEN
            DELETE FROM clean_data.equipment_spare_structure;
        ELSE
            WITH RECURSIVE edges AS (
                SELECT a.code AS parent_id, c.code AS child_id
                FROM clean_data.maintenance_object b
                JOIN clean_data.maintenance_object a
                  ON a.id = b.parent_id AND a.object_type = 'ARTICLE'
                JOIN clean_data.maintenance_object c
                  ON c.id = b.ref_object_id AND c.object_type = 'ARTICLE'
                WHERE b.object_type = 'BOM_ITEM'
                -- is_active non filtré ici : on supprime aussi ce qui a été
                -- désactivé à l'écran depuis le dernier chargement
            ),
            subtree AS (
                SELECT p_spare_id::text AS matnr, ARRAY[p_spare_id::text] AS path
                UNION ALL
                SELECT e.child_id, s.path || e.child_id
                FROM subtree s
                JOIN edges e ON e.parent_id = s.matnr
                WHERE e.child_id <> ALL (s.path)
                  AND array_length(s.path, 1) < 50
            )
            DELETE FROM clean_data.equipment_spare_structure
            WHERE spare_id IN (SELECT matnr FROM subtree);
        END IF;

        GET DIAGNOSTICS v_nb_deleted = ROW_COUNT;

        RAISE NOTICE '[%] Lignes supprimées avant réinjection : %',
            TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS'), v_nb_deleted;

        -- Réinjection (racines filtrées par p_spare_id), seq à partir du MAX
        WITH RECURSIVE
        max_seq AS (
            SELECT COALESCE(MAX(spare_seq), 0) AS last_seq
            FROM clean_data.equipment_spare_structure
        ),
        all_edges AS (
            SELECT
                a.code                                         AS parent_id,
                c.code                                         AS child_id,
                ROUND(SUM(b.quantity), 0)                      AS qty
            FROM clean_data.maintenance_object b
            JOIN clean_data.maintenance_object a
              ON a.id = b.parent_id AND a.object_type = 'ARTICLE' AND a.is_active
            JOIN clean_data.maintenance_object c
              ON c.id = b.ref_object_id AND c.object_type = 'ARTICLE'
            WHERE b.object_type = 'BOM_ITEM'
              AND b.is_active
              AND b.quantity IS NOT NULL
              AND a.code IN (SELECT part_no FROM clean_data.v_article_perimetre_sap)
              AND c.code IN (SELECT part_no FROM clean_data.v_article_perimetre_sap)
            GROUP BY a.code, c.code
        ),
        edges AS (SELECT * FROM all_edges),
        -- Racines : kits sommets (tous) ou le kit demandé (mono-site SJ)
        roots AS (
            SELECT DISTINCT e.parent_id AS matnr, 'SJ' AS contract FROM edges e
            WHERE CASE WHEN p_spare_id IS NULL
                       THEN NOT EXISTS (SELECT 1 FROM edges x WHERE x.child_id = e.parent_id)
                       ELSE e.parent_id = p_spare_id END
        ),
        hier AS (
            SELECT r.matnr AS matnr, r.contract, 1 AS lvl, ARRAY[r.matnr] AS path
            FROM roots r
            UNION ALL
            SELECT e.child_id, h.contract, h.lvl + 1, h.path || e.child_id
            FROM hier h
            JOIN edges e ON e.parent_id = h.matnr
            WHERE e.child_id <> ALL (h.path)
              AND h.lvl < 50
        ),
        kit_level AS (
            SELECT matnr, contract, MAX(lvl) AS lvl FROM hier GROUP BY matnr, contract
        ),
        source AS (
            SELECT
                (SELECT last_seq FROM max_seq)
                + ROW_NUMBER() OVER (
                    ORDER BY COALESCE(kl.lvl, 1), e.parent_id, e.child_id
                )                                                   AS spare_seq,
                'SJ'                                                AS spare_contract,
                e.parent_id                                         AS spare_id,
                e.child_id                                          AS component_spare_id,
                'SJ'                                                AS component_spare_contract,
                e.qty                                               AS qty
            FROM edges e
            LEFT JOIN kit_level kl ON kl.matnr = e.parent_id
            -- DELTA ciblé : seul le sous-arbre du kit demandé
            WHERE kl.matnr IS NOT NULL OR p_spare_id IS NULL
        )
        INSERT INTO clean_data.equipment_spare_structure (
            spare_seq,
            spare_contract,
            spare_id,
            component_spare_id,
            component_spare_contract,
            qty,
            part_ownership_db,
            created_at,
            updated_at
        )
        SELECT
            src.spare_seq,
            src.spare_contract,
            src.spare_id,
            src.component_spare_id,
            src.component_spare_contract,
            src.qty,
            'COMPANY OWNED',
            CURRENT_TIMESTAMP,
            CURRENT_TIMESTAMP
        FROM source src
        WHERE src.qty IS NOT NULL AND src.qty > 0;

        GET DIAGNOSTICS v_nb_inserted = ROW_COUNT;

        RAISE NOTICE '[%] DELTA terminé — supprimés: %, insérés: %',
            TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS'),
            v_nb_deleted, v_nb_inserted;
    END IF;


    -- ── Fermeture du log (SUCCESS) ────────────────────────────
    UPDATE clean_data.etl_log
    SET end_ts      = CLOCK_TIMESTAMP(),
        status      = CASE WHEN v_nb_rejected > 0 THEN 'WARNING' ELSE 'SUCCESS' END,
        nb_inserted = v_nb_inserted,
        nb_updated  = v_nb_updated,
        nb_deleted  = v_nb_deleted,
        nb_rejected = v_nb_rejected,
        message     = FORMAT(
            'Durée : %s s | src: %s | insérés: %s | supprimés: %s | rejetés: %s',
            EXTRACT(EPOCH FROM (CLOCK_TIMESTAMP() - v_start_ts))::INTEGER,
            v_nb_src, v_nb_inserted, v_nb_deleted, v_nb_rejected
        )
    WHERE id = v_log_id;

    RAISE NOTICE '[%] ══ Fin % — statut: % — durée: %s s',
        TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS'), v_proc,
        CASE WHEN v_nb_rejected > 0 THEN 'WARNING' ELSE 'SUCCESS' END,
        EXTRACT(EPOCH FROM (CLOCK_TIMESTAMP() - v_start_ts))::INTEGER;


-- ── Gestion des erreurs ───────────────────────────────────────
EXCEPTION WHEN OTHERS THEN

    GET STACKED DIAGNOSTICS v_err_msg = MESSAGE_TEXT;

    UPDATE clean_data.etl_log
    SET end_ts  = CLOCK_TIMESTAMP(),
        status  = 'ERROR',
        message = v_err_msg
    WHERE id = v_log_id;

    RAISE EXCEPTION '[%] ERREUR dans % : %',
        TO_CHAR(CLOCK_TIMESTAMP(), 'HH24:MI:SS'), v_proc, v_err_msg;

END;
$$;

COMMENT ON PROCEDURE clean_data.load_equipment_spare_structure IS
    'Charge la structure kit -> composants (equipment_spare_structure) depuis
     la nomenclature matière préparée dans IH02 (maintenance_object).
     Pièces détachées DÉCONNECTÉES : toutes les nomenclatures d''articles de IH02,
     toutes catégories (règle du 2026-11-20).
     PÉRIMÈTRE : articles envoyés à IFS (v_article_perimetre_sap = base de part_catalog) pour le kit et le composant.
     Explosion RÉCURSIVE depuis les kits sommets (parents avant composants).
     FULL  : Truncate + rechargement complet.
     DELTA : Suppression + réinjection du sous-arbre d''une racine (p_spare_id)
             ou de tout si p_spare_id est NULL.
';


-- =============================================================
-- EXEMPLES D'APPEL
-- =============================================================

-- Rechargement complet :
-- CALL clean_data.load_equipment_spare_structure('FULL');

-- Rechargement delta de tout :
-- CALL clean_data.load_equipment_spare_structure('DELTA');

-- Rechargement delta d'un sous-arbre précis (racine B) :
-- CALL clean_data.load_equipment_spare_structure('DELTA', '609515');

-- Consulter le journal d'exécution :
-- SELECT * FROM clean_data.etl_log
-- WHERE procedure_name = 'load_equipment_spare_structure'
-- ORDER BY start_ts DESC
-- LIMIT 20;
