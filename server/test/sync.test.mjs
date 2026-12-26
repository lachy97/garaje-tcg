import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.js';
import { makeD1 } from './d1_shim.mjs';

async function setup() {
  const state = { now: Date.UTC(2026, 10, 10, 12) };
  const env = { DB: makeD1(), ADMIN_EMAIL: 'lachy@gmail.com', DEV_CODES: '1' };
  const opts = { now: () => state.now, iterations: 1000 };
  const call = async (method, path, body, token) => {
    const res = await handle(
      new Request(`https://api.test${path}`, {
        method,
        headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: body ? JSON.stringify(body) : undefined,
      }),
      env,
      opts,
    );
    return { status: res.status, data: await res.json() };
  };
  const account = async (username, email) => {
    const r = await call('POST', '/v1/auth/register', { username, email, password: 'clave1234', nickname: username });
    const v = await call('POST', '/v1/auth/verify', { email, code: r.data.devCode });
    return v.data.session;
  };
  const admin = await account('lachy', 'lachy@gmail.com');
  const org = await account('org', 'org@gmail.com');
  const player = await account('jug', 'jug@gmail.com');
  await call('POST', `/v1/admin/accounts/${org.account.id}/role`, { role: 'organizer' }, admin.token);
  return { call, state, admin, org, player };
}

const row = (t, id, changedAt, data = { id, name: id }) => ({ t, id, changedAt, data });

test('subir, ganar el más reciente y bajar por seq', async () => {
  const { call, admin } = await setup();
  let r = await call('POST', '/v1/sync/push', {
    rows: [row('players', 'p1', 100, { id: 'p1', nickname: 'Leo' }), row('tournaments', 't1', 100)],
  }, admin.token);
  assert.equal(r.status, 200);
  assert.equal(r.data.accepted, 2);
  assert.equal(r.data.seq, 2);

  // Cambio más antiguo: se ignora.
  r = await call('POST', '/v1/sync/push', { rows: [row('players', 'p1', 50, { id: 'p1', nickname: 'Viejo' })] }, admin.token);
  assert.equal(r.data.accepted, 0);
  assert.equal(r.data.stale, 1);

  // Más reciente y borrado.
  r = await call('POST', '/v1/sync/push', {
    rows: [row('players', 'p1', 200, { id: 'p1', nickname: 'Leo B' }), { t: 'tournaments', id: 't1', changedAt: 300, deleted: true }],
  }, admin.token);
  assert.equal(r.data.accepted, 2);

  const all = await call('GET', '/v1/sync/pull?since=0', null, admin.token);
  assert.equal(all.data.rows.length, 2);
  const p1 = all.data.rows.find((x) => x.id === 'p1');
  assert.equal(p1.data.nickname, 'Leo B');
  const t1 = all.data.rows.find((x) => x.id === 't1');
  assert.equal(t1.deleted, true);
  assert.equal(t1.data, null);
  const after = await call('GET', `/v1/sync/pull?since=${p1.seq}`, null, admin.token);
  assert.deepEqual(after.data.rows.map((x) => x.id), t1.seq > p1.seq ? ['t1'] : []);

  const st = await call('GET', '/v1/sync/status', null, admin.token);
  assert.equal(st.data.tables.players.rows, 1);
  assert.equal(st.data.tables.tournaments.deleted, 1);
});

test('permisos: jugador no sube; organizador no pisa filas ajenas; admin sí', async () => {
  const { call, admin, org, player } = await setup();
  assert.equal((await call('POST', '/v1/sync/push', { rows: [] }, player.token)).status, 403);
  assert.equal((await call('POST', '/v1/sync/push', { rows: [] })).status, 401);

  await call('POST', '/v1/sync/push', { rows: [row('decks', 'd1', 10)] }, admin.token);
  const r = await call('POST', '/v1/sync/push', { rows: [row('decks', 'd1', 20), row('decks', 'd2', 20)] }, org.token);
  assert.equal(r.data.accepted, 1);
  assert.deepEqual(r.data.rejected, [{ t: 'decks', id: 'd1', reason: 'not_owner' }]);
  const r2 = await call('POST', '/v1/sync/push', { rows: [row('decks', 'd2', 30)] }, admin.token);
  assert.equal(r2.data.accepted, 1);
});

