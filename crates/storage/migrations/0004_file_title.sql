-- =====================================================================
--  0004 : ce que le fichier dit de lui-même (nom ou tags), au dernier scan.
--  Distingue un fichier renommé ou retagué (titre à mettre à jour) d'un
--  titre venu d'un fournisseur d'infos (à garder tant que le fichier ne
--  change pas).
-- =====================================================================

ALTER TABLE media ADD COLUMN file_title TEXT;
ALTER TABLE media ADD COLUMN file_year  INTEGER;

-- Non reconnus : le titre affiché est celui du fichier.
UPDATE media SET file_title = title, file_year = year
 WHERE uri IS NOT NULL AND match_status = 'unmatched';
