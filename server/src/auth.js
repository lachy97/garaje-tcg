// Lógica de cuentas sobre D1. La usa el router (index.js) y los tests.
import {
  hashPassword,
  randomCode,
  randomToken,
  safeEqual,
  sha256,
} from './crypto.js';
import { mailConfigured, mailProvider, sendCode } from './mail.js';
import * as R from './rules.js';

/** Error para mostrar al usuario tal cual. */
export class ApiError extends Error {
  constructor(status, message, extra = {}) {
    super(message);
    this.status = status;
    this.extra = extra;
  }
}

const bad = (m) => new ApiError(400, m);

const MIN = 60 * 1000;

/** Cuenta tal como la ve la app (lib/core/auth/account.dart). */
export function publicAccount(row) {
  return {
    id: row.id,
    username: row.username,
    email: row.email,
    // Nombre (se muestra en toda la app) y apodo opcional.
    nickname: row.nickname,
    alias: row.alias ?? null,
    phone: row.phone ?? null,
    role: row.role,
    playerId: row.player_id ?? null,
    // Al crear la cuenta: ¿ya jugó en la comunidad? (null = cuenta anterior a
    // la pregunta).
    playedBefore: row.played_before == null ? null : Boolean(row.played_before),
    verified: Boolean(row.verified),
    communityId: row.community_id,
    createdAt: row.created_at,
  };
}

/**
 * Cuenta y ficha vinculadas comparten apodo y teléfono. Al vincular, la
 * ficha toma el apodo de la cuenta; el teléfono, el de la cuenta si tiene y,
 * si no, la cuenta toma el de la ficha. El cambio de la ficha queda como uno
 * más (seq nuevo) y llega a todos al sincronizar. Si la ficha aún no está en
 * el servidor, no hace nada (se iguala cuando se edite).
 * [account]: fila de accounts (con player_id, nickname, phone, community_id).
 */
export async function syncLinkedPlayer(db, now, account, updatedBy) {
  const community = account.community_id;
  const pid = account.player_id;
  if (!pid) return;
  const r = await db
    .prepare("SELECT data, changed_at FROM sync_rows WHERE community_id = ? AND tbl = 'players' AND id = ? AND deleted = 0")
    .bind(community, pid)
    .first();
  if (!r?.data) return;
  const data = JSON.parse(r.data);
  const nickname = String(account.nickname ?? '').trim();
  const alias = String(account.alias ?? '').trim();
  const phone = account.phone ? String(account.phone) : null;
  const stmts = [];
  let changed = false;
  if (nickname && data.nickname !== nickname) {
    data.nickname = nickname;
    changed = true;
  }
  // El apodo de la cuenta pasa a la ficha; si la cuenta no tiene, la cuenta
  // toma el de la ficha.
  if (alias && data.full_name !== alias) {
    data.full_name = alias;
    changed = true;
  }
  if (phone && data.phone !== phone) {
    data.phone = phone;
    changed = true;
  }
  const iso = new Date(now).toISOString();
  if (changed) {
    // Fechas como las guarda la app (texto ISO 8601).
    data.updated_at = iso;
    stmts.push(
      db
        .prepare(
          `UPDATE sync_rows SET data = ?1, changed_at = ?2, updated_by = ?3, received_at = ?4,
                  seq = (SELECT COALESCE(MAX(seq), 0) + 1 FROM sync_rows WHERE community_id = ?5)
            WHERE community_id = ?5 AND tbl = 'players' AND id = ?6`,
        )
        .bind(JSON.stringify(data), Math.max(now, Number(r.changed_at ?? 0) + 1), updatedBy, now, community, pid),
    );
  }
  if (!alias && data.full_name) {
    stmts.push(
      db.prepare('UPDATE accounts SET alias = ?, updated_at = ? WHERE id = ?').bind(String(data.full_name), iso, account.id),
    );
  }
  if (!phone && data.phone) {
    stmts.push(
      db.prepare('UPDATE accounts SET phone = ?, updated_at = ? WHERE id = ?').bind(String(data.phone), iso, account.id),
    );
  }
  if (stmts.length) await db.batch(stmts);
}

