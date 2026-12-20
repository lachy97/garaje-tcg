import test from 'node:test';
import assert from 'node:assert/strict';
import { handle } from '../src/index.js';
import { makeD1 } from './d1_shim.mjs';

async function setup() {
  const state = { now: Date.UTC(2026, 10, 11, 12) };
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
  const ana = await account('ana', 'ana@gmail.com');
  const leo = await account('leo', 'leo@gmail.com');
  await call('POST', `/v1/admin/accounts/${org.account.id}/role`, { role: 'organizer' }, admin.token);
  // Ana tiene ficha vinculada; Leo no.
  await call('POST', `/v1/admin/accounts/${ana.account.id}/player`, { playerId: 'p-ana' }, admin.token);
  const tour = (data, changedAt = 100) => call('POST', '/v1/sync/push', {
    rows: [{ t: 'tournaments', id: 't1', changedAt, data: { id: 't1', name: 'Liga', status: 'draft', swiss_rounds: 4, top_cut_size: 8, ...data } }],
  }, org.token);
  return { call, state, admin, org, ana, leo, tour };
}

test('inscripción a mano: pedir, aceptar con ficha, inscribir y borrarse', async () => {
  const { call, org, ana, leo, tour } = await setup();
  await tour({ online_registration: 0, auto_accept: 0 });
  let r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.status, 400, 'cerrada');

  await tour({ online_registration: 1, auto_accept: 0 }, 200);
  // El jugador ve el torneo abierto (aunque no esté inscrito).
  let mine = await call('GET', '/v1/registrations/mine', null, ana.token);
  assert.deepEqual(mine.data.open.map((t) => t.id), ['t1']);
  const pull = await call('GET', '/v1/sync/pull?since=0', null, ana.token);
  assert.ok(pull.data.rows.some((x) => x.t === 'tournaments' && x.id === 't1'));

  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.data.registration.status, 'pending');
  const anaReq = r.data.registration.id;
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, leo.token);
  const leoReq = r.data.registration.id;
  assert.equal(r.data.registration.linked, false);

  // Otro jugador no puede ver ni aceptar.
  assert.equal((await call('GET', '/v1/registrations?tournament=t1', null, leo.token)).status, 403);
  r = await call('GET', '/v1/registrations?tournament=t1', null, org.token);
  assert.equal(r.data.registrations.length, 2);

  // Leo sin ficha: hay que elegirla; queda vinculada.
  assert.equal((await call('POST', `/v1/registrations/${leoReq}/accept`, {}, org.token)).status, 400);
  assert.equal((await call('POST', `/v1/registrations/${leoReq}/accept`, { playerId: 'p-ana' }, org.token)).status, 400,
    'ficha de otra cuenta');
  r = await call('POST', `/v1/registrations/${leoReq}/accept`, { playerId: 'p-leo' }, org.token);
  assert.equal(r.data.registration.status, 'accepted');
  assert.equal((await call('GET', '/v1/me', null, leo.token)).data.account.playerId, 'p-leo');

  r = await call('POST', `/v1/registrations/${anaReq}/reject`, { reason: 'Cupo lleno' }, org.token);
  assert.equal(r.data.registration.status, 'rejected');

  // El teléfono del organizador inscribe a Leo.
  let todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.deepEqual(todo.data.registrations.map((x) => x.id), [leoReq]);
  r = await call('POST', `/v1/registrations/${leoReq}/done`, null, org.token);
  assert.equal(r.data.registration.status, 'registered');
  todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.equal(todo.data.registrations.length, 0);

  // Leo se borra: el organizador lo quita.
  r = await call('POST', `/v1/registrations/${leoReq}/cancel`, null, leo.token);
  assert.equal(r.data.registration.status, 'cancel_requested');
  todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.equal(todo.data.registrations[0].status, 'cancel_requested');
  r = await call('POST', `/v1/registrations/${leoReq}/done`, null, org.token);
  assert.equal(r.data.registration.status, 'cancelled');

  // Ana, rechazada, vuelve a pedir: pendiente otra vez.
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Chaos' }, ana.token);
  assert.equal(r.data.registration.status, 'pending');
  assert.equal(r.data.registration.deckName, 'Chaos');
  mine = await call('GET', '/v1/registrations/mine', null, ana.token);
  assert.equal(mine.data.registrations.length, 1);
});

