import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.js';
import { makeD1 } from './d1_shim.mjs';

async function setup() {
  const state = { now: Date.UTC(2026, 10, 20, 12) };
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
  const account = async (username, email, nickname = username, phone) => {
    const r = await call('POST', '/v1/auth/register', { username, email, password: 'clave1234', nickname, phone });
    const v = await call('POST', '/v1/auth/verify', { email, code: r.data.devCode });
    return v.data.session;
  };
  const admin = await account('lachy', 'lachy@gmail.com');
  const org = await account('org', 'org@gmail.com');
  const org2 = await account('org2', 'org2@gmail.com');
  const player = await account('jug', 'jug@gmail.com', 'Jugador Uno', '55512345');
  await call('POST', `/v1/admin/accounts/${org.account.id}/role`, { role: 'organizer' }, admin.token);
  // Un solo organizador por comunidad: org2 se queda como jugador.
  const second = await call('POST', `/v1/admin/accounts/${org2.account.id}/role`, { role: 'organizer' }, admin.token);
  assert.equal(second.status, 400);
  assert.match(second.data.error, /Ya hay un organizador/);
  return { call, state, admin, org, org2, player };
}

const pull = async (call, token) => (await call('GET', '/v1/sync/pull?since=0', null, token)).data.rows;

test('organizador: ve las cuentas y gestiona solo las de jugadores', async () => {
  const { call, admin, org, org2, player } = await setup();
  const list = await call('GET', '/v1/admin/accounts', null, org.token);
  assert.equal(list.status, 200);
  assert.equal(list.data.accounts.length, 4);

  // Jugador: no.
  assert.equal((await call('GET', '/v1/admin/accounts', null, player.token)).status, 403);

  // Cuentas de jugador: confirmar, código, vincular, borrar.
  const p = player.account.id;
  assert.equal((await call('POST', `/v1/admin/accounts/${p}/verify`, {}, org.token)).status, 200);
  const code = await call('POST', `/v1/admin/accounts/${p}/reset-code`, {}, org.token);
  assert.equal(code.status, 200);
  assert.ok(code.data.code);

  // No puede tocar al administrador ni darse otro rol; sí dar y quitar
  // árbitro y ayudante a los jugadores, pero no organizador.
  for (const what of ['verify', 'reset-code', 'delete']) {
    const r = await call('POST', `/v1/admin/accounts/${admin.account.id}/${what}`, {}, org.token);
    assert.equal(r.status, 403, what);
  }
  assert.equal((await call('POST', `/v1/admin/accounts/${admin.account.id}/player`, { playerId: 'x' }, org.token)).status, 403);
  assert.equal((await call('POST', `/v1/admin/accounts/${p}/role`, { role: 'organizer' }, org.token)).status, 403);
  for (const role of ['judge', 'helper', 'player']) {
    const r = await call('POST', `/v1/admin/accounts/${p}/role`, { role }, org.token);
    assert.equal(r.status, 200, role);
    assert.equal(r.data.account.role, role);
  }
  // Árbitro: lo sigue gestionando (cuenta, ficha).
  await call('POST', `/v1/admin/accounts/${org2.account.id}/role`, { role: 'judge' }, org.token);
  assert.equal((await call('POST', `/v1/admin/accounts/${org2.account.id}/verify`, {}, org.token)).status, 200);
  // El árbitro no gestiona cuentas.
  const j = (await call('POST', '/v1/auth/login', { identifier: 'org2', password: 'clave1234' })).data.session;
  assert.equal((await call('GET', '/v1/admin/accounts', null, j.token)).status, 403);

  const del = await call('POST', `/v1/admin/accounts/${p}/delete`, {}, org.token);
  assert.equal(del.status, 200);
  assert.equal((await call('GET', '/v1/admin/accounts', null, org.token)).data.accounts.length, 3);
});

test('vincular: la ficha toma el apodo y el teléfono de la cuenta', async () => {
  const { call, admin, org, player } = await setup();
  await call('POST', '/v1/sync/push', {
    rows: [{ t: 'players', id: 'p1', changedAt: 100, data: { id: 'p1', nickname: 'Viejo', phone: null } }],
  }, admin.token);
  const r = await call('POST', `/v1/admin/accounts/${player.account.id}/player`, { playerId: 'p1' }, org.token);
  assert.equal(r.status, 200);
  assert.equal(r.data.account.playerId, 'p1');
  const p1 = (await pull(call, admin.token)).find((x) => x.id === 'p1');
  assert.equal(p1.data.nickname, 'Jugador Uno');
  assert.equal(p1.data.phone, '55512345');
  assert.equal(typeof p1.data.updated_at, 'string');

  // La ficha se edita en el teléfono del organizador: la cuenta la sigue.
  await call('POST', '/v1/sync/push', {
    rows: [{ t: 'players', id: 'p1', changedAt: Date.UTC(2026, 10, 21), data: { id: 'p1', nickname: 'J1', phone: '55599999' } }],
  }, admin.token);
  const me = await call('GET', '/v1/me', null, player.token);
  assert.equal(me.data.account.nickname, 'J1');
  assert.equal(me.data.account.phone, '55599999');
});

test('vincular sin teléfono en la cuenta: la cuenta toma el de la ficha', async () => {
  const { call, admin } = await setup();
  const r0 = await call('POST', '/v1/auth/register', { username: 'sin', email: 'sin@gmail.com', password: 'clave1234', nickname: 'Sin Tel' });
  await call('POST', '/v1/auth/verify', { email: 'sin@gmail.com', code: r0.data.devCode });
  const acc = (await call('GET', '/v1/admin/accounts', null, admin.token)).data.accounts.find((a) => a.username === 'sin');
  await call('POST', '/v1/sync/push', {
    rows: [{ t: 'players', id: 'p2', changedAt: 100, data: { id: 'p2', nickname: 'Otro', phone: '5551111' } }],
  }, admin.token);
  const r = await call('POST', `/v1/admin/accounts/${acc.id}/player`, { playerId: 'p2' }, admin.token);
  assert.equal(r.data.account.phone, '5551111');
  const p2 = (await pull(call, admin.token)).find((x) => x.id === 'p2');
  assert.equal(p2.data.nickname, 'Sin Tel');
  assert.equal(p2.data.phone, '5551111');
});