test('validación', async () => {
  const { call, admin } = await setup();
  const r = await call('POST', '/v1/sync/push', {
    rows: [{ t: 'accounts', id: 'x', changedAt: 1, data: {} }, { t: 'players', id: 'y', changedAt: 1 }, row('players', 'ok', 1)],
  }, admin.token);
  assert.equal(r.data.accepted, 1);
  assert.equal(r.data.rejected.length, 2);
  const big = await call('POST', '/v1/sync/push', { rows: Array.from({ length: 501 }, (_, i) => row('players', `p${i}`, 1)) }, admin.token);
  assert.equal(big.status, 400);
});

test('jugador: baja solo lo que puede ver', async () => {
  const { call, admin, player } = await setup();
  // Vincular la cuenta del jugador con su ficha p1.
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  const T = (id, status) => ({ t: 'tournaments', id, changedAt: 1, data: { id, status } });
  await call('POST', '/v1/sync/push', {
    rows: [
      { t: 'players', id: 'p1', changedAt: 1, data: { id: 'p1', nickname: 'Yo', phone: '555', full_name: 'Mi Nombre' } },
      { t: 'players', id: 'p2', changedAt: 1, data: { id: 'p2', nickname: 'Otro', phone: '666', full_name: 'Otro Nombre' } },
      { t: 'decks', id: 'd1', changedAt: 1, data: { id: 'd1', name: 'Goat' } },
      T('fin', 'finished'),
      T('vivo', 'swiss'),
      T('ajeno', 'swiss'),
      { t: 'tournament_players', id: 'tp1', changedAt: 1, data: { id: 'tp1', tournament_id: 'vivo', player_id: 'p1' } },
      { t: 'matches', id: 'm-fin', changedAt: 1, data: { id: 'm-fin', tournament_id: 'fin' } },
      { t: 'matches', id: 'm-vivo', changedAt: 1, data: { id: 'm-vivo', tournament_id: 'vivo' } },
      { t: 'matches', id: 'm-ajeno', changedAt: 1, data: { id: 'm-ajeno', tournament_id: 'ajeno' } },
      { t: 'penalties', id: 'pen-mia', changedAt: 1, data: { id: 'pen-mia', tournament_id: 'fin', player_id: 'p1' } },
      { t: 'penalties', id: 'pen-otro', changedAt: 1, data: { id: 'pen-otro', tournament_id: 'fin', player_id: 'p2' } },
    ],
  }, admin.token);

  // El jugador recarga su cuenta (ahora con ficha) y baja.
  let r = await call('GET', '/v1/sync/pull?since=0', null, player.token);
  assert.equal(r.status, 200);
  const ids = r.data.rows.map((x) => x.id).sort();
  // Los torneos en juego los ve toda la comunidad (1.21), también el ajeno.
  assert.deepEqual(ids, ['ajeno', 'd1', 'fin', 'm-ajeno', 'm-fin', 'm-vivo', 'p1', 'p2', 'pen-mia', 'tp1', 'vivo'].sort());
  const p2 = r.data.rows.find((x) => x.id === 'p2');
  assert.equal(p2.data.nickname, 'Otro');
  assert.equal(p2.data.phone, null);
  assert.equal(p2.data.full_name, 'Otro Nombre'); // el apodo es público (1.22)
  assert.equal(r.data.rows.find((x) => x.id === 'p1').data.phone, '555');

  // Sin cambios: nada.
  const since = r.data.seq;
  r = await call('GET', `/v1/sync/pull?since=${since}`, null, player.token);
  assert.equal(r.data.rows.length, 0);

  // El torneo ajeno termina: llega entero (aunque sus filas sean anteriores).
  await call('POST', '/v1/sync/push', { rows: [T('ajeno', 'finished')].map((x) => ({ ...x, changedAt: 5 })) }, admin.token);
  r = await call('GET', `/v1/sync/pull?since=${since}`, null, player.token);
  assert.deepEqual(r.data.rows.map((x) => x.id).sort(), ['ajeno', 'm-ajeno']);

  // El administrador baja todo sin filtrar.
  const all = await call('GET', '/v1/sync/pull?since=0', null, admin.token);
  assert.equal(all.data.rows.length, 12);
  assert.equal(all.data.rows.find((x) => x.id === 'p2').data.phone, '666');
});