test('aceptar solas: con ficha al momento; sin ficha queda para el organizador', async () => {
  const { call, org, ana, leo, tour } = await setup();
  await tour({ online_registration: 1, auto_accept: 1 });
  let r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.data.registration.status, 'accepted');
  assert.equal(r.data.registration.playerId, 'p-ana');
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, leo.token);
  assert.equal(r.data.registration.status, 'pending');
  const todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.deepEqual(todo.data.registrations.map((x) => x.nickname), ['ana']);

  // Ya inscrita (fila subida por el organizador): cambia el mazo; lo aplica
  // el teléfono del organizador (vuelve a "aceptada").
  await call('POST', '/v1/sync/push', {
    rows: [{ t: 'tournament_players', id: 'tp1', changedAt: 300, data: { id: 'tp1', tournament_id: 't1', player_id: 'p-ana' } }],
  }, org.token);
  await call('POST', `/v1/registrations/${(await call('GET', '/v1/registrations/todo', null, org.token)).data.registrations[0].id}/done`, null, org.token);
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Branded' }, ana.token);
  assert.equal(r.status, 200);
  assert.equal(r.data.registration.status, 'accepted');
  assert.equal(r.data.registration.deckName, 'Branded');
  const again = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.deepEqual(again.data.registrations.map((x) => x.deckName), ['Branded']);

  // Al empezar el torneo se cierra.
  await tour({ online_registration: 1, auto_accept: 1, status: 'swiss' }, 400);
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, leo.token);
  assert.equal(r.status, 400);
  const mine = await call('GET', '/v1/registrations/mine', null, leo.token);
  assert.equal(mine.data.open.length, 0);
});

test('activar "aceptar solas" después acepta las pendientes con ficha', async () => {
  const { call, org, ana, tour } = await setup();
  await tour({ online_registration: 1, auto_accept: 0 });
  await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  await tour({ online_registration: 1, auto_accept: 1 }, 200);
  const todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.equal(todo.data.registrations[0].status, 'accepted');
});

test('cupo: lista de espera y sube cuando se libera una plaza', async () => {
  const { call, org, ana, leo, tour, admin } = await setup();
  await call('POST', `/v1/admin/accounts/${leo.account.id}/player`, { playerId: 'p-leo' }, admin.token);
  await tour({ online_registration: 1, auto_accept: 1, capacity: 1 });
  let r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.data.registration.status, 'accepted');
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, leo.token);
  assert.equal(r.data.registration.status, 'waitlist');
  const leoReq = r.data.registration.id;
  let mine = await call('GET', '/v1/registrations/mine', null, leo.token);
  assert.equal(mine.data.registrations[0].waitPosition, 1);
  assert.equal(mine.data.open[0].capacity, 1);
  // Aceptar a mano con el cupo lleno: no.
  assert.equal((await call('POST', `/v1/registrations/${leoReq}/accept`, {}, org.token)).status, 400);
  // Ana se borra (antes de inscribirla): Leo sube y queda aceptado.
  const anaReq = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0].id;
  await call('POST', `/v1/registrations/${anaReq}/cancel`, null, ana.token);
  const todo = await call('GET', '/v1/registrations/todo', null, org.token);
  assert.deepEqual(todo.data.registrations.map((x) => [x.nickname, x.status]), [['leo', 'accepted']]);
});

test('un torneo borrado (borrado lógico) deja de salir abierto', async () => {
  const { call, ana, tour } = await setup();
  await tour({ online_registration: 1, auto_accept: 0 });
  assert.equal((await call('GET', '/v1/registrations/mine', null, ana.token)).data.open.length, 1);
  await tour({ online_registration: 1, auto_accept: 0, deleted_at: 1794480000 }, 200);
  assert.equal((await call('GET', '/v1/registrations/mine', null, ana.token)).data.open.length, 0);
  assert.equal((await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'X' }, ana.token)).status, 404);
});

