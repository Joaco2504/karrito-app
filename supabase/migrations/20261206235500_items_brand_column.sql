-- Agrega columna opcional `brand` en ítems de lista y productos aprendidos
-- de forma segura y retrocompatible (nullable, sin romper clientes previos).
ALTER TABLE karrito.list_items
  ADD COLUMN IF NOT EXISTS brand text;

ALTER TABLE karrito.learned_items
  ADD COLUMN IF NOT EXISTS brand text;
