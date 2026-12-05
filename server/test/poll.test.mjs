import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.js';
import { makeD1 } from './d1_shim.mjs';

test('/v1/poll: varias consultas y el latido en una sola petición', async () => {
  const env = { DB: makeD1(), ADMIN_EMAIL: 'lachy@gmail.com', DEV_CODES: '1' };
  const opts = { now: () => Date.UTC(2026, 10, 14, 12), iterations: 1000 };
  const call = async (method, path, body, token, device) => {
    const res = await handle(
      new Request(`https://api.test${path}`, {
        method,
        headers: {
          'content-type': 'application/json',
          ...(token ? { authorization: `Bearer ${token}` } : {}),
          ...(device ? { 'x-device-id': device } : {}),
        },
        body: body ? JSON.stringify(body) : undefined,
      }),
      env,
      opts,
    );
    return { status: res.status, data: await res.json() };
  };
  const reg = await call('POST', '/v1/auth/register', { username: 'org', email: 'org@gmail.com', password: 'clave1234', nickname: 'Org' });
  const org = (await call('POST', '/v1/auth/verify', { email: 'org@gmail.com', code: reg.data.devCode })).data.session;
  const reg2 = await call('POST', '/v1/auth/register', { username: 'lachy', email: 'lachy@gmail.com', password: 'clave1234', nickname: 'L' });
  const admin = (await call('POST', '/v1/auth/verify', { email: 'lachy@gmail.com', code: reg2.data.devCode })).data.session;
  await call('POST', `/v1/admin/accounts/${org.account.id}/role`, { role: 'organizer' }, admin.token);
  await call('POST', '/v1/sync/push', { rows: [{ t: 'tournaments', id: 't1', changedAt: 1, data: { id: 't1', name: 'T', status: 'swiss' } }] }, org.token, 'A');

  const r = await call('POST', '/v1/poll', {
    gets: ['v1/sync/pull?since=0', 'v1/me/judging', 'v1/play/todo', 'v1/registrations/todo', 'v1/play?tournament=otro', 'v1/nada'],
    beat: ['t1'],
  }, org.token, 'A');
  assert.equal(r.status, 200);
  assert.equal(r.data.results['v1/sync/pull?since=0'].status, 200);
  assert.ok(r.data.results['v1/sync/pull?since=0'].data.rows.some((x) => x.id === 't1'));
  assert.deepEqual(r.data.results['v1/me/judging'].data.tournaments, []);
  assert.equal(r.data.results['v1/play/todo'].status, 200);
  assert.equal(r.data.results['v1/nada'].status, 404);
  assert.equal(r.data.beat.controls[0].mine, true);

  // Visitante (sin cuenta): solo lo público.
  await call('POST', '/v1/sync/push', { rows: [
    { t: 'tournaments', id: 't2', changedAt: 2, data: { id: 't2', name: 'Terminado', status: 'finished' } },
    { t: 'players', id: 'p1', changedAt: 2, data: { id: 'p1', nickname: 'Ana', phone: '555', full_name: 'Ana P' } },
  ] }, org.token, 'A');
  const pub = await call('GET', '/v1/public/pull?since=0');
  assert.equal(pub.status, 200);
  const ids = pub.data.rows.map((x) => x.id);
  assert.ok(ids.includes('t2'));
  assert.ok(ids.includes('t1')); // en juego: lo ve toda la comunidad (1.21)
  const ana = pub.data.rows.find((x) => x.id === 'p1');
  assert.equal(ana.data.phone, null);
  assert.equal(ana.data.full_name, 'Ana P'); // el apodo es público (1.22)

  // Ficha creada por el administrador: el organizador la puede corregir.
  await call('POST', '/v1/sync/push', { rows: [{ t: 'players', id: 'p9', changedAt: 3, data: { id: 'p9', nickname: 'X' } }] }, admin.token, 'ADM');
  const fix = await call('POST', '/v1/sync/push', { rows: [{ t: 'players', id: 'p9', changedAt: 4, data: { id: 'p9', nickname: 'Xavi' } }] }, org.token, 'A');
  assert.equal(fix.data.accepted, 1);

  // Sin sesión: 401 para todo.
  assert.equal((await call('POST', '/v1/poll', { gets: ['v1/me/judging'] })).status, 401);
});

test('CORS: solo la versión web (y localhost) puede llamar desde el navegador', async () => {
  const env = { DB: makeD1(), DEV_CODES: '1' };
  const req = (origin, method = 'GET', path = '/v1/health') =>
    handle(new Request(`https://api.test${path}`, { method, headers: origin ? { origin } : {} }), env, {});
  const pre = await req('https://garage-tcg.pages.dev', 'OPTIONS', '/v1/poll');
  assert.equal(pre.status, 204);
  assert.equal(pre.headers.get('access-control-allow-origin'), 'https://garage-tcg.pages.dev');
  assert.match(pre.headers.get('access-control-allow-headers'), /authorization/);
  assert.equal((await req('https://abc123.garage-tcg.pages.dev')).headers.get('access-control-allow-origin'), 'https://abc123.garage-tcg.pages.dev');
  assert.equal((await req('https://evil.example')).headers.get('access-control-allow-origin'), null);
  assert.equal((await req('https://garage-tcg.pages.dev.evil.example')).headers.get('access-control-allow-origin'), null);
  const app = await req(null); // la app de Android no manda Origin
  assert.equal(app.status, 200);
  assert.equal(app.headers.get('x-content-type-options'), 'nosniff');
});
