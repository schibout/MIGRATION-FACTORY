-- =====================================================
-- 152 : ecran Finance > Clients, controles (2026-12-15)
--
-- clean_data.v_finance_client_controle : une ligne par incoherence dans les
-- fichiers des controleurs (clients, TVA, termes, adresses, mails, corrections)
-- et entre ces fichiers et SAP. Calcule a la lecture (bouton « Contrôler »).
-- gravite : Erreur (bloquant pour la reprise IFS), Alerte (a verifier), Info.
--
-- Idempotent. Rollback : DROP VIEW clean_data.v_finance_client_controle ;
--   DROP FUNCTION clean_data.finance_norm(text);
-- =====================================================

BEGIN;

-- Comparaison de textes sans casse, espaces ni ponctuation
CREATE OR REPLACE FUNCTION clean_data.finance_norm(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT NULLIF(regexp_replace(upper(COALESCE(t, '')), '[^A-Z0-9]', '', 'g'), '')
$$;

CREATE OR REPLACE VIEW clean_data.v_finance_client_controle AS
WITH c AS (SELECT * FROM clean_data.v_finance_client),
     a AS (SELECT * FROM clean_data.v_finance_client_adresse),
     m AS (SELECT * FROM clean_data.finance_client_mail),
     codes_tva AS (SELECT DISTINCT code_ifs FROM clean_data.finance_code_tva WHERE code_ifs IS NOT NULL),
     termes AS (SELECT DISTINCT code FROM clean_data.finance_terme_reglement
                 WHERE usage IS DISTINCT FROM 'Mode de calcul')
SELECT * FROM (
    -- ---------------------------------------------------------------- Clients
    SELECT 'Erreur' AS gravite, 'Client' AS categorie, 'Client sans N° IFS' AS controle,
           c.numero_ifs, c.cle, c.name_1 AS client, NULL::text AS element,
           'Source ' || c.source AS detail
      FROM c WHERE c.numero_ifs IS NULL
    UNION ALL
    SELECT 'Erreur', 'Client', 'N° IFS attribué à plusieurs clients', c.numero_ifs, c.cle, c.name_1, NULL,
           'Aussi : ' || (SELECT string_agg(x.cle || ' ' || COALESCE(x.name_1, ''), ', ')
                            FROM c x WHERE x.numero_ifs = c.numero_ifs AND x.cle <> c.cle)
      FROM c WHERE c.numero_ifs IN (SELECT numero_ifs FROM c GROUP BY 1 HAVING count(*) > 1)
    UNION ALL
    SELECT 'Alerte', 'Client', 'Mnémo (ID AS400) utilisé par plusieurs clients', c.numero_ifs, c.cle, c.name_1,
           c.mnemonique,
           'Aussi : ' || (SELECT string_agg(x.cle || ' ' || COALESCE(x.name_1, ''), ', ')
                            FROM c x WHERE upper(x.mnemonique) = upper(c.mnemonique) AND x.cle <> c.cle)
      FROM c WHERE upper(c.mnemonique) IN (SELECT upper(mnemonique) FROM c WHERE mnemonique IS NOT NULL
                                            GROUP BY 1 HAVING count(*) > 1)
    UNION ALL
    SELECT 'Alerte', 'Client', 'Mnémo (ID AS400) manquant', c.numero_ifs, c.cle, c.name_1, NULL, NULL
      FROM c WHERE c.mnemonique IS NULL AND c.source = 'FICHIER'
    -- -------------------------------------------------------------------- SAP
    UNION ALL
    SELECT 'Erreur', 'SAP', 'Client SAP absent de SAP (KNA1)', c.numero_ifs, c.cle, c.name_1, c.kunnr, NULL
      FROM c WHERE c.statut_sap = 'Absent de SAP'
    UNION ALL
    SELECT 'Alerte', 'SAP', 'Client bloqué ou marqué pour suppression dans SAP', c.numero_ifs, c.cle, c.name_1,
           c.kunnr, concat_ws(' ', 'blocage central ' || c.central_block, 'suppression ' || c.deletion_flag)
      FROM c WHERE c.statut_sap = 'Bloqué / supprimé'
    UNION ALL
    SELECT 'Info', 'SAP', 'Client créé dans SAP depuis la date d''arrêté, absent du fichier', c.numero_ifs, c.cle,
           c.name_1, c.kunnr, 'Créé le ' || c.created_on
      FROM c WHERE c.source = 'SAP_NOUVEAU'
    UNION ALL
    SELECT 'Alerte', 'SAP', 'Nom différent entre le fichier et SAP', c.numero_ifs, c.cle, c.name_1, NULL,
           'Fichier : ' || f.name_1 || ' / SAP : ' || c.name_1
      FROM c JOIN clean_data.finance_client f ON f.cle = c.cle
     WHERE c.statut_sap IS NOT NULL AND c.statut_sap <> 'Absent de SAP'
       AND clean_data.finance_norm(f.name_1) IS DISTINCT FROM clean_data.finance_norm(c.name_1)
    UNION ALL
    SELECT 'Alerte', 'SAP', 'N° TVA intracommunautaire différent entre le fichier et SAP', c.numero_ifs, c.cle,
           c.name_1, NULL, 'Fichier : ' || COALESCE(f.vat_number, '(vide)') || ' / SAP : ' || COALESCE(c.vat_number, '(vide)')
      FROM c JOIN clean_data.finance_client f ON f.cle = c.cle
     WHERE c.statut_sap IS NOT NULL AND c.statut_sap <> 'Absent de SAP'
       AND clean_data.finance_norm(f.vat_number) IS DISTINCT FROM clean_data.finance_norm(c.vat_number)
    UNION ALL
    SELECT 'Info', 'SAP', 'Adresse différente entre le fichier et SAP', c.numero_ifs, c.cle, c.name_1, NULL,
           'Fichier : ' || concat_ws(' ', f.street, f.postal_code, f.city) || ' / SAP : '
           || concat_ws(' ', c.street, c.postal_code, c.city)
      FROM c JOIN clean_data.finance_client f ON f.cle = c.cle
     WHERE c.statut_sap IS NOT NULL AND c.statut_sap <> 'Absent de SAP'
       AND (clean_data.finance_norm(f.street) IS DISTINCT FROM clean_data.finance_norm(c.street)
            OR clean_data.finance_norm(f.city) IS DISTINCT FROM clean_data.finance_norm(c.city))
    -- -------------------------------------------------------- TVA et termes
    UNION ALL
    SELECT 'Erreur', 'TVA', 'Code TVA IFS manquant', c.numero_ifs, c.cle, c.name_1, NULL, NULL
      FROM c WHERE c.code_tva_ifs IS NULL AND c.source = 'FICHIER'
    UNION ALL
    SELECT 'Erreur', 'TVA', 'Code TVA IFS absent de la table des codes TVA', c.numero_ifs, c.cle, c.name_1,
           c.code_tva_ifs, NULL
      FROM c WHERE c.code_tva_ifs IS NOT NULL AND EXISTS (SELECT 1 FROM codes_tva)
       AND c.code_tva_ifs NOT IN (SELECT code_ifs FROM codes_tva)
    UNION ALL
    SELECT 'Alerte', 'TVA', 'Code TVA du client différent de la correspondance par compte (onglet Code TVA SAP)',
           c.numero_ifs, c.cle, c.name_1, c.code_tva_ifs,
           'TVA SAP ' || COALESCE(t.tva_sap, '?') || ' -> TVA IFS ' || COALESCE(t.tva_ifs, '?')
      FROM c JOIN clean_data.finance_client_tva t ON t.compte = c.cle
     WHERE c.code_tva_ifs IS DISTINCT FROM t.tva_ifs
    UNION ALL
    SELECT 'Info', 'TVA', 'Compte de l''onglet Code TVA SAP absent de la liste des clients', NULL, t.compte, NULL,
           t.tva_ifs, 'TVA SAP ' || COALESCE(t.tva_sap, '?')
      FROM clean_data.finance_client_tva t WHERE NOT EXISTS (SELECT 1 FROM c WHERE c.cle = t.compte)
    UNION ALL
    SELECT 'Erreur', 'Règlement', 'Terme de règlement manquant', c.numero_ifs, c.cle, c.name_1, NULL, NULL
      FROM c WHERE c.terme_reglement IS NULL AND c.source = 'FICHIER'
    UNION ALL
    SELECT 'Erreur', 'Règlement', 'Terme de règlement absent de la table des termes', c.numero_ifs, c.cle,
           c.name_1, c.terme_reglement, NULL
      FROM c WHERE c.terme_reglement IS NOT NULL AND EXISTS (SELECT 1 FROM termes)
       AND c.terme_reglement NOT IN (SELECT code FROM termes)
    -- --------------------------------------------------------------- Adresses
    UNION ALL
    SELECT 'Erreur', 'Adresse', 'Adresse sans client (mnémo ou N° IFS inconnu)', NULL, NULL, a.mnemo,
           'ID ' || a.id_client, concat_ws(' ', a.nom, a.ville)
      FROM a WHERE a.numero_ifs IS NULL
    UNION ALL
    SELECT 'Alerte', 'Adresse', 'Client AS400 sans adresse dans le fichier des adresses', c.numero_ifs, c.cle,
           c.name_1, c.mnemonique, NULL
      FROM c WHERE c.origine = 'AS400' AND c.source = 'FICHIER'
       AND NOT EXISTS (SELECT 1 FROM a WHERE a.numero_ifs = c.numero_ifs)
    UNION ALL
    SELECT DISTINCT 'Erreur', 'Adresse', 'Client sans adresse de facturation et de document (ID 1)', a.numero_ifs,
           c.cle, c.name_1, NULL, NULL
      FROM a LEFT JOIN c ON c.numero_ifs = a.numero_ifs
     WHERE a.numero_ifs IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM a f WHERE f.numero_ifs = a.numero_ifs AND f.id_client = '1')
    UNION ALL
    SELECT 'Erreur', 'Adresse', 'Même ID d''adresse présent plusieurs fois', a.numero_ifs, c.cle, c.name_1,
           'ID ' || a.id_client, string_agg(concat_ws(' ', a.nom, a.ville), ' | ')
      FROM a LEFT JOIN c ON c.numero_ifs = a.numero_ifs
     WHERE a.numero_ifs IS NOT NULL
     GROUP BY a.numero_ifs, c.cle, c.name_1, a.id_client HAVING count(*) > 1
    UNION ALL
    SELECT 'Alerte', 'Adresse', 'Code TVA de l''adresse différent de celui du client', a.numero_ifs, c.cle,
           c.name_1, 'ID ' || a.id_client, 'Adresse : ' || a.code_tva_ifs || ' / client : ' || COALESCE(c.code_tva_ifs, '(vide)')
      FROM a LEFT JOIN c ON c.numero_ifs = a.numero_ifs WHERE a.ecart_tva = 'Oui'
    UNION ALL
    SELECT 'Alerte', 'Adresse', 'Adresse de facturation (ID 1) différente de la liste des clients, sans correction',
           a.numero_ifs, c.cle, c.name_1, 'ID 1',
           'Adresses : ' || concat_ws(' ', a.adresse, a.code_postal, a.ville) || ' / liste : '
           || concat_ws(' ', c.street, c.postal_code, c.city)
      FROM a JOIN c ON c.numero_ifs = a.numero_ifs
     WHERE a.id_client = '1' AND a.corrigee IS NULL
       AND (clean_data.finance_norm(a.adresse) IS DISTINCT FROM clean_data.finance_norm(c.street)
            OR clean_data.finance_norm(a.ville) IS DISTINCT FROM clean_data.finance_norm(c.city))
    UNION ALL
    SELECT 'Alerte', 'Adresse', 'N° TVA de l''adresse différent de celui du client', a.numero_ifs, c.cle, c.name_1,
           'ID ' || a.id_client, 'Adresse : ' || a.tva || ' / client : ' || c.vat_number
      FROM a JOIN c ON c.numero_ifs = a.numero_ifs
     WHERE clean_data.finance_norm(a.tva) IS NOT NULL AND clean_data.finance_norm(c.vat_number) IS NOT NULL
       AND clean_data.finance_norm(a.tva) <> clean_data.finance_norm(c.vat_number)
    UNION ALL
    SELECT 'Info', 'Adresse', 'Adresse de livraison sans mail', a.numero_ifs, c.cle, c.name_1,
           'ID ' || a.id_client, concat_ws(' ', a.nom, a.ville)
      FROM a LEFT JOIN c ON c.numero_ifs = a.numero_ifs WHERE a.id_client <> '1' AND a.nb_mails = 0
    -- ------------------------------------------------------------ Corrections
    UNION ALL
    SELECT 'Erreur', 'Correction', 'Correction de facturation pour un N° IFS absent de la liste des clients',
           r.numero_ifs, NULL, r.name_1, NULL, concat_ws(' ', r.street, r.postal_code, r.city)
      FROM clean_data.finance_client_adresse_modif r WHERE NOT EXISTS (SELECT 1 FROM c WHERE c.numero_ifs = r.numero_ifs)
    UNION ALL
    SELECT 'Alerte', 'Correction', 'Correction de facturation sans adresse ID 1 à corriger', r.numero_ifs, c.cle,
           c.name_1, NULL, concat_ws(' ', r.street, r.postal_code, r.city)
      FROM clean_data.finance_client_adresse_modif r JOIN c ON c.numero_ifs = r.numero_ifs
     WHERE NOT EXISTS (SELECT 1 FROM a WHERE a.numero_ifs = r.numero_ifs AND a.id_client = '1')
    -- ------------------------------------------------------------------ Mails
    UNION ALL
    SELECT 'Erreur', 'Mail', 'Mail pour un N° IFS absent de la liste des clients', m.numero_ifs, NULL, m.mnemo,
           'ID ' || m.id_client, concat_ws(' · ', m.mail_1, m.mail_2)
      FROM m WHERE NOT EXISTS (SELECT 1 FROM c WHERE c.numero_ifs = m.numero_ifs)
    UNION ALL
    SELECT 'Alerte', 'Mail', 'Mail rattaché à une adresse absente du fichier des adresses', m.numero_ifs, c.cle,
           c.name_1, 'ID ' || m.id_client, concat_ws(' · ', m.mail_1, m.mail_2)
      FROM m JOIN c ON c.numero_ifs = m.numero_ifs
     WHERE COALESCE(m.mail_1, m.mail_2) IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM a WHERE a.numero_ifs = m.numero_ifs AND a.id_client = m.id_client)
    UNION ALL
    SELECT 'Alerte', 'Mail', 'Mnémo du fichier des mails différent de celui du client', m.numero_ifs, c.cle,
           c.name_1, 'ID ' || m.id_client, 'Mails : ' || m.mnemo || ' / client : ' || COALESCE(c.mnemonique, '(vide)')
      FROM m JOIN c ON c.numero_ifs = m.numero_ifs
     WHERE upper(m.mnemo) IS DISTINCT FROM upper(c.mnemonique)
    UNION ALL
    SELECT 'Erreur', 'Mail', 'Adresse mail invalide', m.numero_ifs, c.cle, c.name_1, 'ID ' || m.id_client, x.mail
      FROM m LEFT JOIN c ON c.numero_ifs = m.numero_ifs
     CROSS JOIN LATERAL (VALUES (m.mail_1), (m.mail_2)) x(mail)
     WHERE x.mail IS NOT NULL AND x.mail !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'
) controles;

COMMENT ON VIEW clean_data.v_finance_client_controle IS
'Ecran Finance > Clients, onglet Contrôles : incoherences des fichiers des controleurs et avec SAP (gravite Erreur / Alerte / Info).';

COMMIT;
