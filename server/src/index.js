// Garage TCG · API (Cloudflare Workers + D1).
// Rutas en /v1. Cuerpos y respuestas en JSON. Errores: { error, code? }.
import { ApiError, AuthService } from './auth.js';
import { ControlService } from './control.js';
import { PlayService } from './play.js';
import { RegistrationService } from './registrations.js';
import { SyncService } from './sync.js';

export const VERSION = '1.28.0';

/** La versión web (iPhone) llama desde otro dominio: se permite (las
 *  sesiones van en la cabecera Authorization, no en cookies). */
const CORS_BASE = {
  'access-control-allow-methods': 'GET, POST, OPTIONS',
  'access-control-allow-headers': 'authorization, content-type, x-app-build, x-device-id, x-device-name',
  'access-control-max-age': '86400',
  // La web lee la hora del servidor (la app la usa como hora de referencia).
  'access-control-expose-headers': 'x-server-time',
  vary: 'Origin',
};

/** Webs que pueden llamar al servidor: la versión web (y sus vistas
 *  previas *.garage-tcg.pages.dev) y, para probar, localhost. La app de
 *  Android no manda Origin y no le afecta. */
export function allowedOrigin(origin) {
  if (!origin) return null;
  return /^https:\/\/([a-z0-9-]+\.)?garage-tcg\.pages\.dev$/.test(origin) ||
    /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin)
    ? origin
    : null;
}

/** Cabeceras de seguridad de todas las respuestas. */
const json = (data, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
      'referrer-policy': 'no-referrer',
    },
  });

async function readBody(request) {
  if (request.method !== 'POST') return {};
  try {
    const text = await request.text();
    return text ? JSON.parse(text) : {};
  } catch {
    throw new ApiError(400, 'Petición mal formada.');
  }
}

const bearer = (request) => {
  const h = request.headers.get('authorization') ?? '';
  return h.startsWith('Bearer ') ? h.slice(7).trim() : null;
};

/** Atiende una petición y le pone las cabeceras CORS (por petición: un
 *  Worker atiende varias a la vez). [opts] solo para tests. */
export async function handle(request, env, opts) {
  const res = await route(request, env, opts);
  const origin = allowedOrigin(request.headers.get('origin'));
  res.headers.set('vary', 'Origin');
  // Hora del servidor (ms): la app la usa en lugar del reloj del teléfono,
  // que en muchos teléfonos está desfasado una hora (zona horaria vieja).
  res.headers.set('x-server-time', String((opts?.now ?? Date.now)()));
  if (origin) {
    for (const [k, v] of Object.entries(CORS_BASE)) res.headers.set(k, v);
    res.headers.set('access-control-allow-origin', origin);
  }
  return res;
}

