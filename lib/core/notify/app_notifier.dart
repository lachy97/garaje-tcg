import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../platform/browser_notify.dart' if (dart.library.js_interop) '../platform/browser_notify_web.dart';
import '../../features/tournaments/presentation/my_table.dart';
import '../auth/account.dart';
import '../auth/auth_providers.dart';
import '../auth/http_auth_api.dart';
import '../db/app_database.dart';
import '../db/database_provider.dart';
import '../play/play.dart';
import '../registrations/registrations.dart';
import 'tournament_keeper.dart';
import '../time/community_time.dart';

/// Botones del aviso de solicitud nueva: "reg:acc|torneo|solicitud".
const kAcceptRequest = 'reg:acc|';
const kRejectRequest = 'reg:rej|';

/// Avisos en el teléfono sin servicios de Google: los genera la propia app
/// cuando sincroniza (cada 30 s con la app abierta o recién cerrada). Si el
/// sistema cierra la app, los avisos llegan al volver a abrirla.
class AppNotifier {
  AppNotifier._();

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    // Versión web: sin avisos del sistema (se ven al abrir la página).
    if (_ready || kIsWeb) return;
    try {
      await _plugin.initialize(
        const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
        onDidReceiveNotificationResponse: _response,
      );
      _ready = true;
      // La app se abrió tocando un aviso (o uno de sus botones).
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final r = launch?.notificationResponse;
      if ((launch?.didNotificationLaunchApp ?? false) && r != null) _response(r);
    } catch (_) {
      // Sin avisos en este teléfono: la app sigue igual.
    }
  }

  /// Abre una pantalla de la app (la pone el router al arrancar).
  static void Function(String route)? _open;
  static String? _pending;

  /// Tocar el aviso abre su pantalla; tocar un botón (Aceptar / Rechazar)
  /// hace esa acción.
  static void _response(NotificationResponse r) {
    final action = r.actionId;
    if (action != null && action.isNotEmpty) {
      final run = _onAction;
      if (run == null) {
        _pendingActions.add(action); // la app aún no está lista
      } else {
        run(action);
      }
      return;
    }
    _handle(r.payload);
  }

  static void Function(String action)? _onAction;
  static final List<String> _pendingActions = [];

  /// Quién hace las acciones de los botones de los avisos (la pone la app
  /// al arrancar, con acceso a la base y al servidor).
  static void attachActions(void Function(String action) run) {
    _onAction = run;
    final pending = [..._pendingActions];
    _pendingActions.clear();
    for (final a in pending) {
      run(a);
    }
  }

  static void _handle(String? route) {
    if (route == null || route.isEmpty) return;
    final open = _open;
    if (open == null) {
      _pending = route; // la app aún no está lista
    } else {
      open(route);
    }
  }

  /// Al tocar un aviso se abre su pantalla (p. ej. las solicitudes del torneo).
  static void attach(void Function(String route) open) {
    _open = open;
    final p = _pending;
    _pending = null;
    if (p != null) open(p);
  }

  /// Android 13+: pide permiso para mostrar avisos (una vez). En la web, el
  /// permiso del navegador.
  static Future<void> requestPermission() async {
    if (kIsWeb) {
      await BrowserNotify.request();
      return;
    }
    await init();
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }

  static bool _asked = false;

  /// La primera vez que se entra a la app: pedir permiso para los avisos.
  static Future<void> askOnce() async {
    if (_asked) return;
    _asked = true;
    final p = await SharedPreferences.getInstance();
    if (p.getBool('notify.asked') ?? false) return;
    await p.setBool('notify.asked', true);
    await requestPermission();
  }

  /// [route]: pantalla que se abre al tocar el aviso. [actions]: botones
  /// (id, texto); al tocarlos se abre la app y hace la acción.
  static Future<void> show(
    String key,
    String title,
    String body, {
    String? route,
    List<(String, String)> actions = const [],
  }) async {
    // Versión web: aviso del navegador; al tocarlo se abre su pantalla (los
    // botones Aceptar/Rechazar no existen ahí: se hace desde la solicitud).
    if (kIsWeb) {
      BrowserNotify.show(key, title, body, onClick: () => _handle(route));
      return;
    }
    await init();
    if (!_ready) return;
    try {
      await _plugin.show(
        key.hashCode & 0x7fffffff,
        title,
        body,
        payload: route,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'garage_avisos',
            'Avisos del torneo',
            channelDescription: 'Ronda nueva, tu mesa, el tiempo, resultados y avisos del árbitro',
            importance: Importance.high,
            priority: Priority.high,
            // Icono pequeño: la casa del logo en blanco (Android lo tiñe).
            icon: 'ic_notification',
            color: AppColors.palette.neon,
            actions: [
              for (final (id, label) in actions)
                AndroidNotificationAction(id, label, showsUserInterface: true, cancelNotification: true),
            ],
          ),
        ),
      );
    } catch (_) {}
  }
}

