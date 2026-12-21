-- =====================================================================
-- Controle global de l'export clients IFS (19 tables, categorie customer)
-- Lecture seule : bash scripts/ai/sql_serveur.sh < sql/customerAddress/controle_export_clients.sql
-- BLOQUANT = rejet IFS ou donnee fausse ; A CONFIRMER = decision metier.
-- Ecrit le 2026-12-22 apres le controle de Jean-Pierre (export du 18/12).
-- =====================================================================
WITH ci AS (SELECT * FROM clean_data.customer_info),
adr AS (SELECT * FROM clean_data.customer_info_address),
tva AS (SELECT customer_id, tax_id_number FROM clean_data.customer_addr_tax_number WHERE tax_id_type LIKE 'TVA%'),
fichier AS (SELECT DISTINCT ON (nouveau_compte_ifs) * FROM raw_data.file_customer
             ORDER BY nouveau_compte_ifs, loaded_at DESC NULLS LAST, raw_id DESC),
refs(tb, cli, adr_id) AS (
    SELECT 'cus_comm_method', identity, address_id FROM clean_data.cus_comm_method
    UNION ALL SELECT 'cus_payment_address', identity, address_id FROM clean_data.cus_payment_address
    UNION ALL SELECT 'customer_addr_tax_number', customer_id, address_id FROM clean_data.customer_addr_tax_number
    UNION ALL SELECT 'customer_delivery_fee_code', customer_id, address_id FROM clean_data.customer_delivery_fee_code
    UNION ALL SELECT 'customer_delivery_tax_info', customer_id, address_id FROM clean_data.customer_delivery_tax_info
    UNION ALL SELECT 'customer_del_tax_exempt', customer_id, address_id FROM clean_data.customer_del_tax_exempt
    UNION ALL SELECT 'customer_document_tax_info', customer_id, address_id FROM clean_data.customer_document_tax_info
    UNION ALL SELECT 'customer_info_address_type', customer_id, address_id FROM clean_data.customer_info_address_type
    UNION ALL SELECT 'customer_tax_free_tax_code', customer_id, address_id FROM clean_data.customer_tax_free_tax_code
    UNION ALL SELECT 'customer_tax_info', customer_id, address_id FROM clean_data.customer_tax_info
    UNION ALL SELECT 'cust_ord_customer_address', customer_no, addr_no FROM clean_data.cust_ord_customer_address
    UNION ALL SELECT 'cus_ident_invoice_info', identity, NULL FROM clean_data.cus_ident_invoice_info
    UNION ALL SELECT 'cus_identity_pay_info', identity, NULL FROM clean_data.cus_identity_pay_info
    UNION ALL SELECT 'cus_paym_way_per_ident', identity, NULL FROM clean_data.cus_paym_way_per_ident
    UNION ALL SELECT 'customer_credit_info', identity, NULL FROM clean_data.customer_credit_info
    UNION ALL SELECT 'cust_ord_customer', customer_no, NULL FROM clean_data.cust_ord_customer
),
r(gravite, controle, nb, exemples) AS (
    -- ---------------- Structure ----------------
    SELECT 'BLOQUANT', 'Ligne sur un client absent de customer_info', count(*), string_agg(DISTINCT tb || ':' || cli, ' ')
      FROM refs WHERE NOT EXISTS (SELECT 1 FROM ci WHERE ci.customer_id = refs.cli)
    UNION ALL
    SELECT 'BLOQUANT', 'Ligne sur une adresse inexistante', count(*), string_agg(DISTINCT tb || ':' || cli || '/' || adr_id, ' ')
      FROM refs WHERE adr_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM adr WHERE adr.customer_id = refs.cli AND adr.address_id = refs.adr_id)
    UNION ALL
    SELECT 'BLOQUANT', 'Client sans adresse 01 en facturation / document (INVOICE) par defaut', count(*), string_agg(customer_id, ' ')
      FROM ci WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_address_type t
                                 WHERE t.customer_id = ci.customer_id AND t.address_id = '01'
                                   AND t.address_type_code_db = 'INVOICE' AND t.def_address = 'TRUE')
    UNION ALL
    SELECT 'BLOQUANT', 'Type d''adresse sans exactement un defaut', count(*), string_agg(customer_id || ':' || address_type_code_db, ' ')
      FROM (SELECT customer_id, address_type_code_db FROM clean_data.customer_info_address_type
             GROUP BY 1, 2 HAVING count(*) FILTER (WHERE def_address = 'TRUE') <> 1) x
    UNION ALL
    SELECT 'BLOQUANT', 'Client sans adresse de livraison (DELIVERY)', count(*), string_agg(customer_no, ' ')
      FROM clean_data.cust_ord_customer c WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_address_type t
                        WHERE t.customer_id = c.customer_no AND t.address_type_code_db = 'DELIVERY')
    UNION ALL
    SELECT 'BLOQUANT', 'Numerotation des adresses hors regle (01 puis ordre alphabetique)', count(*), string_agg(customer_id || '/' || address_id, ' ')
      FROM (SELECT customer_id, address_id, row_number() OVER (PARTITION BY customer_id
                   ORDER BY (COALESCE(id_client, '') IN ('1', '01')) DESC, id_client, address_id) rn FROM adr) a
     WHERE address_id <> lpad(rn::text, greatest(2, length(rn::text)), '0')
    UNION ALL
    SELECT 'BLOQUANT', 'Moyen de paiement par defaut different de 1 par client', count(*), string_agg(identity, ' ')
      FROM (SELECT identity FROM clean_data.cus_paym_way_per_ident GROUP BY 1
             HAVING count(*) FILTER (WHERE default_payment_way = 'TRUE') <> 1) x
    UNION ALL
    SELECT 'BLOQUANT', 'Exoneration sans customer_delivery_tax_info du meme pays de fourniture', count(*), string_agg(customer_id, ' ')
      FROM clean_data.customer_del_tax_exempt e WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_delivery_tax_info d
            WHERE d.customer_id = e.customer_id AND d.address_id = e.address_id AND d.company = e.company
              AND d.supply_country_db = e.supply_country)
    UNION ALL
    SELECT 'BLOQUANT', 'Doublon de cle', count(*), string_agg(k, ' ') FROM (
        SELECT 'customer_info:' || customer_id k FROM ci GROUP BY customer_id HAVING count(*) > 1
        UNION ALL SELECT 'adresse:' || customer_id || '/' || address_id FROM adr GROUP BY customer_id, address_id HAVING count(*) > 1
        UNION ALL SELECT 'type:' || customer_id || '/' || address_id || '/' || address_type_code_db FROM clean_data.customer_info_address_type GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'paiement:' || identity || '/' || way_id || '/' || address_id FROM clean_data.cus_payment_address GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'exoneration:' || customer_id || '/' || address_id || '/' || supply_country FROM clean_data.customer_del_tax_exempt GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'tax_free:' || customer_id || '/' || address_id || '/' || delivery_type || '/' || supply_country FROM clean_data.customer_tax_free_tax_code GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'tax_number:' || customer_id || '/' || address_id || '/' || tax_id_type FROM clean_data.customer_addr_tax_number GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'cust_ord:' || customer_no FROM clean_data.cust_ord_customer GROUP BY 1 HAVING count(*) > 1
        UNION ALL SELECT 'cust_ord_adr:' || customer_no || '/' || addr_no FROM clean_data.cust_ord_customer_address GROUP BY 1 HAVING count(*) > 1) d
    -- ---------------- Bon client (decalage) ----------------
    UNION ALL
    SELECT 'BLOQUANT', 'Libelle de paiement d''un autre client', count(*), string_agg(p.identity || ' ' || p.description, ' | ')
      FROM clean_data.cus_payment_address p JOIN ci ON ci.customer_id = p.identity
     WHERE p.description NOT LIKE ci.name || '%'
    UNION ALL
    SELECT 'A CONFIRMER', 'Certificat d''exoneration (fichier / SAP) absent des N° fiscaux PHL', count(*), string_agg(e.customer_id || ' ' || e.tax_exemption_cert_no, ' | ')
      FROM clean_data.customer_del_tax_exempt e
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_addr_tax_number t
                        WHERE t.customer_id = e.customer_id AND t.tax_id_number = e.tax_exemption_cert_no)
    UNION ALL
    SELECT 'BLOQUANT', 'Client different du fichier des controleurs (nom)', count(*), string_agg(ci.customer_id, ' ')
      FROM ci JOIN fichier f ON f.nouveau_compte_ifs = ci.customer_id WHERE upper(TRIM(f.name_1)) <> upper(TRIM(ci.name))
    -- ---------------- Contenu ----------------
    UNION ALL
    SELECT 'BLOQUANT', 'Pays invalide (SZ, vide, pas 2 lettres)', count(*), string_agg(x, ' ')
      FROM (SELECT customer_id x, country_db c FROM ci UNION ALL SELECT customer_id || '/' || address_id, country_db FROM adr) z
     WHERE COALESCE(c, '') !~ '^[A-Z]{2}$' OR c = 'SZ'
    UNION ALL
    SELECT 'A CONFIRMER', 'Pays du client different du pays de son adresse 01', count(*), string_agg(ci.customer_id || ' ' || ci.country_db || '/' || a.country_db, ' ')
      FROM ci JOIN adr a ON a.customer_id = ci.customer_id AND a.address_id = '01' WHERE a.country_db <> ci.country_db
    UNION ALL
    SELECT 'BLOQUANT', 'E-mail invalide', count(*), string_agg(identity || ' ' || value, ' | ')
      FROM clean_data.cus_comm_method WHERE method_id_db = 'E_MAIL'
       AND value !~ '^[A-Za-z0-9._%+''-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}$'
    UNION ALL
    SELECT 'BLOQUANT', 'Telephone / fax tronque', count(*), string_agg(identity || ' ' || value, ' | ')
      FROM clean_data.cus_comm_method WHERE value LIKE '%...%'
    UNION ALL
    SELECT 'BLOQUANT', 'Caractere corrompu (#)', count(*), string_agg(customer_id || '/' || address_id, ' ')
      FROM adr WHERE concat(name, address, address1, address2, city) LIKE '%#%'
    UNION ALL
    SELECT 'BLOQUANT', 'Certificat NO_CERT', count(*), string_agg(customer_id, ' ')
      FROM clean_data.customer_del_tax_exempt WHERE tax_exemption_cert_no = 'NO_CERT'
    UNION ALL
    SELECT 'BLOQUANT', 'Langue incoherente avec le fichier (E -> en)', count(*), string_agg(ci.customer_id, ' ')
      FROM ci JOIN fichier f ON f.nouveau_compte_ifs = ci.customer_id WHERE TRIM(f.language) = 'E' AND ci.default_language_db <> 'en'
    UNION ALL
    SELECT 'BLOQUANT', 'Nom de l''adresse different du nom du client', count(*), string_agg(DISTINCT a.customer_id, ' ')
      FROM adr a JOIN ci USING (customer_id) WHERE a.name IS DISTINCT FROM left(ci.name, 100)
    UNION ALL
    SELECT 'A CORRIGER', 'Date de creation vide', count(*), string_agg(customer_id, ' ') FROM ci WHERE creation_date IS NULL
    UNION ALL
    SELECT 'A CORRIGER', 'Adresse sans code postal', count(*), string_agg(customer_id || '/' || address_id || ' ' || COALESCE(city, ''), ' | ')
      FROM adr WHERE COALESCE(TRIM(zip_code), '') = ''
    UNION ALL
    SELECT 'A CORRIGER', 'Ville = code postal (fichier PHL)', count(*), string_agg(customer_id || '/' || address_id, ' ')
      FROM adr WHERE TRIM(city) ~ '^[0-9]{4,5}$'
    UNION ALL
    SELECT 'A CORRIGER', 'Booleen pas en majuscules', count(*), string_agg(DISTINCT v, ' ') FROM (
        SELECT 'adresse.default_domain' v FROM adr WHERE default_domain IN ('True', 'False')
        UNION ALL SELECT 'type.def_address' FROM clean_data.customer_info_address_type WHERE def_address IN ('True', 'False')
        UNION ALL SELECT 'comm.method_default' FROM clean_data.cus_comm_method WHERE method_default IN ('True', 'False')
        UNION ALL SELECT 'ci.default_domain' FROM ci WHERE default_domain IN ('True', 'False')
        UNION ALL SELECT 'cust_ord.email_invoice_db' FROM clean_data.cust_ord_customer WHERE email_invoice_db IN ('True', 'False')) b
    -- ---------------- A confirmer (metier) ----------------
    UNION ALL
    SELECT 'A CONFIRMER', 'IBAN fictif (000...)', count(*), NULL FROM clean_data.cus_payment_address WHERE account ~ '^[A-Z]{2}[0-9]{2}0+$'
    UNION ALL
    SELECT 'A CONFIRMER', 'Paiement SEPA pour un client hors zone SEPA', count(*), string_agg(p.identity || ' ' || ci.country_db, ' ')
      FROM clean_data.cus_paym_way_per_ident p JOIN ci ON ci.customer_id = p.identity
     WHERE p.way_id = 'SEPA' AND ci.country_db NOT IN ('AT','BE','BG','HR','CY','CZ','DK','EE','FI','FR','DE','GR','HU','IS','IE','IT','LV','LI','LT','LU','MT','MC','NL','NO','PL','PT','RO','SM','SK','SI','ES','SE','CH','GB','AD','VA','AL','MD','ME','MK','RS')
    UNION ALL
    SELECT 'A CONFIRMER', 'Client francais en code TVA C05 present dans les exonerations', count(*), NULL
      FROM clean_data.customer_del_tax_exempt e JOIN ci USING (customer_id)
      JOIN clean_data.cus_ident_invoice_info i ON i.identity = e.customer_id
     WHERE ci.country_db = 'FR' AND i.def_vat_code = 'C05'
    UNION ALL
    SELECT 'A CONFIRMER', 'Client hors UE en code TVA C05', count(*), string_agg(ci.customer_id || ' ' || ci.country_db, ' ')
      FROM ci JOIN clean_data.cus_ident_invoice_info i ON i.identity = ci.customer_id
     WHERE i.def_vat_code = 'C05' AND ci.country_db IN ('CH','NO','TR','TN','MA','CI','BA','GB')
    UNION ALL
    SELECT 'A CONFIRMER', 'N° de TVA d''un autre pays que le client', count(DISTINCT ci.customer_id), string_agg(DISTINCT ci.customer_id || ' ' || ci.country_db || ' ' || t.tax_id_number, ' | ')
      FROM ci JOIN tva t USING (customer_id)
     WHERE left(t.tax_id_number, 2) <> CASE ci.country_db WHEN 'GR' THEN 'EL' ELSE ci.country_db END
    UNION ALL
    SELECT 'A CONFIRMER', 'Meme nom et meme N° de TVA pour 2 clients', count(*), string_agg(ids, ' | ')
      FROM (SELECT string_agg(DISTINCT ci.customer_id, ',') ids FROM ci JOIN tva t USING (customer_id)
             GROUP BY ci.name, t.tax_id_number HAVING count(DISTINCT ci.customer_id) > 1) d
    UNION ALL
    SELECT 'A CONFIRMER', 'Incoterm vide (cust_ord_customer_address.delivery_terms)', count(DISTINCT customer_no), NULL
      FROM clean_data.cust_ord_customer_address WHERE COALESCE(TRIM(delivery_terms), '') = ''
    UNION ALL
    SELECT 'A CONFIRMER', 'E-mail interne TRIMET comme moyen de communication client', count(DISTINCT identity), NULL
      FROM clean_data.cus_comm_method WHERE method_id_db = 'E_MAIL' AND value ILIKE '%@trimet.%'
    UNION ALL
    SELECT 'A CONFIRMER', 'Faute de frappe probable dans un e-mail', count(*), string_agg(identity || ' ' || value, ' | ')
      FROM clean_data.cus_comm_method WHERE value ILIKE ANY (ARRAY['%trimat%', '%fransisco%', '%cavicodor%'])
    UNION ALL
    SELECT 'A CONFIRMER', 'SIREN / SIRET sur un client etranger (code interne PHL)', count(DISTINCT customer_id), string_agg(DISTINCT customer_id, ' ')
      FROM clean_data.customer_addr_tax_number t JOIN ci USING (customer_id)
     WHERE t.tax_id_type IN ('SIREN', 'SIRET') AND ci.country_db <> 'FR'
    UNION ALL
    SELECT 'A CONFIRMER', 'Client sans aucun identifiant fiscal', count(*), string_agg(customer_id, ' ')
      FROM ci WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_addr_tax_number t WHERE t.customer_id = ci.customer_id)
    UNION ALL
    SELECT 'A CONFIRMER', 'Client sans exoneration', count(*), string_agg(customer_id, ' ')
      FROM ci WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_del_tax_exempt e WHERE e.customer_id = ci.customer_id)
    UNION ALL
    SELECT 'A CONFIRMER', 'customer_info_contact vide', (SELECT count(*) FROM clean_data.customer_info_contact) , NULL
     WHERE NOT EXISTS (SELECT 1 FROM clean_data.customer_info_contact)
)
SELECT gravite, controle, nb, left(exemples, 160) exemples FROM r
 WHERE nb > 0 OR controle LIKE 'customer_info_contact%'
 ORDER BY CASE gravite WHEN 'BLOQUANT' THEN 1 WHEN 'A CORRIGER' THEN 2 ELSE 3 END, controle;