async function route(request, env, opts) {
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  const m = request.method;
  const ip = request.headers.get('cf-connecting-ip') ?? '';
  const auth = new AuthService(env, opts);
  auth.ip = ip;
  const sync = new SyncService(env, auth);
  const regs = new RegistrationService(env, auth);
  const play = new PlayService(env, auth);
  const control = new ControlService(env, auth);
  const device = (request.headers.get('x-device-id') ?? '').slice(0, 64);
  const deviceName = request.headers.get('x-device-name');
  // Consulta previa del navegador (CORS).
  if (m === 'OPTIONS') return new Response(null, { status: 204 });
  try {
    // Prueba de conexión.
    if ((path === '/v1/health' || path === '/') && m === 'GET') {
      // Si la base falla, se dice por qué (para diagnosticar; no hay datos
      // de nadie en el mensaje).
      try {
        const db = await env.DB.prepare('SELECT 1 AS n').first();
        return json({ ok: true, service: 'garage-tcg', version: VERSION, time: new Date().toISOString(), db: db ? 'ok' : 'error' });
      } catch (e) {
        console.error('health', e);
        return json({ ok: false, version: VERSION, db: 'error', detail: String(e?.message ?? e).slice(0, 300) }, 503);
      }
    }

    // Versión mínima de la app Android: la que fija el administrador desde
    // la app (Ajustes → Servidor) o la variable MIN_APP_BUILD (la mayor).
    // Las anteriores no pueden usar el servidor: la app enseña la pantalla de
    // actualizar. La versión web siempre es la última (cabecera "web").
    const appBuild = request.headers.get('x-app-build');
    if (appBuild !== 'web') {
      const minBuild = await minAppBuild(env);
      if (minBuild > 0 && (Number(appBuild ?? 0) || 0) < minBuild) {
        return json({
          error: 'Hay una versión nueva de Garage TCG: es obligatorio instalarla para seguir usando la app.',
          code: 'update_required',
          minBuild,
        }, 426);
      }
    }

    const body = await readBody(request);
    const token = bearer(request);

    if (m === 'POST') {
      switch (path) {
        case '/v1/auth/register': return json(await auth.register(body));
        case '/v1/auth/resend': return json(await auth.resendVerification(body));
        case '/v1/auth/verify': return json(await auth.verifyEmail(body));
        case '/v1/auth/login': return json(await auth.login(body));
        case '/v1/auth/password/request': return json(await auth.requestPasswordReset(body));
        case '/v1/auth/password/reset': return json(await auth.resetPassword(body));
        case '/v1/auth/logout': return json(await auth.logout(token));
        case '/v1/auth/logout-all': return json(await auth.logoutAll(token));
        case '/v1/poll': return json(await poll(request, env, opts, url, body, token, device, deviceName));
        case '/v1/sync/push': return json(await sync.push(token, body, device, deviceName));
        case '/v1/control/beat': return json(await control.beat(token, body, device, deviceName));
        case '/v1/control/take': return json(await control.take(token, body, device, deviceName));
        case '/v1/admin/mail-test': return json(await auth.mailTest(token));
        case '/v1/registrations': return json(await regs.request(token, body));
        case '/v1/play/report': return json(await play.report(token, body));
        case '/v1/play/judge': return json(await play.judge(token, body));
        case '/v1/play/drop': return json(await play.drop(token, body));
        case '/v1/play/checkin': return json(await play.checkin(token, body));
        case '/v1/play/judge-result': return json(await play.judgeResult(token, body));
        case '/v1/play/extension': return json(await play.extension(token, body));
        case '/v1/play/penalty': return json(await play.penalty(token, body));
      }
      if (path === '/v1/decklists') return json(await sync.saveDeckList(token, body));
      // Mis listas (perfil del jugador).
      if (path === '/v1/my-decks') return json(await sync.saveMyDeck(token, body));
      const md = path.match(/^\/v1\/my-decks\/([^/]+)\/delete$/);
      if (md) return json(await sync.deleteMyDeck(token, decodeURIComponent(md[1])));
      if (path === '/v1/admin/app-version') return json(await setMinAppBuild(env, auth, token, body));
      if (path === '/v1/admin/tournaments/rename') return json(await sync.renameTournaments(token, body));
      // Nombre, apodo y teléfono de la propia cuenta (y de su ficha).
      if (path === '/v1/me/profile') return json(await sync.editMe(token, body));
      const pp = path.match(/^\/v1\/players\/([^/]+)\/profile$/);
      if (pp) return json(await sync.editPlayer(token, decodeURIComponent(pp[1]), body));
      const st = path.match(/^\/v1\/tournaments\/([^/]+)\/judges(?:\/([^/]+)\/remove)?$/);
      if (st) {
        const [, tid, acc] = st;
        return json(acc ? await play.removeJudge(token, tid, acc) : await play.addJudge(token, tid, body));
      }
      const pa = path.match(/^\/v1\/play\/([^/]+)\/(confirm|dispute|cancel|done)$/);
      if (pa) {
        const [, id, what] = pa;
        if (what === 'confirm') return json(await play.answer(token, id, true));
        if (what === 'dispute') return json(await play.answer(token, id, false));
        if (what === 'cancel') return json(await play.cancel(token, id));
        return json(await play.done(token, id));
      }
      const reg = path.match(/^\/v1\/registrations\/([^/]+)\/(accept|reject|done|cancel)$/);
      if (reg) {
        const [, id, what] = reg;
        if (what === 'accept') return json(await regs.accept(token, id, body));
        if (what === 'reject') return json(await regs.reject(token, id, body));
        if (what === 'done') return json(await regs.done(token, id));
        return json(await regs.cancel(token, id));
      }
      const admin = path.match(/^\/v1\/admin\/accounts\/([^/]+)\/(role|player|new-player|verify|reset-code|delete)$/);
      if (admin) {
        const [, id, what] = admin;
        if (what === 'new-player') return json(await auth.newPlayer(token, id));
        if (what === 'delete') return json(await auth.deleteAccount(token, id));
        if (what === 'role') return json(await auth.setRole(token, id, body));
        if (what === 'player') return json(await auth.linkPlayer(token, id, body));
        if (what === 'reset-code') return json(await auth.adminResetCode(token, id));
        return json(await auth.verifyManually(token, id));
      }
    }
    if (m === 'GET') {
      if (path === '/v1/me') return json(await auth.me(token));
      if (path === '/v1/admin/accounts') return json(await auth.listAccounts(token));
      if (path === '/v1/admin/pending-accounts') return json(await auth.pendingAccounts(token));
      if (path === '/v1/admin/app-version') {
        await auth.requireAdmin(token);
        return json({ minBuild: await minAppBuild(env, true), yourBuild: request.headers.get('x-app-build') });
      }
      if (path === '/v1/sync/pull') return json(await sync.pull(token, url.searchParams));
      // Visitantes (sin cuenta): solo lo público, en solo lectura.
      if (path === '/v1/public/pull') return json(await sync.pull(null, url.searchParams));
      if (path === '/v1/sync/status') return json(await sync.status(token));
      if (path === '/v1/registrations/mine') return json(await regs.mine(token));
      if (path === '/v1/play/mine') return json(await play.mine(token, url.searchParams.get('tournament')));
      if (path === '/v1/play/todo') return json(await play.todo(token));
      if (path === '/v1/staff/candidates') return json(await play.candidates(token));
      if (path === '/v1/me/judging') return json(await play.judging(token));
      const gj = path.match(/^\/v1\/tournaments\/([^/]+)\/judges$/);
      if (gj) return json(await play.judges(token, gj[1]));
      if (path === '/v1/play') return json(await play.forTournament(token, url.searchParams.get('tournament')));
      if (path === '/v1/registrations/todo') return json(await regs.todo(token));
      if (path === '/v1/registrations') {
        return json(await regs.forTournament(token, url.searchParams.get('tournament')));
      }
    }
    return json({ error: 'Ruta no encontrada.' }, 404);
  } catch (e) {
    if (e instanceof ApiError) return json({ error: e.message, ...e.extra }, e.status);
    console.error(path, e);
    // La base de datos (D1) saturada o sin cupo: se avisa como tal.
    const msg = String(e?.message ?? e);
    const db = /D1|SQLITE|database|storage|overloaded|limit/i.test(msg);
    return json({ error: 'Error del servidor. Inténtalo de nuevo.', ...(db ? { code: 'db' } : {}) }, db ? 503 : 500);
  }
}

