-- 30/11/2026 · Torneo del 08/11/2026: Lachy Lawton jugó con Chain-Blackwing
-- (no con Blackwing). Cambia el mazo de su inscripción y de todas sus
-- partidas de ese torneo, y les da un seq nuevo para que todos los teléfonos
-- lo vuelvan a bajar. Se hace en el servidor porque el teléfono que lleva el
-- torneo es el único que puede cambiarlo desde la app.
-- Antes: npm.cmd run db:chain:ver (solo consulta). Si el mazo aún no está en el
-- servidor, no cambia nada. Se puede repetir sin problema.

-- Inscripción.
UPDATE sync_rows SET
  data = json_set(data,
    '$.deck_id', (SELECT id FROM sync_rows WHERE tbl = 'decks' AND deleted = 0
                    AND json_extract(data, '$.normalized_name') = 'chain-blackwing'
                  ORDER BY seq LIMIT 1),
    '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'tournament_players' AND deleted = 0
  AND json_extract(data, '$.deleted_at') IS NULL
  AND EXISTS (SELECT 1 FROM sync_rows WHERE tbl = 'decks' AND deleted = 0
                AND json_extract(data, '$.normalized_name') = 'chain-blackwing')
  AND json_extract(data, '$.tournament_id') IN (
    SELECT id FROM sync_rows WHERE tbl = 'tournaments' AND deleted = 0
      AND json_extract(data, '$.deleted_at') IS NULL
      AND json_extract(data, '$.date') LIKE '2026-11-08%')
  AND json_extract(data, '$.player_id') IN (
    SELECT id FROM sync_rows WHERE tbl = 'players' AND deleted = 0
      AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton');

-- Partidas: su lado de la mesa (jugador 1 o jugador 2).
UPDATE sync_rows SET
  data = CASE
    WHEN json_extract(data, '$.player1_id') IN (
      SELECT id FROM sync_rows WHERE tbl = 'players' AND deleted = 0
        AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton')
    THEN json_set(data,
      '$.deck1_id', (SELECT id FROM sync_rows WHERE tbl = 'decks' AND deleted = 0
                       AND json_extract(data, '$.normalized_name') = 'chain-blackwing'
                     ORDER BY seq LIMIT 1),
      '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
    ELSE json_set(data,
      '$.deck2_id', (SELECT id FROM sync_rows WHERE tbl = 'decks' AND deleted = 0
                       AND json_extract(data, '$.normalized_name') = 'chain-blackwing'
                     ORDER BY seq LIMIT 1),
      '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
  END,
  changed_at = CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'matches' AND deleted = 0
  AND json_extract(data, '$.deleted_at') IS NULL
  AND EXISTS (SELECT 1 FROM sync_rows WHERE tbl = 'decks' AND deleted = 0
                AND json_extract(data, '$.normalized_name') = 'chain-blackwing')
  AND json_extract(data, '$.tournament_id') IN (
    SELECT id FROM sync_rows WHERE tbl = 'tournaments' AND deleted = 0
      AND json_extract(data, '$.deleted_at') IS NULL
      AND json_extract(data, '$.date') LIKE '2026-11-08%')
  AND (json_extract(data, '$.player1_id') IN (
         SELECT id FROM sync_rows WHERE tbl = 'players' AND deleted = 0
           AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton')
    OR json_extract(data, '$.player2_id') IN (
         SELECT id FROM sync_rows WHERE tbl = 'players' AND deleted = 0
           AND lower(trim(json_extract(data, '$.nickname'))) = 'lachy lawton'));
