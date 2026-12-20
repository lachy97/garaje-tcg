-- 20/12/2026 · Servidor 1.27.0 · Hora de inicio de los torneos como hora de
-- pared de la comunidad (Cuba), sin la zona horaria del teléfono.
-- Antes cada teléfono guardaba la hora con su zona ("2026-11-29T11:00:00.000
-- -05:00") y muchos teléfonos tienen la zona vieja (UTC-5) aunque Cuba sigue
-- en UTC-4: la hora se veía distinta en cada teléfono. Ahora se guarda
-- "flotante": los números que escribió el organizador, con Z
-- ("2026-11-29T11:00:00.000Z"), y la app y el servidor la convierten con las
-- reglas de Cuba.
-- Antes: el teléfono del organizador con la app 0.5.1 y npm.cmd run backup.
-- Una sola vez (se puede repetir: no toca las que ya acaban en Z):
-- npm.cmd run db:fechas2
UPDATE sync_rows SET
  data = json_set(data,
    '$.date', substr(json_extract(data, '$.date'), 1, 19) || '.000Z',
    '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'tournaments' AND deleted = 0 AND data IS NOT NULL
  AND typeof(json_extract(data, '$.date')) = 'text'
  -- Formato "AAAA-MM-DDTHH:MM:SS…" (sin GLOB: D1 lo rechaza por complejo).
  AND length(json_extract(data, '$.date')) >= 19
  AND substr(json_extract(data, '$.date'), 5, 1) = '-'
  AND substr(json_extract(data, '$.date'), 8, 1) = '-'
  AND substr(json_extract(data, '$.date'), 11, 1) IN ('T', ' ')
  AND substr(json_extract(data, '$.date'), 14, 1) = ':'
  AND substr(json_extract(data, '$.date'), 17, 1) = ':'
  AND json_extract(data, '$.date') NOT LIKE '%Z';
