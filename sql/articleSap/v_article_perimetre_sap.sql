-- Articles envoyes vers IFS (part_catalog, inventory_part, purchase_part,
-- purchase_part_supplier) : TOUT le perimetre Finance > Articles, structure de
-- maintenance comprise (sources MAINTENANCE_*).
-- Regle du 2026-12-01 (remplace celle du 2026-11-27) : les articles de la
-- structure doivent exister dans part_catalog et purchase_part, sinon IFS rejette
-- les postes techniques et equipements. Plus d'exclusion des articles absents de
-- SAP ni des articles marques pour suppression ; chaque chargement garde ses
-- propres conditions SAP (inventory_part exige mara, par exemple).
-- Remplace clean_data.ifs_article_maitre comme base des chargements sql/inventory/ :
-- memes colonnes numero_article (MATNR SAP, zeros de tete compris) et designation
-- (vide : les chargements lisent makt, puis le numero).
CREATE OR REPLACE VIEW clean_data.v_article_perimetre_sap AS
SELECT (CASE WHEN p.numero_article ~ '^[0-9]+$'
             THEN LPAD(p.numero_article, 18, '0')
             ELSE p.numero_article END)::text AS numero_article,
       NULL::varchar      AS designation,
       p.numero_article   AS part_no
  FROM clean_data.article_perimetre p;

COMMENT ON VIEW clean_data.v_article_perimetre_sap IS
'Tout le perimetre Finance > Articles (structure comprise, meme absent de SAP ou marque pour suppression) : base de part_catalog et des tables filles. Regles dans sql/articleSap/v_article_perimetre_sap.sql.';