test('hora de inicio: después no se pide plaza ni se da de baja; el juez no juega', async () => {
  const { call, state, org, ana, leo, tour, admin } = await setup();
  const start = Math.floor(state.now / 1000) + 3600; // dentro de 1 h (en segundos, como la app)
  await tour({ online_registration: 1, auto_accept: 0, date: start });
  const r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.data.registration.status, 'pending');

  // Leo es juez del torneo: no puede pedir plaza.
  await call('POST', `/v1/admin/accounts/${leo.account.id}/role`, { role: 'judge' }, admin.token);
  await call('POST', '/v1/tournaments/t1/judges', { accountId: leo.account.id }, org.token);
  const j = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, leo.token);
  assert.equal(j.status, 400);
  assert.match(j.data.error, /árbitro/);

  // Pasada la hora de inicio: ni pedir ni darse de baja.
  state.now += 2 * 3600 * 1000;
  const c = await call('POST', `/v1/registrations/${r.data.registration.id}/cancel`, {}, ana.token);
  assert.equal(c.status, 400);
  assert.match(c.data.error, /empezó/);
});

test('no se puede añadir como juez a quien juega el torneo', async () => {
  const { call, org, ana, admin } = await setup();
  await call('POST', `/v1/admin/accounts/${ana.account.id}/role`, { role: 'judge' }, admin.token);
  await call('POST', '/v1/sync/push', { rows: [
    { t: 'tournaments', id: 't1', changedAt: 1, data: { id: 't1', name: 'Liga', status: 'draft' } },
    { t: 'tournament_players', id: 'e1', changedAt: 1, data: { id: 'e1', tournament_id: 't1', player_id: 'p-ana' } },
  ] }, org.token);
  const r = await call('POST', '/v1/tournaments/t1/judges', { accountId: ana.account.id }, org.token);
  assert.equal(r.status, 400);
  assert.match(r.data.error, /árbitro no puede/);
});

// 1.21: si el organizador quita al jugador antes de empezar, la solicitud lo
// refleja y no vuelve a entrar solo; si lo vuelve a poner, queda inscrito.
test('quitar del torneo antes de empezar: la solicitud deja de estar inscrita', async () => {
  const { call, org, ana, tour } = await setup();
  await tour({ online_registration: 1, auto_accept: 1 });
  let r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.data.registration.status, 'accepted');
  const id = r.data.registration.id;
  // El teléfono del organizador la inscribe.
  const entry = (changedAt, deleted) => call('POST', '/v1/sync/push', {
    rows: [{ t: 'tournament_players', id: 'e-ana', changedAt, data: { id: 'e-ana', tournament_id: 't1', player_id: 'p-ana', deleted_at: deleted ? '2026-11-11T13:00:00.000Z' : null } }],
  }, org.token);
  await entry(10, false);
  await call('POST', `/v1/registrations/${id}/done`, {}, org.token);
  let mine = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0];
  assert.equal(mine.status, 'registered');

  // El organizador la quita: rechazada con motivo (no se vuelve a inscribir sola).
  await entry(20, true);
  mine = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0];
  assert.equal(mine.status, 'rejected');
  assert.match(mine.reason, /quitó/);
  const todo = (await call('GET', '/v1/registrations/todo', null, org.token)).data.registrations;
  assert.equal(todo.length, 0, 'nada que inscribir');

  // Vuelve a ponerla a mano: inscrita otra vez.
  await entry(30, false);
  mine = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0];
  assert.equal(mine.status, 'registered');

  // Se borra ella: baja pedida → el teléfono la quita → cancelada.
  r = await call('POST', `/v1/registrations/${id}/cancel`, {}, ana.token);
  assert.equal(r.data.registration.status, 'cancel_requested');
  // Un cambio cualquiera de su inscripción (p. ej. el cover) no deshace la baja.
  await entry(35, false);
  mine = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0];
  assert.equal(mine.status, 'cancel_requested');
  await entry(40, true);
  mine = (await call('GET', '/v1/registrations/mine', null, ana.token)).data.registrations[0];
  assert.equal(mine.status, 'cancelled');
});

