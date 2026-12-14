-- 13/12/2026 · Mazos "desaparecidos".
-- Qué pasó: a las 19:48 (hora local) del 13/12 un teléfono o navegador con
-- la base vacía y una cuenta de organizador o administrador subió el catálogo
-- de mazos (164) y la escala de puntos (22) que la app crea al abrir, con ids
-- nuevos. En los demás teléfonos, cada mazo nuevo reemplazó al de siempre
-- por tener el mismo nombre (INSERT OR REPLACE), y los torneos se quedaron
-- sin sus mazos. En el servidor no se perdió nada: los mazos de siempre
-- siguen ahí; solo sobran las copias.
-- Arreglo:
--   1) Borra las copias: el mazo (o la escala) con el mismo nombre que otro
--      más antiguo (los ids son UUID v7, ordenados por fecha) y al que no
--      apunta ninguna partida, inscripción ni foto de temporada.
--   2) Vuelve a enviar los mazos y escalas que quedan (seq nuevo), para que
--      cada teléfono recupere los que perdió.
-- Antes: npm.cmd run backup (copia) y npm.cmd run db:mazos:ver (consulta).
-- Se puede repetir sin problema: npm.cmd run db:mazos

-- 1a) Mazos repetidos y sin usar.
UPDATE sync_rows SET
  deleted = 1,
  data = json_set(data, '$.deleted_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
                        '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'decks' AND deleted = 0 AND data IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM sync_rows o
    WHERE o.community_id = sync_rows.community_id AND o.tbl = 'decks' AND o.deleted = 0
      AND json_extract(o.data, '$.deleted_at') IS NULL
      AND COALESCE(json_extract(o.data, '$.game'), 'ygo') = COALESCE(json_extract(sync_rows.data, '$.game'), 'ygo')
      AND json_extract(o.data, '$.normalized_name') = json_extract(sync_rows.data, '$.normalized_name')
      AND o.id < sync_rows.id)
  AND NOT EXISTS (
    SELECT 1 FROM sync_rows r
    WHERE r.community_id = sync_rows.community_id AND r.deleted = 0
      AND ((r.tbl = 'matches' AND (json_extract(r.data, '$.deck1_id') = sync_rows.id
                                OR json_extract(r.data, '$.deck2_id') = sync_rows.id))
        OR (r.tbl IN ('tournament_players', 'deck_snapshots') AND json_extract(r.data, '$.deck_id') = sync_rows.id)));

-- 1b) Escalas de puntos repetidas (mismo Top Cut y mismo puesto).
UPDATE sync_rows SET
  deleted = 1,
  data = json_set(data, '$.deleted_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
                        '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'points_scale_entries' AND deleted = 0 AND data IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM sync_rows o
    WHERE o.community_id = sync_rows.community_id AND o.tbl = 'points_scale_entries' AND o.deleted = 0
      AND json_extract(o.data, '$.deleted_at') IS NULL
      AND json_extract(o.data, '$.top_cut_size') = json_extract(sync_rows.data, '$.top_cut_size')
      AND json_extract(o.data, '$.position_from') = json_extract(sync_rows.data, '$.position_from')
      AND o.id < sync_rows.id);

-- 2) Los que quedan, otra vez a todos los teléfonos (después de los borrados).
UPDATE sync_rows SET
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl IN ('decks', 'points_scale_entries') AND deleted = 0;
