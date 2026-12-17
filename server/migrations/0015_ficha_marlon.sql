-- 14/12/2026 · Ficha equivocada de Marlon.
-- El Marlon nuevo (cuenta creada hace unos días; su único torneo es el
-- Torneo #11 · T4 2026 del 13/12, con Gladiator Beast) quedó vinculado a la
-- ficha "Marlon" de otro jugador (torneos #2 del 11/10, 30/10 y 11/11). Al
-- vincular, esa ficha tomó el nombre de la cuenta ("MARLON") y su inscripción,
-- partidas, puntos y lista del 13/12 quedaron a nombre del otro Marlon.
-- Arreglo:
--   1) Ficha nueva para el Marlon nuevo, con los datos que tiene ahora la
--      ficha (nombre, apodo, teléfono, Konami ID que vinieron de su cuenta).
--   2) Lo del 13/12 (inscripción, partidas, puntos, lista, penalizaciones,
--      solicitud y reportes) pasa a la ficha nueva.
--   3) La ficha de siempre vuelve a como estaba el 05/12 (copia de ese día):
--      "Marlon", sin apodo, teléfono ni Konami ID.
--   4) La cuenta del Marlon nuevo queda vinculada a la ficha nueva.
-- Todo con seq nuevo: los teléfonos lo bajan solos.
-- Antes: npm.cmd run backup y npm.cmd run db:marlon:ver. Se puede repetir.
-- Ids: ficha de siempre 01a12b80-c669-7456-b330-8ef65da8d0b5,
--      ficha nueva      01a272c0-a8be-711f-811f-90898b7a6b8c,
--      torneo del 13/12 01a26cd5-e2c6-7af4-987a-9dc9ce9b1308.

-- 1) Ficha nueva (copia de la actual con otro id).
INSERT INTO sync_rows (community_id, tbl, id, data, deleted, changed_at, seq, owner_id, updated_by, received_at, tournament_id, player_id)
SELECT community_id, 'players', '01a272c0-a8be-711f-811f-90898b7a6b8c',
       json_set(data, '$.id', '01a272c0-a8be-711f-811f-90898b7a6b8c',
                      '$.created_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
                      '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
                      '$.notes', NULL, '$.deleted_at', NULL),
       0, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER),
       (SELECT MAX(seq) FROM sync_rows) + 1,
       owner_id, updated_by, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER), NULL, NULL
FROM sync_rows
WHERE tbl = 'players' AND id = '01a12b80-c669-7456-b330-8ef65da8d0b5'
  AND NOT EXISTS (SELECT 1 FROM sync_rows WHERE tbl = 'players' AND id = '01a272c0-a8be-711f-811f-90898b7a6b8c');

-- 2a) Inscripción, puntos, lista y penalizaciones del 13/12.
UPDATE sync_rows SET
  data = json_set(data, '$.player_id', '01a272c0-a8be-711f-811f-90898b7a6b8c',
                        '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  player_id = '01a272c0-a8be-711f-811f-90898b7a6b8c',
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl IN ('tournament_players', 'season_results', 'deck_lists', 'penalties')
  AND tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308'
  AND json_extract(data, '$.player_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5';

-- 2b) Partidas del 13/12 (su lado de la mesa).
UPDATE sync_rows SET
  data = json_set(data,
    '$.player1_id', CASE WHEN json_extract(data, '$.player1_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5'
                         THEN '01a272c0-a8be-711f-811f-90898b7a6b8c' ELSE json_extract(data, '$.player1_id') END,
    '$.player2_id', CASE WHEN json_extract(data, '$.player2_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5'
                         THEN '01a272c0-a8be-711f-811f-90898b7a6b8c' ELSE json_extract(data, '$.player2_id') END,
    '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + rowid + 1
WHERE tbl = 'matches' AND tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308'
  AND ('01a12b80-c669-7456-b330-8ef65da8d0b5' IN (json_extract(data, '$.player1_id'), json_extract(data, '$.player2_id')));

-- 2c) Solicitud de inscripción y reportes de mesa del 13/12.
UPDATE registrations SET player_id = '01a272c0-a8be-711f-811f-90898b7a6b8c'
WHERE tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308' AND player_id = '01a12b80-c669-7456-b330-8ef65da8d0b5';
UPDATE play_actions SET player_id = '01a272c0-a8be-711f-811f-90898b7a6b8c'
WHERE tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308' AND player_id = '01a12b80-c669-7456-b330-8ef65da8d0b5';
UPDATE play_actions SET target_player = '01a272c0-a8be-711f-811f-90898b7a6b8c'
WHERE tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308' AND target_player = '01a12b80-c669-7456-b330-8ef65da8d0b5';

-- 3) La ficha de siempre, como estaba.
UPDATE sync_rows SET
  data = json_set(data, '$.nickname', 'Marlon', '$.full_name', NULL, '$.phone', NULL, '$.konami_id', NULL,
                        '$.updated_at', strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  changed_at = max(changed_at + 1, CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)),
  seq = (SELECT MAX(seq) FROM sync_rows) + 1
WHERE tbl = 'players' AND id = '01a12b80-c669-7456-b330-8ef65da8d0b5'
  AND EXISTS (SELECT 1 FROM sync_rows WHERE tbl = 'players' AND id = '01a272c0-a8be-711f-811f-90898b7a6b8c');

-- 4) La cuenta, a la ficha nueva.
UPDATE accounts SET player_id = '01a272c0-a8be-711f-811f-90898b7a6b8c',
  updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
WHERE player_id = '01a12b80-c669-7456-b330-8ef65da8d0b5'
  AND EXISTS (SELECT 1 FROM sync_rows WHERE tbl = 'players' AND id = '01a272c0-a8be-711f-811f-90898b7a6b8c');
