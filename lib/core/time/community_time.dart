/// Hora de referencia de la app (20/12/2026).
///
/// Problema: muchos teléfonos de la comunidad tienen la hora mal. En
/// noviembre de 2026 Cuba no atrasó los relojes (sigue en UTC-4 hasta el
/// 7/11/2027), pero los teléfonos con la zona horaria vieja pasaron solos a
/// UTC-5; otros adelantaron la hora a mano y su reloj interno quedó una hora
/// por delante. Así, el tiempo de las rondas salía distinto en cada teléfono
/// y la inscripción se cerraba antes de la hora puesta.
///
/// Solución:
/// - **Ahora** = la hora del servidor ([appNow]). Cada respuesta del servidor
///   trae su hora (`x-server-time`) y aquí se guarda la diferencia con el
///   reloj del teléfono. Los relojes de ronda se guardan y se calculan con
///   ella, así que todos los teléfonos ven lo mismo.
/// - **Fechas y horas escritas** (la hora de inicio de un torneo) = hora de
///   pared de la comunidad (Cuba), sin importar la zona del teléfono. Se
///   guardan como `DateTime.utc` con los números que escribió el organizador
///   ("flotante": 11:00 se guarda 11:00Z) y se convierten a un instante con
///   las reglas de Cuba ([communityWallToInstant]). El servidor hace lo mismo
///   (`server/src/rules.js`).
library;

import 'package:shared_preferences/shared_preferences.dart';

/// Diferencia entre la hora del servidor y la del teléfono.
abstract final class AppClock {
  static Duration _offset = Duration.zero;
  static bool _loaded = false;
  static const _key = 'clock.offsetMs';

  static Duration get offset => _offset;

  /// Recupera la última diferencia conocida (para cuando no hay conexión).
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(_key);
      if (ms != null) _offset = Duration(milliseconds: ms);
    } catch (_) {}
  }

  /// Hora del servidor ([serverMs]) en una respuesta pedida en [sent] y
  /// recibida en [received] (reloj del teléfono). Se toma la mitad del viaje.
  static void observe(int serverMs, DateTime sent, DateTime received) {
    final rtt = received.difference(sent);
    // Respuestas muy lentas: poco fiables.
    if (rtt > const Duration(seconds: 10) || rtt.isNegative) return;
    final mid = sent.add(rtt ~/ 2);
    final next = DateTime.fromMillisecondsSinceEpoch(serverMs, isUtc: true).difference(mid.toUtc());
    // Cambios de menos de 1 s no se guardan (evita escrituras continuas).
    if ((next - _offset).abs() < const Duration(seconds: 1)) return;
    _offset = next;
    SharedPreferences.getInstance().then((p) => p.setInt(_key, next.inMilliseconds)).catchError((_) => true);
  }

  /// Solo para pruebas.
  static void setOffsetForTest(Duration d) => _offset = d;
}

/// Ahora (UTC), con la hora del servidor.
DateTime appNow() => DateTime.now().toUtc().add(AppClock.offset);

/// Diferencia con UTC de la hora de la comunidad (Cuba) en el instante
/// [instant]: UTC-4 del segundo domingo de marzo al primer domingo de
/// noviembre, y UTC-5 el resto. Excepción: en 2026 no se atrasó la hora y
/// sigue UTC-4 hasta el 7/11/2027.
Duration communityOffset(DateTime instant) {
  final ms = instant.toUtc().millisecondsSinceEpoch;
  final y = instant.toUtc().year;
  int sunday(int month, int n) {
    final first = DateTime.utc(y, month, 1).weekday % 7; // 0 = domingo
    return 1 + ((7 - first) % 7) + 7 * (n - 1);
  }

  // Cambios a las 00:00 (marzo) y 01:00 (noviembre) de Cuba = 05:00 UTC.
  final start = DateTime.utc(y, 3, sunday(3, 2), 5).millisecondsSinceEpoch;
  final end = DateTime.utc(y, 11, sunday(11, 1), 5).millisecondsSinceEpoch;
  if (ms >= start && ms < end) return const Duration(hours: -4);
  if (ms >= DateTime.utc(2026, 11, 1, 5).millisecondsSinceEpoch &&
      ms < DateTime.utc(2027, 3, 14, 5).millisecondsSinceEpoch) {
    return const Duration(hours: -4);
  }
  return const Duration(hours: -5);
}

/// Hora de pared de la comunidad en [instant], como `DateTime.utc` flotante.
DateTime communityWall(DateTime instant) {
  final u = instant.toUtc();
  return u.add(communityOffset(u));
}

/// Hoy y ahora en la comunidad (flotante).
DateTime communityNow() => communityWall(appNow());

/// Instante (UTC) de una hora de pared de la comunidad. Usa los números de
/// [wall] tal cual (año, mes, día, hora, minuto), sea UTC o local.
DateTime communityWallToInstant(DateTime wall) {
  final w = DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute, wall.second);
  var guess = w.subtract(const Duration(hours: -5));
  guess = w.subtract(communityOffset(guess));
  return w.subtract(communityOffset(guess));
}

/// Hora de pared flotante con esos números.
DateTime communityWallOf(int year, int month, int day, [int hour = 0, int minute = 0]) =>
    DateTime.utc(year, month, day, hour, minute);

/// Fecha y hora de pared de un texto del servidor ("2026-12-20T11:00:00.000Z"
/// o "… -05:00"): los números tal cual, como `DateTime.utc` flotante.
DateTime? parseCommunityWall(Object? raw) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})').firstMatch('${raw ?? ''}');
  if (m == null) return null;
  int g(int i) => int.parse(m.group(i)!);
  return DateTime.utc(g(1), g(2), g(3), g(4), g(5));
}
