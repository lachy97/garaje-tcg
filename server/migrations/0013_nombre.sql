-- 1.22 · Nombre obligatorio y apodo opcional (04/12/2026).
-- Desde ahora el campo `nickname` de fichas y cuentas guarda el NOMBRE (lo
-- que se muestra en toda la app) y el apodo va aparte: `full_name` en la
-- ficha y `alias` en la cuenta. Las filas cambiadas reciben un seq nuevo y
-- una fecha de cambio nueva: los teléfonos las vuelven a bajar y lo que
-- suban con datos de antes queda descartado (más antiguo).
-- Se ejecuta UNA sola vez (npm.cmd run db:nombre).

ALTER TABLE accounts ADD COLUMN alias TEXT;

-- 1) Fichas con nombre completo: ese nombre pasa a ser el nombre de la ficha
--    y el apodo de antes queda como apodo.
UPDATE sync_rows SET
  data = json_set(data,
    '$.nickname', trim(json_extract(data, '$.full_name')),
    '$.full_name', CASE WHEN lower(trim(json_extract(data, '$.full_name'))) = lower(trim(json_extract(data, '$.nickname')))
                        THEN NULL ELSE json_extract(data, '$.nickname') END,
    '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  -- Mayor que todos los actuales y distinto para cada fila.
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'players' AND deleted = 0 AND data IS NOT NULL
  AND trim(COALESCE(json_extract(data, '$.full_name'), '')) <> '';

-- 2) Fichas vinculadas cuya cuenta usaba otro apodo (p. ej. la ficha se
--    llama "Javier" y la cuenta "Gordito"): el de la cuenta pasa a ser el
--    apodo de la ficha.
UPDATE sync_rows SET
  data = json_set(data,
    '$.full_name', (SELECT trim(a.nickname) FROM accounts a
                     WHERE a.community_id = sync_rows.community_id AND a.player_id = sync_rows.id LIMIT 1),
    '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'players' AND deleted = 0 AND data IS NOT NULL
  AND trim(COALESCE(json_extract(data, '$.full_name'), '')) = ''
  AND EXISTS (SELECT 1 FROM accounts a
               WHERE a.community_id = sync_rows.community_id AND a.player_id = sync_rows.id
                 AND trim(COALESCE(a.nickname, '')) <> ''
                 AND lower(trim(a.nickname)) <> lower(trim(COALESCE(json_extract(sync_rows.data, '$.nickname'), ''))));

-- 3) Cuentas vinculadas: nombre y apodo, los de su ficha.
UPDATE accounts SET
  alias = (SELECT json_extract(s.data, '$.full_name') FROM sync_rows s
            WHERE s.community_id = accounts.community_id AND s.tbl = 'players' AND s.id = accounts.player_id),
  nickname = (SELECT trim(json_extract(s.data, '$.nickname')) FROM sync_rows s
               WHERE s.community_id = accounts.community_id AND s.tbl = 'players' AND s.id = accounts.player_id),
  updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
WHERE player_id IS NOT NULL
  AND EXISTS (SELECT 1 FROM sync_rows s
               WHERE s.community_id = accounts.community_id AND s.tbl = 'players' AND s.id = accounts.player_id
                 AND s.deleted = 0 AND s.data IS NOT NULL
                 AND trim(COALESCE(json_extract(s.data, '$.nickname'), '')) <> '');