/// Avisos activados en Ajustes (por defecto, sí).
class NotifyEnabledController extends Notifier<bool> {
  static const key = 'notify.enabled';

  @override
  bool build() {
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool(key);
      if (v != null && ref.mounted && v != state) state = v;
    });
    return true;
  }

  Future<void> set(bool on) async {
    state = on;
    final p = await SharedPreferences.getInstance();
    await p.setBool(key, on);
    if (on) await AppNotifier.requestPermission();
  }
}

final notifyEnabledProvider = NotifierProvider<NotifyEnabledController, bool>(NotifyEnabledController.new);

const _seenKey = 'notify.seen';

/// Mantener la app activa (aviso fijo) durante los torneos en juego.
const _backgroundKey = 'notify.background';

class KeepAliveController extends Notifier<bool> {
  @override
  bool build() {
    SharedPreferences.getInstance().then((p) {
      final v = p.getBool(_backgroundKey);
      if (v != null && ref.mounted && v != state) state = v;
    });
    return true;
  }

  Future<void> set(bool on) async {
    state = on;
    final p = await SharedPreferences.getInstance();
    await p.setBool(_backgroundKey, on);
    if (!on) await TournamentKeeper.set(false);
  }
}

final keepAliveProvider = NotifierProvider<KeepAliveController, bool>(KeepAliveController.new);

/// Revisa si hay algo nuevo que avisar. No lanza nunca.
bool _checking = false;