test('privacidad: cover y notas solo para quien lleva el torneo; el organizador ve teléfonos', async () => {
  const { call, admin, org, player } = await setup();
  // El jugador tiene ficha p1; el torneo t1 (terminado) es del organizador.
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  await call('POST', '/v1/sync/push', {
    rows: [
      row('players', 'p1', 1, { id: 'p1', nickname: 'Jug', phone: '5551' }),
      row('players', 'p2', 1, { id: 'p2', nickname: 'Otro', phone: '5552' }),
      row('tournaments', 't1', 1, { id: 't1', name: 'T1', status: 'finished', notes: 'secreto' }),
      row('tournament_players', 'e1', 1, { id: 'e1', tournament_id: 't1', player_id: 'p1', paid: 1 }),
      row('penalties', 'pen2', 1, { id: 'pen2', tournament_id: 't1', player_id: 'p2', reason: 'x' }),
    ],
  }, org.token);
  // Torneo de otro (admin), en juego, donde no está nadie.
  await call('POST', '/v1/sync/push', {
    rows: [row('tournaments', 't9', 2, { id: 't9', name: 'T9', status: 'swiss', notes: 'privado' })],
  }, admin.token);

  const pj = (await call('GET', '/v1/sync/pull?since=0', null, player.token)).data.rows;
  const t1 = pj.find((x) => x.id === 't1');
  assert.ok(!('notes' in t1.data), 'sin notas del organizador');
  assert.ok(!('paid' in pj.find((x) => x.id === 'e1').data), 'sin cover');
  assert.equal(pj.find((x) => x.id === 'p2').data.phone, null);
  assert.equal(pj.find((x) => x.id === 'p1').data.phone, '5551', 'lo suyo sí');
  assert.ok(!pj.some((x) => x.id === 'pen2'), 'penalizaciones ajenas no');

  const og = (await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows;
  assert.equal(og.find((x) => x.id === 't1').data.notes, 'secreto', 'su torneo completo');
  assert.equal(og.find((x) => x.id === 'e1').data.paid, 1);
  assert.ok(og.some((x) => x.id === 'pen2'));
  assert.equal(og.find((x) => x.id === 'p2').data.phone, '5552', 'el organizador ve teléfonos');
  assert.ok(!og.some((x) => x.id === 't9'), 'torneos en juego de otros no');

  const ad = (await call('GET', '/v1/sync/pull?since=0', null, admin.token)).data.rows;
  assert.equal(ad.find((x) => x.id === 't9').data.notes, 'privado');
});

test('listas de mazo: solo arquetipo o al terminar', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  const push = (rows) => call('POST', '/v1/sync/push', { rows }, org.token);
  await push([
    row('tournaments', 'ta', 1, { id: 'ta', status: 'finished', list_visibility: 'archetype' }),
    row('tournaments', 'tb', 1, { id: 'tb', status: 'topCut', list_visibility: 'after' }),
    row('tournament_players', 'ea', 1, { id: 'ea', tournament_id: 'ta', player_id: 'p1' }),
    row('tournament_players', 'eb', 1, { id: 'eb', tournament_id: 'tb', player_id: 'p1' }),
    row('deck_lists', 'la', 1, { id: 'la', tournament_id: 'ta', player_id: 'p2' }),
    row('deck_lists', 'lb', 1, { id: 'lb', tournament_id: 'tb', player_id: 'p2' }),
  ]);
  let rows = (await call('GET', '/v1/sync/pull?since=0', null, player.token)).data;
  assert.ok(!rows.rows.some((x) => x.t === 'deck_lists'), 'ninguna lista todavía');
  // Termina el torneo "al terminar": llegan sus listas.
  await push([row('tournaments', 'tb', 2, { id: 'tb', status: 'finished', list_visibility: 'after' })]);
  rows = (await call('GET', `/v1/sync/pull?since=${rows.seq}`, null, player.token)).data;
  assert.ok(rows.rows.some((x) => x.id === 'lb'));
  assert.ok(!rows.rows.some((x) => x.id === 'la'));
});

