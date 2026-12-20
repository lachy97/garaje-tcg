// Reglas de las cuentas: las mismas que lib/core/auth/auth_rules.dart.

export const SESSION_DAYS = 30;
export const CODE_LENGTH = 6;
export const CODE_MINUTES = 15;
export const MAX_CODE_ATTEMPTS = 5;
export const MAX_CODES_PER_HOUR = 3;
export const RESEND_SECONDS = 60;
export const MAX_LOGIN_FAILS = 10;
export const LOGIN_FAIL_MINUTES = 15;

export const ROLES = ['admin', 'organizer', 'judge', 'helper', 'player'];

/** Roles que el organizador da y quita en su comunidad (árbitro = 'judge'). */
export const COMMUNITY_ROLES = ['player', 'helper', 'judge'];

/** Organizadores por comunidad. */
export const MAX_ORGANIZERS = 1;

export const normalizeUsername = (s) => String(s ?? '').trim().toLowerCase();
export const normalizeEmail = (s) =>
  String(s ?? '').trim().toLowerCase().replace(/@googlemail\.com$/, '@gmail.com');
export const looksLikeEmail = (s) => String(s ?? '').includes('@');

export function validateUsername(raw) {
  const s = normalizeUsername(raw);
  if (s.length < 3) return 'El usuario debe tener al menos 3 caracteres';
  if (s.length > 20) return 'El usuario puede tener como máximo 20 caracteres';
  if (!/^[a-z0-9_.]+$/.test(s)) return 'Usa solo letras sin tilde, números, punto o guion bajo';
  return null;
}

export function validateEmail(raw) {
  const s = normalizeEmail(raw);
  if (!s) return 'Escribe tu Gmail';
  if (!/^[a-z0-9.+_-]+@gmail\.com$/.test(s)) return 'Tiene que ser un correo de Gmail (…@gmail.com)';
  return null;
}

export function validatePassword(s) {
  s = String(s ?? '');
  if (s.length < 8) return 'La contraseña debe tener al menos 8 caracteres';
  if (s.length > 128) return 'La contraseña es demasiado larga';
  if (!/[A-Za-z]/.test(s) || !/[0-9]/.test(s)) return 'La contraseña debe tener letras y números';
  return null;
}

export function validateNickname(s) {
  const t = String(s ?? '').trim();
  if (!t) return 'Escribe tu nombre';
  if (t.length > 30) return 'El nombre puede tener como máximo 30 caracteres';
  return null;
}

export const cleanPhone = (s) => String(s ?? '').replace(/[\s-]/g, '');

export function validatePhone(s) {
  const t = cleanPhone(s);
  if (!t) return null;
  if (!/^\+?[0-9]{8,15}$/.test(t)) return 'Teléfono no válido';
  return null;
}

export function validateCode(s) {
  return /^[0-9]{6}$/.test(String(s ?? '').trim()) ? null : 'El código tiene 6 dígitos';
}

// ───────────────────── Hora de la comunidad ─────────────────────

/**
 * Diferencia con UTC (minutos) de la hora de la comunidad (Cuba) en el
 * instante [ms]. Horario de verano (UTC-4) del segundo domingo de marzo al
 * primer domingo de noviembre; el resto, UTC-5. Excepción: en 2026 Cuba no
 * atrasó los relojes en noviembre y sigue en UTC-4 hasta el 7/11/2027.
 * Igual que lib/core/time/community_time.dart.
 */
export function communityOffsetMinutes(ms) {
  const y = new Date(ms).getUTCFullYear();
  const sunday = (year, month, n) => {
    const first = new Date(Date.UTC(year, month, 1)).getUTCDay();
    return 1 + ((7 - first) % 7) + 7 * (n - 1);
  };
  // Cambios a las 00:00 (marzo, hora normal) y 01:00 (noviembre, hora de
  // verano) de Cuba: los dos son las 05:00 UTC.
  const start = Date.UTC(y, 2, sunday(y, 2, 2), 5);
  const end = Date.UTC(y, 10, sunday(y, 10, 1), 5);
  if (ms >= start && ms < end) return -240;
  if (ms >= Date.UTC(2026, 10, 1, 5) && ms < Date.UTC(2027, 2, 14, 5)) return -240;
  return -300;
}

/**
 * Instante (ms) de una fecha y hora "de pared" de la comunidad: la que el
 * organizador escribió, sin importar la zona horaria de su teléfono
 * ("2026-12-20T11:00:00.000Z", "2026-12-20T11:00:00.000 -05:00" o
 * "2026-12-20 11:00"). null si no se entiende.
 */
export function communityWallToMs(text) {
  const m = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?/.exec(String(text ?? ''));
  if (!m) return null;
  const wall = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +(m[6] ?? 0));
  let ms = wall + 300 * 60000;
  ms = wall - communityOffsetMinutes(ms) * 60000;
  return wall - communityOffsetMinutes(ms) * 60000;
}
