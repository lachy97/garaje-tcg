-- Solo consulta (no cambia nada): qué va a corregir 0012_chain_blackwing.sql.
-- npm.cmd run db:chain:ver

-- 1) El mazo Chain-Blackwing en el servidor (debe salir 1 fila).
SELECT 'mazo' AS que, id, json_extract(data, '$.name') AS nombre, seq
FROM sync_rows
WHERE tbl = 'decks' AND deleted = 0 AND json_extract(data, '$.normalized_name') = 'chain-blackwing';

-- 2) La ficha de Lachy Lawton (debe salir 1 fila).
SELECT 'ficha' AS que, id, json_extract(data, '$.nickname') AS apodo
FROM sync_rows
WHERE tbl = 'players' AND deleted = 0 AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton';

-- 3) Torneos del 08/11/2026.
SELECT 'torneo' AS que, id, json_extract(data, '$.name') AS nombre, json_extract(data, '$.date') AS fecha
FROM sync_rows
WHERE tbl = 'tournaments' AND deleted = 0 AND json_extract(data, '$.deleted_at') IS NULL
  AND json_extract(data, '$.date') LIKE '2026-11-08%';

-- 4) Su inscripción en ese torneo y el mazo que tiene ahora.
SELECT 'inscripcion' AS que, tp.id, json_extract(d.data, '$.name') AS mazo_actual
FROM sync_rows tp
LEFT JOIN sync_rows d ON d.community_id = tp.community_id AND d.tbl = 'decks'
  AND d.id = json_extract(tp.data, '$.deck_id')
WHERE tp.tbl = 'tournament_players' AND tp.deleted = 0
  AND json_extract(tp.data, '$.deleted_at') IS NULL
  AND json_extract(tp.data, '$.tournament_id') IN (
    SELECT id FROM sync_rows WHERE tbl = 'tournaments' AND deleted = 0
      AND json_extract(data, '$.deleted_at') IS NULL
      AND json_extract(data, '$.date') LIKE '2026-11-08%')
  AND json_extract(tp.data, '$.player_id') IN (
    SELECT id FROM sync_rows WHERE tbl = 'players' AND deleted = 0
      AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton');