/** UUID v7 (como los ids de la app: ordenados por fecha). */
export function uuidv7(now = Date.now()) {
  const b = new Uint8Array(16);
  crypto.getRandomValues(b);
  let ms = BigInt(now);
  for (let i = 5; i >= 0; i--) {
    b[i] = Number(ms & 0xffn);
    ms >>= 8n;
  }
  b[6] = (b[6] & 0x0f) | 0x70;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = [...b].map((x) => x.toString(16).padStart(2, '0')).join('');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

/**
 * Ficha nueva (sin torneos) para [account], con su nombre, apodo y teléfono,
 * y la vincula. Queda como una fila más de la sincronización (llega a todos
 * los teléfonos). Devuelve el id de la ficha.
 */
export async function createPlayerFor(db, now, account, updatedBy) {
  const id = uuidv7(now);
  const iso = new Date(now).toISOString();
  const data = {
    id,
    created_at: iso,
    updated_at: iso,
    deleted_at: null,
    nickname: String(account.nickname ?? account.username).trim().slice(0, 40),
    full_name: account.alias ? String(account.alias) : null,
    photo_path: null,
    notes: null,
    konami_id: null,
    phone: account.phone ? String(account.phone) : null,
  };
  await db.batch([
    db
      .prepare(
        `INSERT INTO sync_rows (community_id, tbl, id, data, deleted, changed_at, seq, owner_id, updated_by, received_at, tournament_id, player_id)
         VALUES (?1, 'players', ?2, ?3, 0, ?4, (SELECT COALESCE(MAX(seq), 0) + 1 FROM sync_rows WHERE community_id = ?1), ?5, ?6, ?4, NULL, NULL)`,
      )
      .bind(account.community_id, id, JSON.stringify(data), now, account.id, updatedBy),
    db.prepare('UPDATE accounts SET player_id = ?, updated_at = ? WHERE id = ? AND player_id IS NULL').bind(id, iso, account.id),
  ]);
  return id;
}

export class AuthService {
  /**
   * @param {object} env  DB (D1), ADMIN_EMAIL, DEV_CODES, BREVO_API_KEY, MAIL_FROM…
   * @param {object} [opts] now(): ms; newCode(); send(to, code, purpose); iterations
   */
  constructor(env, opts = {}) {
    this.env = env;
    this.db = env.DB;
    this.now = opts.now ?? (() => Date.now());
    this.newCode = opts.newCode ?? (() => randomCode(R.CODE_LENGTH));
    this.send = opts.send ?? ((to, code, purpose) => sendCode(env, to, code, purpose));
    this.iterations = opts.iterations;
    this.opts = opts;
    this.devCodes = env.DEV_CODES === '1';
    /** IP de quien llama (la pone index.js con CF-Connecting-IP). */
    this.ip = '';
  }

  // ───────────────────── Límites por IP ─────────────────────

  /**
   * Como mucho [max] veces cada [minutes] minutos para [key] (p. ej.
   * "login:1.2.3.4"). Si no está la tabla (falta la migración 0008), no
   * limita: mejor eso que dejar a todos fuera.
   */
  async limit(key, max, minutes, message) {
    if (!this.ip && key.endsWith(':')) return;
    try {
      const now = this.now();
      await this.db.prepare('DELETE FROM rate_log WHERE key = ? AND at < ?').bind(key, now - minutes * MIN).run();
      const n = await this.db.prepare('SELECT COUNT(*) AS n FROM rate_log WHERE key = ?').bind(key).first();
      if ((n?.n ?? 0) >= max) throw new ApiError(429, message);
      await this.db.prepare('INSERT INTO rate_log (key, at) VALUES (?, ?)').bind(key, now).run();
    } catch (e) {
      if (e instanceof ApiError) throw e;
      if (!String(e?.message ?? e).includes('no such table')) throw e;
    }
  }

  /** Solo comprueba (sin contar este intento). */
  async limited(key, max, minutes) {
    try {
      const n = await this.db
        .prepare('SELECT COUNT(*) AS n FROM rate_log WHERE key = ? AND at >= ?')
        .bind(key, this.now() - minutes * MIN)
        .first();
      return (n?.n ?? 0) >= max;
    } catch {
      return false;
    }
  }

  /** l***y@gmail.com: para decir a dónde fue el código sin revelar el correo. */
  static maskEmail(email) {
    const [user, domain] = String(email).split('@');
    if (!domain) return '***';
    const shown = user.length <= 2 ? user[0] : `${user[0]}***${user[user.length - 1]}`;
    return `${shown}@${domain}`;
  }

  // ───────────────────── Datos ─────────────────────

  async findBy(identifier) {
    const id = String(identifier ?? '').trim().toLowerCase();
    if (!id) return null;
    if (R.looksLikeEmail(id)) {
      return this.db.prepare('SELECT * FROM accounts WHERE email = ?').bind(R.normalizeEmail(id)).first();
    }
    return this.db.prepare('SELECT * FROM accounts WHERE username = ?').bind(id).first();
  }

  async require(identifier) {
    const a = await this.findBy(identifier);
    if (!a) throw new ApiError(404, 'No hay ninguna cuenta con ese usuario o Gmail.');
    return a;
  }

  async byId(id) {
    const a = await this.db.prepare('SELECT * FROM accounts WHERE id = ?').bind(id).first();
    if (!a) throw new ApiError(404, 'La cuenta ya no existe.');
    return a;
  }

  hash(password, salt) {
    return hashPassword(password, salt, this.iterations);
  }

  iso() {
    return new Date(this.now()).toISOString();
  }

  // ───────────────────── Códigos ─────────────────────

  /** Crea y envía un código (3 por hora, 60 s entre uno y otro). Devuelve
   *  { devCode } si el servidor está en modo de pruebas. */
  async issueCode(email, purpose) {
    const now = this.now();
    await this.db.prepare('DELETE FROM code_log WHERE at < ?').bind(now - 60 * MIN).run();
    const log = await this.db
      .prepare('SELECT at FROM code_log WHERE email = ? ORDER BY at DESC')
      .bind(email)
      .all();
    const sent = log.results ?? [];
    if (sent.length >= R.MAX_CODES_PER_HOUR) {
      throw new ApiError(429, 'Ya pediste 3 códigos en la última hora. Espera un poco.');
    }
    if (sent.length && now - sent[0].at < R.RESEND_SECONDS * 1000) {
      throw new ApiError(429, 'Espera un minuto antes de pedir otro código.');
    }
    if (!this.devCodes && !mailConfigured(this.env)) {
      throw new ApiError(503, 'El envío de correos aún no está configurado en el servidor.');
    }
    const code = this.newCode();
    if (mailConfigured(this.env)) {
      try {
        await this.send(email, code, purpose);
      } catch (e) {
        console.error('mail', e);
        throw new ApiError(502, 'No se pudo enviar el correo. Inténtalo de nuevo en un rato.');
      }
    }
    await this.db.batch([
      this.db
        .prepare(
          'INSERT OR REPLACE INTO codes (email, purpose, code_hash, expires_at, attempts) VALUES (?, ?, ?, ?, 0)',
        )
        .bind(email, purpose, await sha256(`${email}|${purpose}|${code}`), now + R.CODE_MINUTES * MIN),
      this.db.prepare('INSERT INTO code_log (email, at) VALUES (?, ?)').bind(email, now),
    ]);
    return this.devCodes ? { devCode: code } : {};
  }

  /** Comprueba (5 intentos) y consume el código. */
  async checkCode(email, purpose, code) {
    const err = R.validateCode(code);
    if (err) throw bad(err);
    const row = await this.db
      .prepare('SELECT * FROM codes WHERE email = ? AND purpose = ?')
      .bind(email, purpose)
      .first();
    const del = () =>
      this.db.prepare('DELETE FROM codes WHERE email = ? AND purpose = ?').bind(email, purpose).run();
    if (!row) throw bad('Pide un código nuevo.');
    if (this.now() > row.expires_at) {
      await del();
      throw bad('El código venció (dura 15 minutos). Pide uno nuevo.');
    }
    if (row.attempts >= R.MAX_CODE_ATTEMPTS) {
      await del();
      throw bad('Demasiados intentos. Pide un código nuevo.');
    }
    const ok = safeEqual(row.code_hash, await sha256(`${email}|${purpose}|${String(code).trim()}`));
    if (!ok) {
      const attempts = row.attempts + 1;
      const left = R.MAX_CODE_ATTEMPTS - attempts;
      if (left <= 0) {
        await del();
      } else {
        await this.db
          .prepare('UPDATE codes SET attempts = ? WHERE email = ? AND purpose = ?')
          .bind(attempts, email, purpose)
          .run();
      }
      throw bad(
        left > 0
          ? `Código incorrecto. Te quedan ${left} intento(s).`
          : 'Código incorrecto. Pide un código nuevo.',
      );
    }
    await del();
  }

  // ───────────────────── Sesiones ─────────────────────

  async newSession(account) {
    const token = randomToken();
    const now = this.now();
    const expires = now + R.SESSION_DAYS * 24 * 60 * MIN;
    await this.db
      .prepare('INSERT INTO sessions (token_hash, account_id, expires_at, created_at) VALUES (?, ?, ?, ?)')
      .bind(await sha256(token), account.id, expires, now)
      .run();
    return { token, account: publicAccount(account), expiresAt: new Date(expires).toISOString() };
  }

  /** Cuenta de un token "Bearer". */
  async authenticate(token) {
    if (!token) throw new ApiError(401, 'Inicia sesión.');
    // Dentro de /v1/poll varias consultas comparten la misma sesión: se lee
    // una sola vez.
    const cache = this.opts?.authCache;
    if (cache) {
      if (!cache.has(token)) cache.set(token, this._authenticate(token));
      return cache.get(token);
    }
    return this._authenticate(token);
  }

  async _authenticate(token) {
    const s = await this.db
      .prepare('SELECT * FROM sessions WHERE token_hash = ?')
      .bind(await sha256(token))
      .first();
    if (!s || this.now() > s.expires_at) {
      throw new ApiError(401, 'La sesión venció. Vuelve a iniciar sesión.');
    }
    return this.byId(s.account_id);
  }

  async requireAdmin(token) {
    const a = await this.authenticate(token);
    if (a.role !== 'admin') throw new ApiError(403, 'Solo el administrador puede hacer esto.');
    return a;
  }

  // ───────────────────── Cuenta ─────────────────────

  async register({ username, email, password, nickname, alias, phone, playedBefore }) {
    // Contra el registro masivo (gastaría el cupo de correos).
    await this.limit(`register:${this.ip}`, 5, 60, 'Demasiadas cuentas nuevas desde esta conexión. Espera una hora.');
    for (const e of [
      R.validateUsername(username),
      R.validateEmail(email),
      R.validatePassword(password),
      R.validateNickname(nickname),
      R.validatePhone(phone),
    ]) {
      if (e) throw bad(e);
    }
    const user = R.normalizeUsername(username);
    const mail = R.normalizeEmail(email);
    if (await this.db.prepare('SELECT 1 FROM accounts WHERE username = ?').bind(user).first()) {
      throw new ApiError(409, 'Ese usuario ya existe. Elige otro.');
    }
    const existing = await this.db.prepare('SELECT * FROM accounts WHERE email = ?').bind(mail).first();
    if (existing) {
      if (existing.verified) throw new ApiError(409, 'Ya hay una cuenta con ese Gmail. Inicia sesión.');
      throw new ApiError(403, 'Confirma tu Gmail con el código que te enviamos.', {
        code: 'unverified',
        email: mail,
      });
    }
    const admin = R.normalizeEmail(this.env.ADMIN_EMAIL ?? '');
    const role = admin && admin === mail ? 'admin' : 'player';
    const salt = randomToken(16);
    const now = this.iso();
    const phoneClean = R.cleanPhone(phone);
    // Si el correo no sale, la cuenta se crea igual: el administrador puede
    // confirmarla a mano (Cuentas y roles) o el jugador pedir otro código.
    let dev = {};
    let mailFailed = false;
    try {
      dev = await this.issueCode(mail, 'verify');
    } catch (e) {
      if (!(e instanceof ApiError) || (e.status !== 502 && e.status !== 503)) throw e;
      mailFailed = true;
    }
    await this.db
      .prepare(
        `INSERT INTO accounts (id, username, email, nickname, alias, phone, role, verified, salt, hash, created_at, updated_at, played_before)
         VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?)`,
      )
      .bind(
        crypto.randomUUID(),
        user,
        mail,
        String(nickname).trim(),
        typeof alias === 'string' && alias.trim() ? alias.trim().slice(0, 30) : null,
        phoneClean || null,
        role,
        salt,
        await this.hash(String(password), salt),
        now,
        now,
        // ¿Ya jugó en la comunidad? Sí: un organizador vincula su ficha. No:
        // se le crea una ficha nueva al confirmar el Gmail. Sin respuesta
        // (versiones anteriores de la app): como antes.
        playedBefore === true ? 1 : playedBefore === false ? 0 : null,
      )
      .run();
    return { ok: true, email: mail, ...dev, ...(mailFailed ? { mailFailed: true } : {}) };
  }

  async resendVerification({ email }) {
    await this.limit(`code:${this.ip}`, 10, 60, 'Demasiados códigos pedidos desde esta conexión. Espera un rato.');
    const a = await this.require(email);
    if (a.verified) throw bad('Esa cuenta ya está confirmada.');
    return { ok: true, ...(await this.issueCode(a.email, 'verify')) };
  }

  async verifyEmail({ email, code }) {
    await this.limit(`verify:${this.ip}`, 30, 60, 'Demasiados intentos desde esta conexión. Espera un rato.');
    const a = await this.require(email);
    if (a.verified) throw bad('Esa cuenta ya está confirmada. Inicia sesión.');
    await this.checkCode(a.email, 'verify', code);
    await this.db
      .prepare('UPDATE accounts SET verified = 1, updated_at = ? WHERE id = ?')
      .bind(this.iso(), a.id)
      .run();
    await this.autoPlayer(a);
    return { session: await this.newSession(await this.byId(a.id)) };
  }

  async login({ identifier, password }) {
    const id = String(identifier ?? '').trim().toLowerCase();
    const now = this.now();
    const since = now - R.LOGIN_FAIL_MINUTES * MIN;
    await this.db.prepare('DELETE FROM login_fail WHERE at < ?').bind(since).run();
    // Los fallos se cuentan por usuario Y conexión: quien prueba contraseñas
    // se bloquea a sí mismo, no al dueño de la cuenta (antes, 10 fallos de
    // cualquiera dejaban fuera al organizador). Además, un tope por conexión
    // para cualquier usuario y uno general alto por usuario.
    const key = this.ip ? `${id}|${this.ip}` : id;
    const fails = await this.db
      .prepare('SELECT COUNT(*) AS n FROM login_fail WHERE identifier = ?')
      .bind(key)
      .first();
    if ((fails?.n ?? 0) >= R.MAX_LOGIN_FAILS) {
      throw new ApiError(429, 'Demasiados intentos. Espera 15 minutos o cambia la contraseña.');
    }
    if (this.ip && (await this.limited(`loginfail:${this.ip}`, 30, R.LOGIN_FAIL_MINUTES))) {
      throw new ApiError(429, 'Demasiados intentos desde esta conexión. Espera 15 minutos.');
    }
    const total = await this.db
      .prepare("SELECT COUNT(*) AS n FROM login_fail WHERE identifier = ? OR identifier LIKE ? ESCAPE '\\'")
      .bind(id, `${id.replace(/[\\%_]/g, (c) => `\\${c}`)}|%`)
      .first();
    if ((total?.n ?? 0) >= 100) {
      throw new ApiError(429, 'Esta cuenta recibió demasiados intentos. Espera 15 minutos o cambia la contraseña.');
    }
    const a = await this.findBy(id);
    const ok = a && safeEqual(await this.hash(String(password ?? ''), a.salt), a.hash);
    if (!ok) {
      await this.db.prepare('INSERT INTO login_fail (identifier, at) VALUES (?, ?)').bind(key, now).run();
      if (this.ip) await this.limit(`loginfail:${this.ip}`, 1000, R.LOGIN_FAIL_MINUTES, '');
      throw new ApiError(401, 'Usuario, Gmail o contraseña incorrectos.');
    }
    if (!a.verified) {
      throw new ApiError(403, 'Confirma tu Gmail con el código que te enviamos.', {
        code: 'unverified',
        email: a.email,
      });
    }
    await this.db.prepare('DELETE FROM login_fail WHERE identifier = ?').bind(key).run();
    // Limpieza: sesiones vencidas de todos (ocupan sitio y no sirven).
    await this.db.prepare('DELETE FROM sessions WHERE expires_at < ?').bind(now).run();
    return { session: await this.newSession(a) };
  }

  async requestPasswordReset({ identifier }) {
    await this.limit(`code:${this.ip}`, 10, 60, 'Demasiados códigos pedidos desde esta conexión. Espera un rato.');
    const a = await this.require(identifier);
    // Con el usuario no se revela el Gmail completo (solo a dónde se envió).
    const shown = this.devCodes ? a.email : AuthService.maskEmail(a.email);
    return { ok: true, email: shown, ...(await this.issueCode(a.email, 'reset')) };
  }

  async resetPassword({ identifier, code, newPassword }) {
    await this.limit(`verify:${this.ip}`, 30, 60, 'Demasiados intentos desde esta conexión. Espera un rato.');
    const e = R.validatePassword(newPassword);
    if (e) throw bad(e);
    const a = await this.require(identifier);
    await this.checkCode(a.email, 'reset', code);
    const salt = randomToken(16);
    await this.db.batch([
      this.db
        .prepare('UPDATE accounts SET salt = ?, hash = ?, verified = 1, updated_at = ? WHERE id = ?')
        .bind(salt, await this.hash(String(newPassword), salt), this.iso(), a.id),
      // Por seguridad se cierran todas las sesiones.
      this.db.prepare('DELETE FROM sessions WHERE account_id = ?').bind(a.id),
    ]);
    return { ok: true };
  }

  /** Cierra la sesión en todos los teléfonos de la cuenta (también este). */
  async logoutAll(token) {
    const me = await this.authenticate(token);
    await this.db.prepare('DELETE FROM sessions WHERE account_id = ?').bind(me.id).run();
    return { ok: true };
  }

  async logout(token) {
    if (token) {
      await this.db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(await sha256(token)).run();
    }
    return { ok: true };
  }

  /**
   * Cuenta de la sesión. Además renueva la sesión: vuelve a durar
   * SESSION_DAYS desde ahora (la app la llama al abrirse con conexión), así
   * quien usa la app no tiene que volver a iniciar sesión.
   */
  async me(token) {
    const account = await this.authenticate(token);
    const expires = this.now() + R.SESSION_DAYS * 24 * 60 * MIN;
    await this.db
      .prepare('UPDATE sessions SET expires_at = ? WHERE token_hash = ?')
      .bind(expires, await sha256(token))
      .run();
    return { account: publicAccount(account), expiresAt: new Date(expires).toISOString() };
  }

  // ───────────────────── Administrador y organizadores ─────────────────────

  /** Administrador u organizador (el organizador, solo su comunidad). */
  async requireManager(token) {
    const a = await this.authenticate(token);
    if (a.role !== 'admin' && a.role !== 'organizer') {
      throw new ApiError(403, 'Solo el administrador o un organizador puede hacer esto.');
    }
    return a;
  }

  /**
   * Cuenta [id] que [me] puede gestionar: el administrador, cualquiera; el
   * organizador, las de su comunidad con rol jugador, ayudante o árbitro (no
   * la del administrador ni la suya).
   */
  async managed(me, id) {
    const a = await this.byId(id);
    if (me.role === 'admin') return a;
    if (a.community_id !== me.community_id || !R.COMMUNITY_ROLES.includes(a.role) || a.id === me.id) {
      throw new ApiError(403, 'Solo puedes gestionar cuentas de jugadores, ayudantes y árbitros de tu comunidad.');
    }
    return a;
  }

  /**
   * Cuentas sin confirmar de la comunidad (el administrador, todas), para
   * avisar a quien las gestiona. Solo las que llevan más de 10 min sin
   * confirmar (antes, lo normal es que el jugador ponga su código) y de los
   * últimos 7 días. Pocas filas: se pide en cada sincronización.
   */
  async pendingAccounts(token) {
    const me = await this.requireManager(token);
    const now = this.now();
    const from = new Date(now - 7 * 24 * 60 * MIN).toISOString();
    const to = new Date(now - 10 * MIN).toISOString();
    const sql =
      'SELECT id, username, nickname, alias, created_at FROM accounts WHERE verified = 0 AND created_at >= ? AND created_at <= ?';
    const r =
      me.role === 'admin'
        ? await this.db.prepare(`${sql} ORDER BY created_at DESC LIMIT 20`).bind(from, to).all()
        : await this.db
            .prepare(`${sql} AND community_id = ? ORDER BY created_at DESC LIMIT 20`)
            .bind(from, to, me.community_id)
            .all();
    // Cuentas confirmadas que dicen haber jugado antes y aún no tienen ficha:
    // hay que vincularles la suya.
    const sql2 =
      'SELECT id, username, nickname, alias, created_at FROM accounts WHERE verified = 1 AND played_before = 1 AND player_id IS NULL';
    let link = { results: [] };
    try {
      link =
        me.role === 'admin'
          ? await this.db.prepare(`${sql2} ORDER BY created_at DESC LIMIT 20`).all()
          : await this.db.prepare(`${sql2} AND community_id = ? ORDER BY created_at DESC LIMIT 20`).bind(me.community_id).all();
    } catch {
      // Sin la migración 0016: no hay nada que avisar.
    }
    const out = (a) => ({
      id: a.id,
      username: a.username,
      nickname: a.nickname,
      alias: a.alias ?? null,
      createdAt: a.created_at,
    });
    return { accounts: (r.results ?? []).map(out), toLink: (link.results ?? []).map(out) };
  }

  async listAccounts(token) {
    const me = await this.requireManager(token);
    const r =
      me.role === 'admin'
        ? await this.db.prepare('SELECT * FROM accounts ORDER BY username').all()
        : await this.db
            .prepare('SELECT * FROM accounts WHERE community_id = ? ORDER BY username')
            .bind(me.community_id)
            .all();
    return { accounts: (r.results ?? []).map(publicAccount) };
  }

  /**
   * Cambia el rol. El administrador, cualquiera (un solo organizador por
   * comunidad). El organizador da y quita Jugador, Ayudante y Árbitro en su
   * comunidad (sin límite de ayudantes ni de árbitros).
   */
  async setRole(token, id, { role }) {
    const me = await this.requireManager(token);
    if (!R.ROLES.includes(role)) throw bad('Rol no válido.');
    if (me.role !== 'admin' && !R.COMMUNITY_ROLES.includes(role)) {
      throw new ApiError(403, 'Solo el administrador puede dar ese rol.');
    }
    if (id === me.id && role !== me.role) {
      throw bad('No puedes cambiar tu propio rol.');
    }
    const a = await this.managed(me, id);
    if (role === 'organizer' && a.role !== 'organizer') {
      const other = await this.db
        .prepare("SELECT username FROM accounts WHERE community_id = ? AND role = 'organizer' AND id <> ? LIMIT 1")
        .bind(a.community_id, id)
        .first();
      if (other && R.MAX_ORGANIZERS <= 1) {
        throw bad(`Ya hay un organizador en la comunidad (@${other.username}): cámbiale el rol antes.`);
      }
    }
    await this.db
      .prepare('UPDATE accounts SET role = ?, updated_at = ? WHERE id = ?')
      .bind(role, this.iso(), id)
      .run();
    return { account: publicAccount(await this.byId(id)) };
  }

  async linkPlayer(token, id, { playerId }) {
    const me = await this.requireManager(token);
    const a = await this.managed(me, id);
    const pid = playerId ? String(playerId) : null;
    if (pid) {
      const other = await this.db
        .prepare('SELECT username FROM accounts WHERE player_id = ? AND id <> ?')
        .bind(pid, id)
        .first();
      if (other) throw new ApiError(409, `Esa ficha ya está vinculada a @${other.username}.`);
    }
    await this.db
      .prepare('UPDATE accounts SET player_id = ?, updated_at = ? WHERE id = ?')
      .bind(pid, this.iso(), id)
      .run();
    if (pid) await syncLinkedPlayer(this.db, this.now(), { ...a, player_id: pid }, me.id);
    return { account: publicAccount(await this.byId(id)) };
  }

  /**
   * Borra una cuenta (no la propia). La ficha de jugador NO se borra: se
   * queda en la base, sin cuenta vinculada. Se van sus sesiones, solicitudes,
   * avisos de mesa y puestos de juez.
   */
  async deleteAccount(token, id) {
    const me = await this.requireManager(token);
    if (id === me.id) throw bad('No puedes borrar tu propia cuenta.');
    const a = await this.managed(me, id);
    await this.db.batch([
      this.db.prepare('DELETE FROM sessions WHERE account_id = ?').bind(id),
      this.db.prepare('DELETE FROM registrations WHERE account_id = ?').bind(id),
      this.db.prepare('DELETE FROM play_actions WHERE account_id = ?').bind(id),
      this.db.prepare('DELETE FROM tournament_staff WHERE account_id = ?').bind(id),
      this.db.prepare('DELETE FROM tournament_control WHERE account_id = ?').bind(id),
      this.db.prepare('DELETE FROM codes WHERE email = ?').bind(a.email),
      this.db.prepare('DELETE FROM accounts WHERE id = ?').bind(id),
    ]);
    return { ok: true, playerId: a.player_id ?? null };
  }

  /** Diagnóstico: envía un correo de prueba al Gmail del administrador y
   *  devuelve el error exacto si falla. */
  async mailTest(token) {
    const me = await this.requireAdmin(token);
    const provider = mailProvider(this.env);
    if (!provider) {
      return {
        ok: false,
        provider: null,
        error:
          'No hay correo configurado: faltan GMAIL_USER y GMAIL_APP_PASSWORD ' +
          '(o SendPulse/Brevo con MAIL_FROM).',
      };
    }
    try {
      await this.send(me.email, this.newCode(), 'test');
      return { ok: true, provider, to: me.email };
    } catch (e) {
      return { ok: false, provider, to: me.email, error: String(e?.message ?? e).slice(0, 300) };
    }
  }

  /** Código para poner contraseña nueva, para mandarlo por WhatsApp
   *  cuando el correo no llega. Vale 15 minutos. */
  async adminResetCode(token, id) {
    const me = await this.requireManager(token);
    const a = await this.managed(me, id);
    const code = this.newCode();
    await this.db
      .prepare(
        'INSERT OR REPLACE INTO codes (email, purpose, code_hash, expires_at, attempts) VALUES (?, ?, ?, ?, 0)',
      )
      .bind(a.email, 'reset', await sha256(`${a.email}|reset|${code}`), this.now() + R.CODE_MINUTES * MIN)
      .run();
    return { code, email: a.email, username: a.username };
  }

  async verifyManually(token, id) {
    const me = await this.requireManager(token);
    const a = await this.managed(me, id);
    await this.db.batch([
      this.db.prepare('UPDATE accounts SET verified = 1, updated_at = ? WHERE id = ?').bind(this.iso(), id),
      this.db.prepare("DELETE FROM codes WHERE email = ? AND purpose = 'verify'").bind(a.email),
    ]);
    await this.autoPlayer(a, me.id);
    return { account: publicAccount(await this.byId(id)) };
  }

  /** Al confirmar el Gmail: quien dijo que nunca jugó recibe su ficha nueva. */
  async autoPlayer(a, by = a.id) {
    if (a.player_id || a.played_before !== 0) return;
    await createPlayerFor(this.db, this.now(), a, by);
  }

  /**
   * Ficha nueva (vacía) para una cuenta sin ficha: dijo que ya jugó pero no
   * se encuentra la suya, o es una cuenta de antes de la pregunta.
   */
  async newPlayer(token, id) {
    const me = await this.requireManager(token);
    const a = await this.managed(me, id);
    if (a.player_id) throw new ApiError(409, 'Esa cuenta ya tiene ficha.');
    await createPlayerFor(this.db, this.now(), a, me.id);
    return { account: publicAccount(await this.byId(id)) };
  }
}
