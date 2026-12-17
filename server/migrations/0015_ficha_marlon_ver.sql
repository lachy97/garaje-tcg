-- 14/12/2026 · Solo consulta (no cambia nada): la ficha "Marlon" de siempre
-- (torneos #2, 30/10 y 11/11) quedó vinculada a la cuenta del Marlon nuevo,
-- que solo jugó el Torneo #11 · T4 2026 (13/12) con Gladiator Beast.
-- npm.cmd run db:marlon:ver

-- Ficha y cuenta vinculada (solo usuario y rol).
SELECT s.id, json_extract(s.data, '$.nickname') AS nombre,
       (SELECT a.username || ' (' || a.role || ')' FROM accounts a WHERE a.player_id = s.id) AS cuenta
FROM sync_rows s
WHERE s.tbl = 'players' AND s.id IN ('01a12b80-c669-7456-b330-8ef65da8d0b5', '01a272c0-a8be-711f-811f-90898b7a6b8c');

-- Filas del 13/12 a nombre de cada ficha.
SELECT s.tbl AS tabla,
       SUM(json_extract(s.data, '$.player_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5'
           OR json_extract(s.data, '$.player1_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5'
           OR json_extract(s.data, '$.player2_id') = '01a12b80-c669-7456-b330-8ef65da8d0b5') AS ficha_vieja,
       SUM(json_extract(s.data, '$.player_id') = '01a272c0-a8be-711f-811f-90898b7a6b8c'
           OR json_extract(s.data, '$.player1_id') = '01a272c0-a8be-711f-811f-90898b7a6b8c'
           OR json_extract(s.data, '$.player2_id') = '01a272c0-a8be-711f-811f-90898b7a6b8c') AS ficha_nueva
FROM sync_rows s
WHERE s.deleted = 0 AND s.tournament_id = '01a26cd5-e2c6-7af4-987a-9dc9ce9b1308'
GROUP BY s.tbl;
