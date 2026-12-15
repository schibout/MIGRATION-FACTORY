-- =====================================================
-- 149 : ecran Finance > Clients, adresses et mails (2026-12-15)
--
-- Fichiers des controleurs de gestion (docs/ecranFinanceClient/), recharges
-- par le bouton « Importer le fichier » (reconnus a leurs en-tetes) :
--   CLIENT_ADRESSE_avec INCOTERM (onglet « Travail 1 avec toutes adresse »)
--       -> clean_data.finance_client_adresse (facturation + livraison)
--   adresse_dest_mail (onglet « Travail »)  -> clean_data.finance_client_mail
--   Modification d'adresses facturation clients
--       -> clean_data.finance_client_adresse_modif
-- Lien avec clean_data.finance_client : N° IFS (numero_ifs). Le mnemo est l'ID
-- client AS400, affiche mais pas utilise comme cle (doublons dans la liste).
--
-- clean_data.v_finance_client_adresse : une correction remplace l'adresse de
-- facturation ID 1 du client (valeurs d'origine conservees en *_origine).
--
-- Idempotent. Rollback : DROP VIEW clean_data.v_finance_client_adresse ;
--   DROP TABLE clean_data.finance_client_adresse, finance_client_mail,
--   finance_client_adresse_modif;
-- =====================================================

BEGIN;

CREATE TABLE IF NOT EXISTS clean_data.finance_client_adresse (
    id            serial PRIMARY KEY,
    mnemo         text,
    numero_sap    text,
    numero_ifs    text,
    id_client     text,   -- ID de l'adresse chez le client (1, AL, GR...)
    type_adresse  text,
    incoterm      text,
    code_transport text,
    nom           text,
    adresse       text,
    adresse_suite text,
    code_postal   text,
    ville         text,
    pays          text,
    id_ville      text,
    siren         text,
    siret         text,
    tva           text,
    code_tva_ifs  text,
    importe_le    timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS finance_client_adresse_ifs_idx
    ON clean_data.finance_client_adresse (numero_ifs, id_client);

CREATE TABLE IF NOT EXISTS clean_data.finance_client_mail (
    id            serial PRIMARY KEY,
    mnemo         text,
    numero_ifs    text,
    id_client     text,
    mnemo_adresse text,
    mail_1        text,
    mail_2        text,
    importe_le    timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS finance_client_mail_ifs_idx
    ON clean_data.finance_client_mail (numero_ifs, id_client);

CREATE TABLE IF NOT EXISTS clean_data.finance_client_adresse_modif (
    numero_ifs  text PRIMARY KEY,
    name_1      text,
    name_2      text,
    street      text,
    postal_code text,
    city        text,
    country     text,
    importe_le  timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE OR REPLACE VIEW clean_data.v_finance_client_adresse AS
SELECT
    a.id, a.mnemo, a.numero_sap, a.numero_ifs, c.name_1 AS client, a.id_client, a.type_adresse,
    a.incoterm, a.code_transport,
    CASE WHEN m.numero_ifs IS NULL THEN a.nom ELSE concat_ws(' ', m.name_1, m.name_2) END AS nom,
    CASE WHEN m.numero_ifs IS NULL THEN a.adresse ELSE m.street END AS adresse,
    CASE WHEN m.numero_ifs IS NULL THEN a.adresse_suite END AS adresse_suite,
    CASE WHEN m.numero_ifs IS NULL THEN a.code_postal ELSE m.postal_code END AS code_postal,
    CASE WHEN m.numero_ifs IS NULL THEN a.ville ELSE m.city END AS ville,
    a.pays,
    CASE WHEN m.numero_ifs IS NULL THEN a.id_ville ELSE m.country END AS id_ville,
    a.siren, a.siret, a.tva, a.code_tva_ifs,
    CASE WHEN c.cle IS NOT NULL AND a.code_tva_ifs IS DISTINCT FROM c.code_tva_ifs
         THEN 'Oui' END AS ecart_tva,
    (SELECT count(*) FROM clean_data.finance_client_mail x
      WHERE x.numero_ifs = a.numero_ifs AND x.id_client = a.id_client
        AND COALESCE(x.mail_1, x.mail_2) IS NOT NULL) AS nb_mails,
    CASE WHEN m.numero_ifs IS NOT NULL THEN 'Oui' END AS corrigee,
    a.nom AS nom_origine, a.adresse AS adresse_origine, a.adresse_suite AS adresse_suite_origine,
    a.code_postal AS code_postal_origine, a.ville AS ville_origine
FROM clean_data.finance_client_adresse a
LEFT JOIN clean_data.finance_client c ON c.numero_ifs = a.numero_ifs
LEFT JOIN clean_data.finance_client_adresse_modif m
       ON m.numero_ifs = a.numero_ifs AND a.id_client = '1' AND a.type_adresse ILIKE '%factur%';

COMMENT ON VIEW clean_data.v_finance_client_adresse IS
'Ecran Finance > Clients : adresses du fichier des controleurs, facturation ID 1 remplacee par finance_client_adresse_modif.';

COMMIT;
