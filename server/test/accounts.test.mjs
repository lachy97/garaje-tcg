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

test('nombre obligatorio y apodo opcional: registro, vincular y /v1/me/profile (1.22)', async () => {
  const { call, admin, org } = await setup();
  // Registro con apodo.
  const r = await call('POST', '/v1/auth/register', {
    username: 'javi', email: 'javi@gmail.com', password: 'clave1234', nickname: 'Javier', alias: 'Gordito',
  });
  assert.equal(r.status, 200);
  const s = (await call('POST', '/v1/auth/verify', { email: 'javi@gmail.com', code: r.data.devCode })).data.session;
  assert.equal(s.account.nickname, 'Javier');
  assert.equal(s.account.alias, 'Gordito');
  // Sin nombre: no.
  assert.equal((await call('POST', '/v1/me/profile', { nickname: ' ' }, s.token)).status, 400);
  // Sin ficha: cambia solo la cuenta.
  assert.equal((await call('POST', '/v1/me/profile', { nickname: 'Javier P', alias: 'Gordo' }, s.token)).status, 200);
  let me = (await call('GET', '/v1/me', null, s.token)).data.account;
  assert.equal(me.nickname, 'Javier P');
  assert.equal(me.alias, 'Gordo');
  // Al vincular, la ficha toma nombre y apodo.
  await call('POST', '/v1/sync/push', {
    rows: [{ t: 'players', id: 'pj', changedAt: 100, data: { id: 'pj', nickname: 'Viejo', full_name: null } }],
  }, admin.token);
  await call('POST', `/v1/admin/accounts/${s.account.id}/player`, { playerId: 'pj' }, org.token);
  let pj = (await pull(call, admin.token)).find((x) => x.id === 'pj');
  assert.equal(pj.data.nickname, 'Javier P');
  assert.equal(pj.data.full_name, 'Gordo');
  // Con ficha: cambia la ficha y la cuenta; el apodo lo ve cualquiera.
  assert.equal((await call('POST', '/v1/me/profile', { nickname: 'Javier', alias: 'Gordito' }, s.token)).status, 200);
  pj = (await pull(call, s.token)).find((x) => x.id === 'pj');
  assert.equal(pj.data.nickname, 'Javier');
  assert.equal(pj.data.full_name, 'Gordito');
  me = (await call('GET', '/v1/me', null, s.token)).data.account;
  assert.equal(me.alias, 'Gordito');
});

test('cuentas por confirmar: el organizador y el admin las ven pasados 10 min (1.22)', async () => {
  const { call, state, admin, org, player } = await setup();
  await call('POST', '/v1/auth/register', { username: 'nuevo', email: 'nuevo@gmail.com', password: 'clave1234', nickname: 'Nuevo' });
  // Recién creada: aún puede poner su código.
  assert.deepEqual((await call('GET', '/v1/admin/pending-accounts', null, org.token)).data.accounts, []);
  state.now += 11 * 60 * 1000;
  const list = (await call('GET', '/v1/admin/pending-accounts', null, org.token)).data.accounts;
  assert.equal(list.length, 1);
  assert.equal(list[0].username, 'nuevo');
  assert.equal((await call('GET', '/v1/admin/pending-accounts', null, admin.token)).data.accounts.length, 1);
  assert.equal((await call('GET', '/v1/admin/pending-accounts', null, player.token)).status, 403);
  // Confirmada a mano: ya no sale.
  await call('POST', `/v1/admin/accounts/${list[0].id}/verify`, {}, org.token);
  assert.equal((await call('GET', '/v1/admin/pending-accounts', null, org.token)).data.accounts.length, 0);
});

test('cuenta nueva: "no jugué" crea su ficha al confirmar; "sí jugué" espera a que la vinculen (14/12)', async () => {
  const { call, admin, org } = await setup();
  // No jugó: ficha nueva con su nombre, apodo y teléfono, al confirmar el Gmail.
  const r = await call('POST', '/v1/auth/register', {
    username: 'nuevo', email: 'nuevo@gmail.com', password: 'clave1234', nickname: 'Pedro', alias: 'Pepe', phone: '55511111', playedBefore: false,
  });
  assert.equal(r.status, 200);
  const s = (await call('POST', '/v1/auth/verify', { email: 'nuevo@gmail.com', code: r.data.devCode })).data.session;
  assert.equal(s.account.playedBefore, false);
  assert.ok(s.account.playerId);
  const ficha = (await pull(call, admin.token)).find((x) => x.t === 'players' && x.id === s.account.playerId);
  assert.equal(ficha.data.nickname, 'Pedro');
  assert.equal(ficha.data.full_name, 'Pepe');
  assert.match(ficha.id, /^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab]/);

  // Sí jugó: sin ficha, y el organizador recibe el aviso para vincularla.
  const r2 = await call('POST', '/v1/auth/register', {
    username: 'viejo', email: 'viejo@gmail.com', password: 'clave1234', nickname: 'Marlon', playedBefore: true,
  });
  const s2 = (await call('POST', '/v1/auth/verify', { email: 'viejo@gmail.com', code: r2.data.devCode })).data.session;
  assert.equal(s2.account.playedBefore, true);
  assert.equal(s2.account.playerId, null);
  const pend = (await call('GET', '/v1/admin/pending-accounts', null, org.token)).data;
  assert.deepEqual(pend.toLink.map((a) => a.username), ['viejo']);

  // No aparece su ficha: el organizador le crea una nueva.
  const np = await call('POST', `/v1/admin/accounts/${s2.account.id}/new-player`, {}, org.token);
  assert.equal(np.status, 200);
  assert.ok(np.data.account.playerId);
  assert.equal((await call('POST', `/v1/admin/accounts/${s2.account.id}/new-player`, {}, org.token)).status, 409);
  assert.equal((await call('GET', '/v1/admin/pending-accounts', null, org.token)).data.toLink.length, 0);

  // Confirmada a mano por el organizador: también recibe su ficha.
  await call('POST', '/v1/auth/register', {
    username: 'manual', email: 'manual@gmail.com', password: 'clave1234', nickname: 'Manual', playedBefore: false,
  });
  const list = (await call('GET', '/v1/admin/accounts', null, org.token)).data.accounts;
  const m = list.find((a) => a.username === 'manual');
  const v = await call('POST', `/v1/admin/accounts/${m.id}/verify`, {}, org.token);
  assert.ok(v.data.account.playerId);
});
