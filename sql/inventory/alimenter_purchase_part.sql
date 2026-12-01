CREATE OR REPLACE FUNCTION clean_data.alimenter_purchase_part()
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_count_inserted INTEGER := 0;
    v_start_time TIMESTAMP;
    v_end_time TIMESTAMP;
    v_duration INTERVAL;
BEGIN
    v_start_time := CURRENT_TIMESTAMP;
    RAISE NOTICE 'Début de l''alimentation des articles achat (PURCHASE_PART) - %', v_start_time;
    -- Vider la table cible avant insertion
    TRUNCATE TABLE clean_data.purchase_part RESTART IDENTITY;
    RAISE NOTICE 'Table purchase_part vidée';
    -- Insertion des articles achat depuis SAP : tout article du catalogue est un article d'achat
    INSERT INTO clean_data.purchase_part (
        -- Clés
        contract,
        part_no,
        -- Données de base
        description,
        eng_attribute,
        note_id,
        qc_code,
        stat_grp,
        -- Close
        close_code,
        close_code_db,
        close_tolerance,
        -- Dates
        date_cre,
        -- Inventory flag
        inventory_flag,
        inventory_flag_db,
        -- Notes & QC
        note_text,
        qc_date,
        -- Achat
        default_buy_unit_meas,
        over_delivery_tolerance,
        over_delivery,
        over_delivery_db,
        buyer_code,
        process_type,
        std_name_description,
        standard_pack_size,
        technical_coordinator_id,
        -- Taxable
        taxable,
        taxable_db,
        -- DOP pegged
        dop_pegged_po_update_flag,
        dop_pegged_po_update_flag_db,
        -- Acquisition
        acquisition_type,
        acquisition_type_db,
        -- Actions
        action_non_authorized,
        action_non_authorized_db,
        action_authorized,
        action_authorized_db,
        -- External resource
        external_resource,
        external_resource_db,
        -- Société et codes statistiques
        company,
        statistical_code,
        statistical_code_manuf,
        -- Qualité
        quality_system_level_id,
        qsl_approval_template,
        qualified_manufacturer,
        qualified_manufacturer_db,
        qmr_approval_template,
        qualified_supplier,
        qualified_supplier_db,
        qsr_approval_template,
        acquisition_origin,
        acquisition_reason_id,
        package_part_flag,
        package_part_flag_db,
        nbs_code,
        objversion,
        objid,
        std_name_id
    )
    SELECT DISTINCT
        -- CONTRACT: 9200 = SJ, 9000 = CS
        -- (2200, IBAU et article sans vue MARC Trimet : SJ, cf. LATERAL site)
        site.contract as contract,
        -- PART_NO: numero_article SAP (pas de transcodification, l'article garde son ID)
        SUBSTRING(TRIM(LTRIM(ifs.numero_article, '0')), 1, 25) as part_no,
        -- DESCRIPTION: MAKT.MAKTX (FR) sinon MARA.MATNR
        -- Libelle FR si disponible, sinon designation du referentiel, sinon le numero SAP
        -- puis celle de part_catalog (article absent de SAP : fichier ou numero)
        SUBSTRING(COALESCE(NULLIF(TRIM(makt.maktx), ''), NULLIF(TRIM(ifs.designation), ''), pc.description), 1, 200) as description,
        -- ENG_ATTRIBUTE: vide
        public.get_default_value('clean_data.purchase_part', 'eng_attribute') as eng_attribute,
        -- NOTE_ID: vide (numeric)
        public.get_default_value('clean_data.purchase_part', 'note_id')::numeric as note_id,
        -- QC_CODE: vide
        public.get_default_value('clean_data.purchase_part', 'qc_code') as qc_code,
        -- STAT_GRP (Groupe d'achat IFS) : fichier complete par la finance
        -- (Finance > Articles), a defaut la valeur par defaut de l'ecran
        COALESCE(SUBSTRING((SELECT NULLIF(TRIM(val.donnees->>'Groupe d''achat'), '')
                             FROM clean_data.article_perimetre_validation val
                            WHERE val.numero_article = SUBSTRING(TRIM(LTRIM(ifs.numero_article, '0')), 1, 25)), 1, 6),
                 public.get_default_value('clean_data.purchase_part', 'stat_grp')) as stat_grp,
        -- CLOSE_CODE: Automatic (libellé IFS de Y)
        public.get_default_value('clean_data.purchase_part', 'close_code') as close_code,
        -- CLOSE_CODE_DB: Y
        public.get_default_value('clean_data.purchase_part', 'close_code_db') as close_code_db,
        -- CLOSE_TOLERANCE: 0
        public.get_default_value('clean_data.purchase_part', 'close_tolerance')::numeric as close_tolerance,
        -- DATE_CRE: MARA.ERSDA (date création article SAP)
        CASE
            WHEN mara.ersda IS NOT NULL AND mara.ersda <> '' THEN TO_DATE(mara.ersda, 'YYYYMMDD')
            ELSE NULL
        END as date_cre,
        -- INVENTORY_FLAG / _DB (2026-12-01) : Y si l'article a une inventory part
        -- sur ce site (IBAU compris), sinon N. alimenter_inventory_part() est
        -- appelee avant (etl_modules/etl_inventory_part.py).
        CASE WHEN stock.oui THEN 'Yes' ELSE 'No' END as inventory_flag,
        CASE WHEN stock.oui THEN 'Y' ELSE 'N' END as inventory_flag_db,
        -- NOTE_TEXT: vide
        public.get_default_value('clean_data.purchase_part', 'note_text') as note_text,
        -- QC_DATE: vide
        public.get_default_value('clean_data.purchase_part', 'qc_date')::timestamp as qc_date,
        -- DEFAULT_BUY_UNIT_MEAS: MARA.BSTME sinon MEINS via transcodification
        -- UOM (SAP->IFS), repli sur '*' si l'unité SAP n'est pas transcodée.
        SUBSTRING(COALESCE(
            public.get_transcodification('UOM', NULLIF(UPPER(TRIM(COALESCE(NULLIF(mara.bstme, ''), mara.meins))), '')),
            pc.unit_code,  -- article absent de SAP : unite de part_catalog
            '*'
        ), 1, 10) as default_buy_unit_meas,
        -- OVER_DELIVERY_TOLERANCE: 0
        public.get_default_value('clean_data.purchase_part', 'over_delivery_tolerance')::numeric as over_delivery_tolerance,
        -- OVER_DELIVERY / _DB: Yes / YES
        public.get_default_value('clean_data.purchase_part', 'over_delivery') as over_delivery,
        public.get_default_value('clean_data.purchase_part', 'over_delivery_db') as over_delivery_db,
        -- BUYER_CODE: vide
        public.get_default_value('clean_data.purchase_part', 'buyer_code') as buyer_code,
        -- PROCESS_TYPE: STD
        public.get_default_value('clean_data.purchase_part', 'process_type') as process_type,
        -- STD_NAME_DESCRIPTION: vide
        public.get_default_value('clean_data.purchase_part', 'std_name_description') as std_name_description,
        -- STANDARD_PACK_SIZE: 1
        public.get_default_value('clean_data.purchase_part', 'standard_pack_size')::numeric as standard_pack_size,
        -- TECHNICAL_COORDINATOR_ID: vide
        public.get_default_value('clean_data.purchase_part', 'technical_coordinator_id') as technical_coordinator_id,
        -- TAXABLE / _DB: Yes / TRUE
        public.get_default_value('clean_data.purchase_part', 'taxable') as taxable,
        public.get_default_value('clean_data.purchase_part', 'taxable_db') as taxable_db,
        -- DOP_PEGGED_PO_UPDATE_FLAG / _DB: Planned / PLANNED
        public.get_default_value('clean_data.purchase_part', 'dop_pegged_po_update_flag') as dop_pegged_po_update_flag,
        public.get_default_value('clean_data.purchase_part', 'dop_pegged_po_update_flag_db') as dop_pegged_po_update_flag_db,
        -- ACQUISITION_TYPE / _DB: Purchase / PURCHASE
        public.get_default_value('clean_data.purchase_part', 'acquisition_type') as acquisition_type,
        public.get_default_value('clean_data.purchase_part', 'acquisition_type_db') as acquisition_type_db,
        -- ACTION_NON_AUTHORIZED / _DB: Warning / WARNING
        public.get_default_value('clean_data.purchase_part', 'action_non_authorized') as action_non_authorized,
        public.get_default_value('clean_data.purchase_part', 'action_non_authorized_db') as action_non_authorized_db,
        -- ACTION_AUTHORIZED / _DB: Warning / WARNING
        public.get_default_value('clean_data.purchase_part', 'action_authorized') as action_authorized,
        public.get_default_value('clean_data.purchase_part', 'action_authorized_db') as action_authorized_db,
        -- EXTERNAL_RESOURCE / _DB: DIEN => Yes/TRUE sinon No/FALSE
        CASE WHEN mara.mtart = 'DIEN' THEN 'Yes' ELSE 'No' END as external_resource,
        CASE WHEN mara.mtart = 'DIEN' THEN 'TRUE' ELSE 'FALSE' END as external_resource_db,
        -- COMPANY: TRIMET
        public.get_default_value('clean_data.purchase_part', 'company') as company,
        -- STATISTICAL_CODE / STATISTICAL_CODE_MANUF: vide
        public.get_default_value('clean_data.purchase_part', 'statistical_code') as statistical_code,
        public.get_default_value('clean_data.purchase_part', 'statistical_code_manuf') as statistical_code_manuf,
        -- QUALITY_SYSTEM_LEVEL_ID / QSL_APPROVAL_TEMPLATE: vide
        public.get_default_value('clean_data.purchase_part', 'quality_system_level_id') as quality_system_level_id,
        public.get_default_value('clean_data.purchase_part', 'qsl_approval_template') as qsl_approval_template,
        -- QUALIFIED_MANUFACTURER / _DB: No / FALSE
        public.get_default_value('clean_data.purchase_part', 'qualified_manufacturer') as qualified_manufacturer,
        public.get_default_value('clean_data.purchase_part', 'qualified_manufacturer_db') as qualified_manufacturer_db,
        -- QMR_APPROVAL_TEMPLATE: vide
        public.get_default_value('clean_data.purchase_part', 'qmr_approval_template') as qmr_approval_template,
        -- QUALIFIED_SUPPLIER / _DB: No / FALSE
        public.get_default_value('clean_data.purchase_part', 'qualified_supplier') as qualified_supplier,
        public.get_default_value('clean_data.purchase_part', 'qualified_supplier_db') as qualified_supplier_db,
        -- QSR_APPROVAL_TEMPLATE: vide
        public.get_default_value('clean_data.purchase_part', 'qsr_approval_template') as qsr_approval_template,
        -- ACQUISITION_ORIGIN: vide
        public.get_default_value('clean_data.purchase_part', 'acquisition_origin')::numeric as acquisition_origin,
        -- ACQUISITION_REASON_ID: vide
        public.get_default_value('clean_data.purchase_part', 'acquisition_reason_id') as acquisition_reason_id,
        -- PACKAGE_PART_FLAG / _DB: No / FALSE
        public.get_default_value('clean_data.purchase_part', 'package_part_flag') as package_part_flag,
        public.get_default_value('clean_data.purchase_part', 'package_part_flag_db') as package_part_flag_db,
        -- NBS_CODE: vide
        public.get_default_value('clean_data.purchase_part', 'nbs_code') as nbs_code,
        -- OBJVERSION: vide (généré par IFS)
        public.get_default_value('clean_data.purchase_part', 'objversion') as objversion,
        -- OBJID: vide (généré par IFS)
        public.get_default_value('clean_data.purchase_part', 'objid') as objid,
        -- STD_NAME_ID: vide
        public.get_default_value('clean_data.purchase_part', 'std_name_id') as std_name_id
    -- Tout le perimetre Finance > Articles (sql/articleSap/v_article_perimetre_sap.sql)
    FROM clean_data.v_article_perimetre_sap ifs
    -- Table de base : tout article de part_catalog a une purchase part (2026-12-01)
    INNER JOIN clean_data.part_catalog pc
        ON pc.part_no = SUBSTRING(TRIM(LTRIM(ifs.numero_article, '0')), 1, 25)
    -- LEFT JOIN : article absent de SAP ou marque pour suppression repris quand meme
    LEFT JOIN raw_data.mara mara
        ON mara.matnr::text = ifs.numero_article
        AND mara.mandt = '700'
    -- LEFT JOIN volontaire : un article sans libelle FR doit quand meme etre repris
    LEFT JOIN raw_data.makt makt
        ON mara.matnr = makt.matnr
        AND makt.mandt = '700'
        AND makt.spras = 'F'
    -- Sites Trimet dans la jointure : un article sans vue MARC sur ces sites
    -- (IBAU, absent de SAP, autre division) garde une ligne, site SJ.
    LEFT JOIN raw_data.marc marc
        ON mara.matnr = marc.matnr
        AND marc.mandt = '700'
        AND marc.werks IN ('9200', '9000', '2200')
    CROSS JOIN LATERAL (
        SELECT CASE WHEN marc.werks = '9000' THEN 'CS' ELSE 'SJ' END AS contract
    ) site
    CROSS JOIN LATERAL (
        SELECT EXISTS (SELECT 1 FROM clean_data.inventory_part ip
                        WHERE ip.part_no = pc.part_no AND ip.contract = site.contract) AS oui
    ) stock
        -- Perimetre = TOUT le catalogue (demande explicite du 2026-09-18) : chaque
        -- article de part_catalog doit exister en purchase_part sur chacun de ses
        -- sites. Plus de filtre sur le type d'approvisionnement (marc.beskz F/X
        -- ecartait ~5 200 articles a beskz vide ou 'E') ni d'exclusion des
        -- articles de vente (330 articles, qui ont desormais a la fois une
        -- sales_part et une purchase_part).
        -- 2026-12-01 : plus d'exclusion des articles marques pour suppression
        -- ni absents de SAP (tout part_catalog a une purchase part)
    ORDER BY contract, part_no;
    GET DIAGNOSTICS v_count_inserted = ROW_COUNT;
    v_end_time := CURRENT_TIMESTAMP;
    v_duration := v_end_time - v_start_time;
    RAISE NOTICE '====================================================';
    RAISE NOTICE 'Alimentation PURCHASE_PART terminée avec succès';
    RAISE NOTICE '====================================================';
    RAISE NOTICE 'Articles achat insérés: %', v_count_inserted;
    RAISE NOTICE 'Durée d''exécution: %', v_duration;
    RAISE NOTICE '====================================================';
EXCEPTION
    WHEN OTHERS THEN
        v_end_time := CURRENT_TIMESTAMP;
        v_duration := v_end_time - v_start_time;
        RAISE NOTICE '====================================================';
        RAISE NOTICE 'ERREUR lors de l''alimentation PURCHASE_PART';
        RAISE NOTICE '====================================================';
        RAISE NOTICE 'Code d''erreur: %', SQLSTATE;
        RAISE NOTICE 'Message: %', SQLERRM;
        RAISE NOTICE 'Durée avant erreur: %', v_duration;
        RAISE NOTICE '====================================================';
        RAISE;
END;
$function$
;