test('árbitro: uno por torneo, se elige antes de empezar y no juega', async () => {
  const { call, org, ana, leo, admin, tour } = await setup();
  await tour({ online_registration: 1, auto_accept: 0 });
  // Solo cuentas con rol árbitro.
  let r = await call('POST', '/v1/tournaments/t1/judges', { accountId: leo.account.id }, org.token);
  assert.equal(r.status, 400);
  assert.match(r.data.error, /no puede arbitrar/);
  await call('POST', `/v1/admin/accounts/${leo.account.id}/role`, { role: 'judge' }, org.token);
  const third = (await call('POST', '/v1/auth/register', { username: 'zoe', email: 'zoe@gmail.com', password: 'clave1234', nickname: 'Zoe' }));
  const zoe = (await call('POST', '/v1/auth/verify', { email: 'zoe@gmail.com', code: third.data.devCode })).data.session;
  await call('POST', `/v1/admin/accounts/${zoe.account.id}/role`, { role: 'judge' }, admin.token);
  const cands = (await call('GET', '/v1/staff/candidates', null, org.token)).data.accounts;
  assert.deepEqual(cands.filter((a) => a.role === 'judge').map((a) => a.username).sort(), ['leo', 'zoe']);
  // El organizador y el administrador también pueden arbitrar (1.23).
  assert.ok(cands.some((a) => a.id === org.account.id));
  assert.ok(cands.some((a) => a.id === admin.account.id));
  r = await call('POST', '/v1/tournaments/t1/judges', { accountId: admin.account.id }, org.token);
  assert.deepEqual(r.data.judges.map((j) => j.id), [admin.account.id]);
  assert.deepEqual((await call('GET', '/v1/me/judging', null, admin.token)).data.tournaments, ['t1']);

  r = await call('POST', '/v1/tournaments/t1/judges', { accountId: leo.account.id }, org.token);
  assert.deepEqual(r.data.judges.map((j) => j.username), ['leo']);
  // Elegir otro lo sustituye (uno solo).
  r = await call('POST', '/v1/tournaments/t1/judges', { accountId: zoe.account.id }, org.token);
  assert.deepEqual(r.data.judges.map((j) => j.username), ['zoe']);
  // El árbitro no puede pedir plaza.
  r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Goat' }, zoe.token);
  assert.equal(r.status, 400);

  // Empezado: ya no se cambia.
  await tour({ online_registration: 1, status: 'swiss' }, 300);
  r = await call('POST', '/v1/tournaments/t1/judges', { accountId: leo.account.id }, org.token);
  assert.equal(r.status, 400);
  assert.match(r.data.error, /antes de empezar/);
  assert.equal((await call('POST', `/v1/tournaments/t1/judges/${zoe.account.id}/remove`, null, org.token)).status, 400);
  void ana;
});

test('hora de inicio escrita como hora de Cuba, sin importar la zona del teléfono (20/12)', async () => {
  const { call, state, ana, tour } = await setup();
  // 09:00 en Cuba el 11/11/2026 (sigue en UTC-4: no se atrasó la hora) =
  // 13:00 UTC. El teléfono del organizador guardó "-05:00" (zona vieja).
  await tour({ online_registration: 1, auto_accept: 0, date: '2026-11-11T09:00:00.000 -05:00' });
  state.now = Date.UTC(2026, 10, 11, 12, 30); // 08:30 en Cuba: se puede pedir plaza
  const r = await call('POST', '/v1/registrations', { tournamentId: 't1', deckName: 'Zombie' }, ana.token);
  assert.equal(r.status, 200);
  state.now = Date.UTC(2026, 10, 11, 13, 1); // 09:01 en Cuba: ya empezó
  const c = await call('POST', `/v1/registrations/${r.data.registration.id}/cancel`, {}, ana.token);
  assert.equal(c.status, 400);
  assert.match(c.data.error, /empezó/);
});
