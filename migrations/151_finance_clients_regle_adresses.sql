-- =====================================================
-- 151 : ecran Finance > Clients, regle des adresses (2026-12-15)
--
-- Regle donnee par Christophe (onglet « Extraction FABIEN » du fichier
-- CLIENT_ADRESSE_avec INCOTERM, extraction AS400) : l'ID 1 est toujours
-- l'adresse de facturation et de document, tous les autres ID sont des
-- adresses de livraison. Le type est deduit de l'ID, plus lu dans le fichier.
--
-- L'onglet Extraction FABIEN n'a pas de N° IFS : la ligne est rattachee au
-- client AS400 (numero non numerique) de meme mnemo (ID client AS400).
-- Le code TVA IFS n'y figure pas : pas d'ecart signale sans code TVA.
--
-- Idempotent (memes colonnes que la migration 149, CREATE OR REPLACE).
-- =====================================================

BEGIN;

CREATE OR REPLACE VIEW clean_data.v_finance_client_adresse AS
SELECT
    a.id, a.mnemo, COALESCE(a.numero_sap, c.cle) AS numero_sap,
    COALESCE(a.numero_ifs, c.numero_ifs) AS numero_ifs, c.name_1 AS client, a.id_client,
    CASE WHEN a.id_client = '1' THEN 'Adresse de facturation et de document'
         ELSE 'Adresse de livraison' END AS type_adresse,
    a.incoterm, a.code_transport,
    CASE WHEN m.numero_ifs IS NULL THEN a.nom ELSE concat_ws(' ', m.name_1, m.name_2) END AS nom,
    CASE WHEN m.numero_ifs IS NULL THEN a.adresse ELSE m.street END AS adresse,
    CASE WHEN m.numero_ifs IS NULL THEN a.adresse_suite END AS adresse_suite,
    CASE WHEN m.numero_ifs IS NULL THEN a.code_postal ELSE m.postal_code END AS code_postal,
    CASE WHEN m.numero_ifs IS NULL THEN a.ville ELSE m.city END AS ville,
    a.pays,
    CASE WHEN m.numero_ifs IS NULL THEN a.id_ville ELSE m.country END AS id_ville,
    a.siren, a.siret, a.tva, a.code_tva_ifs,
    CASE WHEN a.code_tva_ifs IS NOT NULL AND c.cle IS NOT NULL
          AND a.code_tva_ifs IS DISTINCT FROM c.code_tva_ifs THEN 'Oui' END AS ecart_tva,
    (SELECT count(*) FROM clean_data.finance_client_mail x
      WHERE x.numero_ifs = COALESCE(a.numero_ifs, c.numero_ifs) AND x.id_client = a.id_client
        AND COALESCE(x.mail_1, x.mail_2) IS NOT NULL) AS nb_mails,
    CASE WHEN m.numero_ifs IS NOT NULL THEN 'Oui' END AS corrigee,
    a.nom AS nom_origine, a.adresse AS adresse_origine, a.adresse_suite AS adresse_suite_origine,
    a.code_postal AS code_postal_origine, a.ville AS ville_origine
FROM clean_data.finance_client_adresse a
-- Client : par N° IFS si le fichier le porte, sinon client AS400 de meme mnemo
LEFT JOIN LATERAL (
    SELECT x.* FROM clean_data.finance_client x
     WHERE x.numero_ifs = a.numero_ifs
        OR (a.numero_ifs IS NULL AND x.cle !~ '^[0-9]+$' AND upper(x.mnemonique) = upper(a.mnemo))
     ORDER BY x.cle LIMIT 1) c ON TRUE
LEFT JOIN clean_data.finance_client_adresse_modif m
       ON m.numero_ifs = COALESCE(a.numero_ifs, c.numero_ifs) AND a.id_client = '1';

COMMENT ON VIEW clean_data.v_finance_client_adresse IS
'Ecran Finance > Clients : adresses (ID 1 = facturation et document, autres = livraison), rattachees par N° IFS ou mnemo AS400 ; facturation corrigee par finance_client_adresse_modif.';

COMMIT;