test('lecturas: no se completa otra vez un torneo que ya se veía', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  const push = (rows) => call('POST', '/v1/sync/push', { rows }, org.token);
  const pull = async (since, extra = '') => (await call('GET', `/v1/sync/pull?since=${since}${extra}`, null, player.token)).data;
  await push([
    row('tournaments', 'tv', 1, { id: 'tv', status: 'swiss' }),
    row('tournament_players', 'ev', 1, { id: 'ev', tournament_id: 'tv', player_id: 'p1', created_at: 1000, updated_at: 1000 }),
    row('matches', 'mv', 1, { id: 'mv', tournament_id: 'tv', player1_id: 'p1', player2_id: 'p2' }),
  ]);
  const first = await pull(0, '&boot=1');
  assert.ok(first.rows.some((x) => x.id === 'mv'), 'inscrito: ve sus partidas');
  // Cambia el torneo (otra ronda) y su puesto: no se reenvía la partida vieja.
  await push([
    row('tournaments', 'tv', 2, { id: 'tv', status: 'swiss', current_round: 2 }),
    row('tournament_players', 'ev', 2, { id: 'ev', tournament_id: 'tv', player_id: 'p1', swiss_position: 3, created_at: 1000, updated_at: 1000 + 3600e3 }),
  ]);
  const next = await pull(first.seq);
  assert.deepEqual(next.rows.map((x) => x.id).sort(), ['ev', 'tv']);

  // Lo inscriben en otro torneo ya empezado: le llega entero.
  await push([
    row('tournaments', 'tw', 1, { id: 'tw', status: 'swiss' }),
    row('matches', 'mw', 1, { id: 'mw', tournament_id: 'tw', player1_id: 'p3', player2_id: 'p4' }),
  ]);
  // Torneo en juego: lo ve aunque no esté inscrito (1.21).
  const mid = await pull(next.seq);
  assert.ok(mid.rows.some((x) => x.id === 'mw'), 'en juego: lo ve toda la comunidad');
  await push([row('tournament_players', 'ew', 1, { id: 'ew', tournament_id: 'tw', player_id: 'p1', created_at: 5000, updated_at: 5000 })]);
  const late = await pull(mid.seq);
  assert.ok(late.rows.some((x) => x.id === 'mw'), 'inscripción nueva: torneo completo');
  assert.ok(late.rows.some((x) => x.id === 'tw'));
});

test('mazos ocultos hasta que termina el torneo (salvo el propio)', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  const push = (rows) => call('POST', '/v1/sync/push', { rows }, org.token);
  const pull = async (since) => (await call('GET', `/v1/sync/pull?since=${since}`, null, player.token)).data;
  await push([
    row('tournaments', 'tm', 1, { id: 'tm', status: 'swiss', list_visibility: 'open' }),
    row('tournament_players', 'e1', 1, { id: 'e1', tournament_id: 'tm', player_id: 'p1', deck_id: 'dA', created_at: 1, updated_at: 1 }),
    row('tournament_players', 'e2', 1, { id: 'e2', tournament_id: 'tm', player_id: 'p2', deck_id: 'dB', created_at: 1, updated_at: 1 }),
    row('matches', 'mm', 1, { id: 'mm', tournament_id: 'tm', player1_id: 'p1', player2_id: 'p2', deck1_id: 'dA', deck2_id: 'dB' }),
    row('deck_lists', 'l1', 1, { id: 'l1', tournament_id: 'tm', player_id: 'p1', deck_id: 'dA' }),
    row('deck_lists', 'l2', 1, { id: 'l2', tournament_id: 'tm', player_id: 'p2', deck_id: 'dB' }),
  ]);
  const a = await pull(0);
  const by = (res, id) => res.rows.find((x) => x.id === id);
  assert.equal(by(a, 'e1').data.deck_id, 'dA', 'el suyo sí');
  assert.equal(by(a, 'e2').data.deck_id, null, 'el del rival no');
  assert.equal(by(a, 'mm').data.deck1_id, 'dA');
  assert.equal(by(a, 'mm').data.deck2_id, null);
  assert.ok(by(a, 'l1') && !by(a, 'l2'), 'solo su lista');
  // El organizador lo ve todo.
  const o = (await call('GET', '/v1/sync/pull?since=0', null, org.token)).data;
  assert.equal(by(o, 'e2').data.deck_id, 'dB');
  // Termina: llega todo.
  await push([row('tournaments', 'tm', 2, { id: 'tm', status: 'finished', list_visibility: 'open' })]);
  const b = await pull(a.seq);
  assert.equal(by(b, 'e2').data.deck_id, 'dB');
  assert.equal(by(b, 'mm').data.deck2_id, 'dB');
  assert.ok(by(b, 'l2'));
});

