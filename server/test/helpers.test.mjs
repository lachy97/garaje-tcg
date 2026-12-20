import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.js';
import { makeD1 } from './d1_shim.mjs';

// Rol Ayudante (1.20): juez de todos los torneos en juego de la comunidad,
// puede jugarlos, como mucho 2 por comunidad.
async function setup() {
  const env = { DB: makeD1(), ADMIN_EMAIL: 'lachy@gmail.com', DEV_CODES: '1' };
  const opts = { now: () => Date.UTC(2026, 10, 24, 12), iterations: 1000 };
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
  const account = async (username) => {
    const email = `${username}@gmail.com`;
    const r = await call('POST', '/v1/auth/register', { username, email, password: 'clave1234', nickname: username });
    return (await call('POST', '/v1/auth/verify', { email, code: r.data.devCode })).data.session;
  };
  const admin = await account('lachy');
  const org = await account('org');
  const ayu = await account('ayu');
  const ana = await account('ana');
  const leo = await account('leo');
  const eva = await account('eva');
  await call('POST', `/v1/admin/accounts/${org.account.id}/role`, { role: 'organizer' }, admin.token);
  await call('POST', `/v1/admin/accounts/${ayu.account.id}/player`, { playerId: 'py' }, admin.token);
  await call('POST', `/v1/admin/accounts/${ana.account.id}/player`, { playerId: 'pa' }, admin.token);
  const r = (t, id, data) => ({ t, id, changedAt: 1, data: { id, ...data } });
  await call('POST', '/v1/sync/push', {
    rows: [
      r('tournaments', 't1', { status: 'swiss' }),
      r('tournaments', 't2', { status: 'draft', online_registration: 1 }),
      r('tournament_players', 'e1', { tournament_id: 't1', player_id: 'pa', deck_id: 'dA' }),
      r('tournament_players', 'e2', { tournament_id: 't1', player_id: 'pb', deck_id: 'dB' }),
      r('tournament_players', 'e3', { tournament_id: 't1', player_id: 'py', deck_id: 'dY' }),
      r('tournament_players', 'e4', { tournament_id: 't1', player_id: 'pc', deck_id: 'dC' }),
      r('matches', 'm1', { tournament_id: 't1', player1_id: 'pa', player2_id: 'pb', deck1_id: 'dA', deck2_id: 'dB', result: 'pending', is_bye: 0 }),
      r('matches', 'm2', { tournament_id: 't1', player1_id: 'py', player2_id: 'pc', deck1_id: 'dY', deck2_id: 'dC', result: 'pending', is_bye: 0 }),
    ],
  }, org.token);
  return { call, admin, org, ayu, ana, leo, eva };
}

test('ayudante: lo asigna el organizador, sin límite', async () => {
  const { call, org, ayu, ana, leo, eva } = await setup();
  for (const a of [ayu, ana, leo, eva]) {
    const r = await call('POST', `/v1/admin/accounts/${a.account.id}/role`, { role: 'helper' }, org.token);
    assert.equal(r.status, 200);
    assert.equal(r.data.account.role, 'helper');
  }
  assert.equal((await call('POST', `/v1/admin/accounts/${ana.account.id}/role`, { role: 'player' }, org.token)).status, 200);
});

test('ayudante: confirma resultados en los torneos en juego (no su mesa) y no ve mazos ajenos si juega', async () => {
  const { call, org, ayu } = await setup();
  await call('POST', `/v1/admin/accounts/${ayu.account.id}/role`, { role: 'helper' }, org.token);
  // Juez de todos los torneos en juego (no de los que están en inscripción).
  assert.deepEqual((await call('GET', '/v1/me/judging', null, ayu.token)).data.tournaments, ['t1']);
  assert.equal((await call('GET', '/v1/play?tournament=t1', null, ayu.token)).status, 200);

  // Otra mesa: sí. La suya: no.
  let r = await call('POST', '/v1/play/judge-result', { tournamentId: 't1', matchId: 'm1', g1: 2, gd: 0, g2: 0 }, ayu.token);
  assert.equal(r.status, 200);
  r = await call('POST', '/v1/play/judge-result', { tournamentId: 't1', matchId: 'm2', g1: 2, gd: 0, g2: 0 }, ayu.token);
  assert.equal(r.status, 403);
  // Solo resultados: ni penalizaciones ni tiempo extra (eso es del árbitro).
  assert.equal((await call('POST', '/v1/play/penalty', { tournamentId: 't1', playerId: 'pb', penalty: 'warning' }, ayu.token)).status, 403);
  assert.equal((await call('POST', '/v1/play/extension', { tournamentId: 't1', matchId: 'm1', minutes: 5 }, ayu.token)).status, 403);

  // Juega t1: ve el torneo entero, pero sin los mazos de los demás.
  const rows = (await call('GET', '/v1/sync/pull?since=0', null, ayu.token)).data.rows;
  assert.equal(rows.find((x) => x.id === 'e2').data.deck_id, null);
  assert.equal(rows.find((x) => x.id === 'e3').data.deck_id, 'dY');
  assert.equal(rows.find((x) => x.id === 'm1').data.deck1_id, null);
  assert.equal(rows.find((x) => x.id === 'm2').data.deck1_id, 'dY');
  assert.equal(rows.find((x) => x.id === 'm2').data.deck2_id, null);
});

test('hora de la comunidad (Cuba): verano, invierno y la excepción 2026-2027', async () => {
  const { communityWallToMs, communityOffsetMinutes } = await import('../src/rules.js');
  const iso = (s) => new Date(communityWallToMs(s)).toISOString();
  assert.equal(iso('2026-07-01T14:00:00.000Z'), '2026-07-01T18:00:00.000Z'); // verano
  assert.equal(iso('2026-01-10T14:00:00.000Z'), '2026-01-10T19:00:00.000Z'); // invierno
  assert.equal(iso('2026-12-20T11:00:00.000 -05:00'), '2026-12-20T15:00:00.000Z'); // sin atrasar en nov. 2026
  assert.equal(iso('2027-12-01T14:00:00.000Z'), '2027-12-01T19:00:00.000Z'); // de vuelta a UTC-5
  assert.equal(communityOffsetMinutes(Date.UTC(2026, 2, 8, 4, 59)), -300);
  assert.equal(communityOffsetMinutes(Date.UTC(2026, 2, 8, 5, 0)), -240);
  assert.equal(communityWallToMs('basura'), null);
});