/** Versión mínima guardada (se lee como mucho una vez por minuto en cada
 *  instancia del Worker: 1 fila leída). */
const minCache = new WeakMap(); // por base de datos
const MIN_CACHE_MS = 60 * 1000;

export async function minAppBuild(env, fresh = false) {
  const fixed = Number(env.MIN_APP_BUILD ?? 0) || 0;
  const now = Date.now();
  let c = minCache.get(env.DB);
  if (fresh || !c || now - c.at > MIN_CACHE_MS) {
    let value = 0;
    try {
      const r = await env.DB.prepare("SELECT value FROM app_settings WHERE key = 'min_app_build'").first();
      value = Number(r?.value ?? 0) || 0;
    } catch {
      value = 0; // sin la migración 0010
    }
    c = { at: now, value };
    minCache.set(env.DB, c);
  }
  return Math.max(fixed, c.value);
}

/** Administrador: fija la versión mínima (normalmente la que tiene él
 *  instalada, recién publicada). body: { minBuild } (0 = sin mínimo). */
async function setMinAppBuild(env, auth, token, body) {
  await auth.requireAdmin(token);
  const n = Math.trunc(Number(body?.minBuild));
  if (!Number.isFinite(n) || n < 0 || n > 999) throw new ApiError(400, 'Versión no válida.');
  try {
    await env.DB.prepare(
      `INSERT INTO app_settings (key, value, updated_at) VALUES ('min_app_build', ?, ?)
       ON CONFLICT (key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at`,
    ).bind(String(n), Date.now()).run();
  } catch (e) {
    if (String(e?.message ?? e).includes('no such table')) {
      throw new ApiError(400, 'Falta la migración 0010 en el servidor (npm.cmd run db:ajustes).');
    }
    throw e;
  }
  return { minBuild: await minAppBuild(env, true) };
}

/** Máximo de consultas en un /v1/poll. */
const MAX_POLL_GETS = 30;

/**
 * Todo lo que un teléfono pregunta en cada sincronización, en UNA petición
 * (el plan gratis de Cloudflare admite 100.000 al día). body:
 *   gets: rutas GET ("v1/sync/pull?since=12", "v1/me/judging"…)
 *   beat: ids de torneos (latido del teléfono que los lleva; opcional)
 * Devuelve { results: { ruta: { status, data } }, beat }.
 */
async function poll(request, env, opts, url, body, token, device, deviceName) {
  const authCache = new Map();
  const auth = new AuthService(env, { ...opts, authCache });
  auth.ip = request.headers.get('cf-connecting-ip') ?? '';
  await auth.authenticate(token); // sesión vencida: 401 para todo
  const gets = (Array.isArray(body?.gets) ? body.gets : [])
    .filter((g) => typeof g === 'string' && g.startsWith('v1/') && g.length < 300)
    .slice(0, MAX_POLL_GETS);
  const results = {};
  // Solo las cabeceras que importan (no las del cuerpo del POST).
  const headers = new Headers();
  for (const h of ['authorization', 'x-device-id', 'x-device-name', 'x-app-build']) {
    const v = request.headers.get(h);
    if (v != null) headers.set(h, v);
  }
  for (const path of new Set(gets)) {
    const inner = new Request(new URL(`/${path}`, url.origin), { method: 'GET', headers });
    const res = await handle(inner, env, { ...opts, authCache });
    let data = null;
    try {
      data = await res.json();
    } catch {
      // vacío
    }
    results[path] = { status: res.status, data };
  }
  let beat = null;
  if (Array.isArray(body?.beat) && device) {
    try {
      const c = new ControlService(env, auth);
      beat = await c.beat(token, { tournamentIds: body.beat }, device, deviceName);
    } catch (e) {
      if (!(e instanceof ApiError)) throw e;
    }
  }
  return { results, beat };
}

export default {
  fetch: (request, env) => handle(request, env),
};