test('ficha: el jugador edita la suya; organizador y admin cualquiera', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', '/v1/sync/push', {
    rows: [
      row('players', 'p1', 1, { id: 'p1', nickname: 'Leo', notes: 'privado', updated_at: 1 }),
      row('players', 'p2', 1, { id: 'p2', nickname: 'Ana', updated_at: 1 }),
    ],
  }, org.token);
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  let r = await call('POST', '/v1/players/p1/profile', { nickname: 'Leo Z', phone: '5355', notes: 'hack' }, player.token);
  assert.equal(r.status, 200);
  assert.equal((await call('POST', '/v1/players/p2/profile', { nickname: 'X' }, player.token)).status, 403);
  assert.equal((await call('POST', '/v1/players/p1/profile', { nickname: ' ' }, player.token)).status, 400);
  const rows = (await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows;
  const p1 = rows.find((x) => x.id === 'p1').data;
  assert.equal(p1.nickname, 'Leo Z');
  assert.equal(p1.phone, '5355');
  assert.equal(p1.notes, 'privado', 'el jugador no toca las notas');
  assert.equal(typeof p1.updated_at, 'string', 'fecha como texto, igual que en la app');
  const me = await call('GET', '/v1/me', null, player.token);
  assert.equal(me.data.account.nickname, 'Leo Z');
  r = await call('POST', '/v1/players/p2/profile', { nickname: 'Ana B', notes: 'ok' }, org.token);
  assert.equal(r.status, 200);
  assert.equal((await call('POST', '/v1/players/p2/profile', { nickname: 'Ana C' }, admin.token)).status, 200);
});

test('listas del Top: cada jugador la suya; organizador y admin todas', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, admin.token);
  const push = (rows) => call('POST', '/v1/sync/push', { rows }, org.token);
  await push([
    row('tournaments', 'tf', 1, { id: 'tf', status: 'swiss', top_cut_size: 4 }),
    row('tournament_players', 'f1', 1, { id: 'f1', tournament_id: 'tf', player_id: 'p1', final_position: 2 }),
    row('tournament_players', 'f2', 1, { id: 'f2', tournament_id: 'tf', player_id: 'p2', final_position: 1 }),
    row('tournament_players', 'f9', 1, { id: 'f9', tournament_id: 'tf', player_id: 'p9', final_position: 9 }),
  ]);
  const list = (playerId, main = '1,2,3') => ({ tournamentId: 'tf', playerId, main, extra: '7', side: '', featuredCard: 2 });
  let r = await call('POST', '/v1/decklists', list('p1'), player.token);
  assert.equal(r.status, 400, 'aún no terminó');
  await push([row('tournaments', 'tf', 2, { id: 'tf', status: 'finished', top_cut_size: 4 })]);
  r = await call('POST', '/v1/decklists', list('p1'), player.token);
  assert.equal(r.status, 200);
  const first = r.data.id;
  assert.equal((await call('POST', '/v1/decklists', list('p2'), player.token)).status, 403, 'la de otro no');
  assert.equal((await call('POST', '/v1/decklists', list('p9'), org.token)).status, 400, 'fuera del Top');
  assert.equal((await call('POST', '/v1/decklists', list('p2'), org.token)).status, 200);
  assert.equal((await call('POST', '/v1/decklists', list('p2', '4,5'), admin.token)).status, 200);
  // Corregirla mantiene la misma fila.
  r = await call('POST', '/v1/decklists', list('p1', '9,9,9'), player.token);
  assert.equal(r.data.id, first);
  const rows = (await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows.filter((x) => x.t === 'deck_lists');
  assert.equal(rows.length, 2);
  const mine = rows.find((x) => x.data.player_id === 'p1').data;
  assert.equal(mine.main_deck, '9,9,9');
  assert.equal(mine.featured_card, 2);
  assert.match(mine.updated_at, /^\d{4}-\d\d-\d\dT/, 'fecha como texto, igual que en la app');
  assert.equal(typeof mine.created_at, 'string');
  assert.equal(rows.find((x) => x.data.player_id === 'p2').data.main_deck, '4,5');
});

