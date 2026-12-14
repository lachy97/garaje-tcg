-- 13/12/2026 · Solo consulta (no cambia nada): mazos y escalas de puntos
-- repetidos en el servidor y qué cuenta los subió.
-- npm.cmd run db:mazos:ver

-- Mazos con el mismo nombre más de una vez (sin borrar).
SELECT json_extract(data, '$.normalized_name') AS mazo, COUNT(*) AS copias
FROM sync_rows
WHERE tbl = 'decks' AND deleted = 0 AND json_extract(data, '$.deleted_at') IS NULL
GROUP BY community_id, json_extract(data, '$.game'), json_extract(data, '$.normalized_name')
HAVING COUNT(*) > 1
ORDER BY copias DESC, mazo
LIMIT 10;

-- Quién subió cada tanda de mazos y escalas (cuenta, teléfono o web, hora).
SELECT s.tbl AS tabla, a.username AS cuenta, a.role AS rol,
       datetime(s.received_at / 1000, 'unixepoch') AS recibido_utc, COUNT(*) AS filas
FROM sync_rows s LEFT JOIN accounts a ON a.id = s.owner_id
WHERE s.tbl IN ('decks', 'points_scale_entries')
GROUP BY s.tbl, s.owner_id, strftime('%Y-%m-%d %H', s.received_at / 1000, 'unixepoch')
ORDER BY recibido_utc;