Future<void> checkNotifications(Ref ref) async {
  if (_checking) return;
  _checking = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!(prefs.getBool(NotifyEnabledController.key) ?? true)) {
      await TournamentKeeper.set(false);
      return;
    }
    var playing = 0; // mesas mías en torneos en juego
    final session = ref.read(sessionProvider).value;
    final http = ref.read(authApiProvider);
    if (session == null || http is! HttpAuthApi) {
      await TournamentKeeper.set(false);
      return;
    }
    final seen = (prefs.getStringList(_seenKey) ?? const <String>[]).toSet();
    final fresh = <String>[];

    // [slot]: avisos que se sustituyen (reportado → confirmado de una mesa).
    Future<void> notify(
      String key,
      String title,
      String body, {
      String? route,
      String? slot,
      List<(String, String)> actions = const [],
    }) async {
      if (seen.contains(key) || fresh.contains(key)) return;
      fresh.add(key);
      await AppNotifier.show(slot ?? key, title, body, route: route, actions: actions);
    }

    String tournament(String id) => '/torneos/${Uri.encodeComponent(id)}';

    final account = session.account;
    final play = PlayApi(http, session);
    final pid = account.playerId;

    // ── Jugador: mi mesa, el tiempo y el resultado del rival ──
    if (pid != null) {
      final tables = await ref.read(myTablesProvider(pid).future);
      playing = tables.length;
      for (final t in tables) {
        final base = '${t.tournamentId}:${t.roundLabel}';
        // Sin el mazo del rival: no se sabe hasta que termina el torneo.
        await notify(
          'table:$base',
          '${t.tournamentName} · ${t.roundLabel}',
          t.bye ? 'Tienes BYE (ganas 2-0).' : 'Mesa ${t.table ?? '?'} contra ${t.opponent ?? '?'}.',
          route: '/torneos',
        );
        if (t.bye || t.score != null) continue;
        final start = t.timerStartedAt;
        // En pausa: sin avisos de tiempo.
        if (start != null && t.timerPausedAt == null) {
          final left = Duration(minutes: t.roundMinutes) - appNow().difference(start);
          if (left <= Duration.zero) {
            await notify('time0:$base', 'Se acabó el tiempo', 'Mesa ${t.table ?? '?'}: reporta tu resultado.',
                route: '/torneos');
          } else if (left <= const Duration(minutes: 5)) {
            await notify('time5:$base', 'Quedan ${left.inMinutes + 1} minutos', 'Mesa ${t.table ?? '?'} · ${t.tournamentName}',
                route: '/torneos');
          }
        }
        for (final a in await play.mine(t.tournamentId)) {
          if (a.kind == PlayKind.report && a.status == PlayStatus.proposed && a.playerId != pid && a.matchId == t.matchId) {
            await notify('confirm:${a.id}', '${a.nickname ?? 'Tu rival'} reportó el resultado',
                '${a.score?.outcome(asP1: t.iAmP1) ?? ''}: confírmalo en Torneos.',
                route: '/torneos');
          }
        }
      }
    }

    // ── Inscripción desde la app: cambios en mis solicitudes ──
    try {
      final regs = await RegistrationsApi(http, session).mine();
      final names = {for (final o in regs.open) o.id: o.name};
      for (final r in regs.requests.values) {
        final name = names[r.tournamentId] ?? 'el torneo';
        final msg = switch (r.status) {
          RegistrationStatus.accepted || RegistrationStatus.registered => 'Te aceptaron en $name.',
          RegistrationStatus.rejected => 'No te aceptaron en $name${r.reason == null ? '' : ': ${r.reason}'}.',
          RegistrationStatus.waitlist => 'Estás en la lista de espera de $name (puesto ${r.waitPosition ?? '?'}).',
          _ => null,
        };
        // Aceptada y luego inscrita es el mismo aviso.
        final state = r.status == RegistrationStatus.registered ? RegistrationStatus.accepted : r.status;
        if (msg != null) await notify('reg:${r.id}:${state.name}', 'Inscripción', msg);
      }
    } on AuthException {
      // Servidor sin inscripciones desde la app.
    }

    // ── Organizador y jueces: llamadas al juez, resultados en disputa y
    // solicitudes nuevas ──
    final db = ref.read(databaseProvider);
    final role = account.role;
    final judging = await play.judging().catchError((_) => <String>{});
    final mine = role == AppRole.admin || role == AppRole.organizer;
    final live = <Tournament>[];
    final draft = <Tournament>[];
    for (final t in await db.tournamentsDao.watchAll().first) {
      final relevant = mine || judging.contains(t.id);
      if (!relevant) continue;
      if (t.status == TournamentStatus.swiss || t.status == TournamentStatus.topCut) live.add(t);
      if (mine && t.status == TournamentStatus.draft && t.onlineRegistration) draft.add(t);
    }
    // "Pedro ganó 2-1": el marcador desde quien reportó (se guarda desde el
    // jugador 1 de la mesa).
    Future<String> said(PlayAction a) async {
      final who = a.nickname ?? '?';
      final score = a.score;
      if (score == null) return '$who reportó';
      final m = a.matchId == null ? null : await db.tournamentsDao.matchById(a.matchId!);
      return score.said(who, asP1: m == null || m.player1Id == a.playerId);
    }

    for (final t in live) {
      List<PlayAction> actions;
      try {
        actions = await play.forTournament(t.id);
      } on AuthException {
        continue; // no es suyo (otro organizador)
      }
      for (final a in actions) {
        if (a.kind == PlayKind.judge && a.status == PlayStatus.open) {
          // Sin el nombre del torneo (sobra): quién llama y para qué.
          await notify('judge:${a.id}', 'Llaman al árbitro', '${a.nickname ?? '?'}${a.note == null ? '' : ': ${a.note}'}',
              route: tournament(t.id));
        } else if (a.kind == PlayKind.report && a.status == PlayStatus.disputed) {
          await notify('disp:${a.id}', 'Resultado en disputa', 'Los jugadores no coinciden · ${t.name}',
              route: tournament(t.id));
        } else if (a.kind == PlayKind.report && a.status == PlayStatus.proposed && !judging.contains(t.id)) {
          // Todos los reportes le llegan al organizador: si el rival no
          // confirma, lo puede confirmar él (Rondas → Avisos de los jugadores).
          await notify('rep:${a.id}', 'Resultado reportado',
              '${await said(a)} · falta que confirme el rival',
              route: tournament(t.id), slot: 'mesa:${a.matchId}');
        } else if (a.kind == PlayKind.report && a.status == PlayStatus.confirmed && !judging.contains(t.id)) {
          await notify('ok:${a.id}', 'Resultado confirmado',
              '${await said(a)} · se pone solo al sincronizar',
              route: tournament(t.id), slot: 'mesa:${a.matchId}');
        }
      }
    }
    for (final t in draft) {
      try {
        final reqs = await RegistrationsApi(http, session).forTournament(t.id);
        for (final r in reqs) {
          if (r.status == RegistrationStatus.pending) {
            // Aceptar o rechazar desde el propio aviso. Aceptar, solo si
            // la cuenta ya tiene ficha (si no, hay que elegirla: al tocar el
            // aviso se abren las solicitudes del torneo).
            final ids = '${t.id}|${r.id}';
            await notify(
              'req:${r.id}',
              'Nueva solicitud',
              r.linked
                  ? '${r.nickname} quiere inscribirse en ${t.name}${r.deckName == null ? '' : ' con ${r.deckName}'}.'
                  : '${r.nickname} quiere inscribirse en ${t.name}. Toca para elegir su ficha.',
              route: '${tournament(t.id)}?solicitudes=1',
              actions: [
                if (r.linked) ('$kAcceptRequest$ids', 'Aceptar'),
                ('$kRejectRequest$ids', 'Rechazar'),
              ],
            );
          }
        }
      } on AuthException {
        continue;
      }
    }

    // ── Organizador y administrador: cuentas nuevas por confirmar ──
    if (mine) {
      try {
        final res = await http.request('GET', 'v1/admin/pending-accounts', token: session.token);
        for (final a in (res['accounts'] as List?) ?? const []) {
          if (a is! Map) continue;
          final name = '${a['nickname'] ?? '?'}';
          await notify(
            'acct:${a['id']}',
            'Cuenta nueva por confirmar',
            '$name (@${a['username']}) aún no confirmó su Gmail. Confírmala en Ajustes → Cuenta.',
            route: '/ajustes',
          );
        }
        // Dicen que ya jugaron: falta vincularles su ficha (servidor 1.25).
        for (final a in (res['toLink'] as List?) ?? const []) {
          if (a is! Map) continue;
          final name = '${a['nickname'] ?? '?'}';
          await notify(
            'tolink:${a['id']}',
            'Vincula su ficha',
            '$name (@${a['username']}) ya jugó en la comunidad y aún no tiene su ficha. '
                'Vincúlala en Ajustes → Cuenta → Cuentas.',
            route: '/ajustes',
          );
        }
      } on AuthException {
        // Servidor anterior a la 1.22.
      }
    }

    // Servicio "Torneo en curso": mientras juego, llevo o arbitro un torneo
    // en juego, para que la app siga avisando minimizada.
    final background = prefs.getBool(_backgroundKey) ?? true;
    await TournamentKeeper.set(
      background && (playing > 0 || live.isNotEmpty),
      text: live.isNotEmpty ? live.map((t) => t.name).join(', ') : 'Siguiendo tu mesa y tus avisos',
    );

    if (fresh.isNotEmpty) {
      final all = [...seen, ...fresh];
      await prefs.setStringList(_seenKey, all.length > 400 ? all.sublist(all.length - 400) : all);
    }
  } catch (_) {
    // Sin conexión u otro fallo: se reintenta en la próxima sincronización.
  } finally {
    _checking = false;
  }
}