test('admin renombra torneos (formato "Torneo #1 · T4 2026")', async () => {
  const { call, admin, org } = await setup();
  await call('POST', '/v1/sync/push', {
    rows: [row('tournaments', 'ta', 1, { id: 'ta', name: 'Torneo 15/11', status: 'finished' })],
  }, org.token);
  const items = [{ id: 'ta', name: 'Torneo #3 · T4 2026' }];
  assert.equal((await call('POST', '/v1/admin/tournaments/rename', { items }, org.token)).status, 403);
  const r = await call('POST', '/v1/admin/tournaments/rename', { items }, admin.token);
  assert.equal(r.data.renamed, 1);
  const rows = (await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows;
  const t = rows.find((x) => x.id === 'ta').data;
  assert.equal(t.name, 'Torneo #3 · T4 2026');
  assert.equal(t.status, 'finished', 'el resto no cambia');
});

test('no se aceptan copias de un mazo ni de la escala de puntos (13/12)', async () => {
  const { call, admin } = await setup();
  const deck = (id, name) => row('decks', id, 100, { id, game: 'ygo', name, normalized_name: name.toLowerCase(), deleted_at: null });
  let r = await call('POST', '/v1/sync/push', {
    rows: [deck('01a1-old', 'Blackwing'), row('points_scale_entries', '01a1-ps', 100, { id: '01a1-ps', top_cut_size: 8, position_from: 1, position_to: 1, points: 500 })],
  }, admin.token);
  assert.equal(r.data.accepted, 2);
  // Una base nueva sube el catálogo con ids nuevos (más modernos).
  r = await call('POST', '/v1/sync/push', {
    rows: [deck('01a2-new', 'Blackwing'), deck('01a2-otro', 'Mazo Nuevo'),
      row('points_scale_entries', '01a2-ps', 100, { id: '01a2-ps', top_cut_size: 8, position_from: 1, position_to: 1, points: 500 })],
  }, admin.token);
  assert.equal(r.data.accepted, 1);
  assert.deepEqual(r.data.rejected.map((x) => [x.id, x.reason]).sort(), [['01a2-new', 'duplicate'], ['01a2-ps', 'duplicate']]);
  // Cambiar el mazo de siempre sí se acepta.
  r = await call('POST', '/v1/sync/push', { rows: [{ ...deck('01a1-old', 'Blackwing'), changedAt: 200 }] }, admin.token);
  assert.equal(r.data.accepted, 1);
});

test('Mis listas: solo las ve su jugador (y el administrador), máximo 10 (16/12)', async () => {
  const { call, admin, org, player } = await setup();
  // Fichas y vínculo de las cuentas.
  await call('POST', '/v1/sync/push', {
    rows: [row('players', 'p-jug', 100, { id: 'p-jug', nickname: 'Jug' }), row('players', 'p-org', 100, { id: 'p-org', nickname: 'Org' })],
  }, admin.token);
  await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p-jug' }, admin.token);
  await call('POST', `/v1/admin/accounts/${org.account.id}/player`, { playerId: 'p-org' }, admin.token);

  // Sin nombre o vacía: no.
  assert.equal((await call('POST', '/v1/my-decks', { name: '', main: '1' }, player.token)).status, 400);
  assert.equal((await call('POST', '/v1/my-decks', { name: 'Vacía' }, player.token)).status, 400);
  const r = await call('POST', '/v1/my-decks', { name: 'Blackwing v1', deckId: 'd1', main: '1,1,2', extra: '9', side: '', featuredCard: 2, notes: 'anti Frog' }, player.token);
  assert.equal(r.status, 200);
  const id = r.data.id;

  const mine = (await call('GET', '/v1/sync/pull?since=0', null, player.token)).data.rows.filter((x) => x.t === 'player_decks');
  assert.equal(mine.length, 1);
  assert.equal(mine[0].data.name, 'Blackwing v1');
  assert.equal(mine[0].data.main_deck, '1,1,2');
  // El organizador no la ve; el administrador sí.
  assert.equal((await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows.filter((x) => x.t === 'player_decks').length, 0);
  assert.equal((await call('GET', '/v1/sync/pull?since=0', null, admin.token)).data.rows.filter((x) => x.t === 'player_decks').length, 1);
  assert.equal((await call('GET', '/v1/public/pull?since=0', null)).data.rows.filter((x) => x.t === 'player_decks').length, 0);

  // Otro no la edita ni la borra; no se sube por la sincronización.
  assert.equal((await call('POST', '/v1/my-decks', { id, name: 'Mía', main: '1' }, org.token)).status, 403);
  assert.equal((await call('POST', `/v1/my-decks/${id}/delete`, {}, org.token)).status, 403);
  const push = await call('POST', '/v1/sync/push', { rows: [row('player_decks', id, 999, { id, name: 'x' })] }, org.token);
  assert.equal(push.data.rejected[0].reason, 'invalid');

  // Editar la suya.
  assert.equal((await call('POST', '/v1/my-decks', { id, name: 'Blackwing v2', main: '1,2' }, player.token)).data.id, id);
  // Máximo 10.
  for (let i = 2; i <= 10; i++) {
    assert.equal((await call('POST', '/v1/my-decks', { name: `L${i}`, main: '1' }, player.token)).status, 200);
  }
  const over = await call('POST', '/v1/my-decks', { name: 'L11', main: '1' }, player.token);
  assert.equal(over.status, 400);
  assert.match(over.data.error, /10 listas/);
  // Borrar libera sitio.
  assert.equal((await call('POST', `/v1/my-decks/${id}/delete`, {}, player.token)).status, 200);
  assert.equal((await call('POST', '/v1/my-decks', { name: 'L11', main: '1' }, player.token)).status, 200);
  const after = (await call('GET', '/v1/sync/pull?since=0', null, player.token)).data.rows.filter((x) => x.t === 'player_decks');
  assert.equal(after.find((x) => x.id === id).deleted, true);
});

test('partidas oficiales fuera de torneo: las ve todo el mundo y las corrige cualquier organizador (26/12)', async () => {
  const { call, admin, org, player } = await setup();
  const s = { id: 'os1', name: 'Retos', day: '2026-12-28' };
  const m = { id: 'om1', session_id: 'os1', player1_id: 'p1', player2_id: 'p2', games1: 2, games_draw: 0, games2: 1 };
  const push = await call('POST', '/v1/sync/push', { rows: [row('official_sessions', 'os1', 10, s), row('official_matches', 'om1', 10, m)] }, admin.token);
  assert.equal(push.data.accepted, 2);
  // Jugador y visitante las reciben enteras.
  const pulled = (await call('GET', '/v1/sync/pull?since=0', null, player.token)).data.rows.filter((x) => x.t.startsWith('official_'));
  assert.equal(pulled.length, 2);
  assert.equal(pulled.find((x) => x.t === 'official_matches').data.games1, 2);
  assert.equal((await call('GET', '/v1/public/pull?since=0', null)).data.rows.filter((x) => x.t.startsWith('official_')).length, 2);
  assert.equal((await call('GET', '/v1/sync/pull?since=0', null, org.token)).data.rows.filter((x) => x.t.startsWith('official_')).length, 2);
  // Un organizador corrige una partida que subió el administrador.
  const fix = await call('POST', '/v1/sync/push', { rows: [row('official_matches', 'om1', 20, { ...m, games1: 0, games2: 2 })] }, org.token);
  assert.equal(fix.data.accepted, 1);
  // El jugador no sube nada.
  assert.equal((await call('POST', '/v1/sync/push', { rows: [row('official_matches', 'om2', 30, m)] }, player.token)).status, 403);
});
