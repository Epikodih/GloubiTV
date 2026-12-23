-- =====================================================================
--  0005 : élément de la file ajouté exprès (« Lire ensuite », « Ajouter à
--  la file »), par opposition à la suite d'un album ou d'une saison mise
--  là toute seule. Seuls les ajouts exprès survivent au lancement d'autre
--  chose.
-- =====================================================================

ALTER TABLE queue_item ADD COLUMN is_manual INTEGER NOT NULL DEFAULT 0;
