import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/account.dart';
import '../auth/auth_api.dart';
import '../auth/auth_providers.dart';
import '../auth/http_auth_api.dart';
import '../db/app_database.dart';
import '../db/database_provider.dart';
import '../../features/tournaments/application/tournament_service.dart';
import '../notify/app_notifier.dart';
import '../play/play.dart';
import '../registrations/registrations.dart';
import 'control.dart';
import 'data_fixes.dart';
import 'sync_schema.dart';

/// Estado de la subida de datos al servidor.
class SyncStatus {
  const SyncStatus({
    this.enabled = false,
    this.download = false,
    this.reason,
    this.pending = 0,
    this.running = false,
    this.lastSync,
    this.lastError,
    this.lastSent = 0,
    this.rejected = 0,
  });

  /// Este teléfono sube datos (organizador/administrador con servidor real).
  final bool enabled;

  /// Teléfono de jugador o juez: baja datos del servidor (no sube).
  final bool download;

  /// Por qué no está activa (para mostrarlo en Ajustes).
  final String? reason;

  /// Cambios en cola.
  final int pending;
  final bool running;
  final DateTime? lastSync;
  final String? lastError;

  /// Filas enviadas en la última sincronización.
  final int lastSent;

  /// Filas que el servidor no aceptó (de otro organizador, inválidas…).
  final int rejected;

  SyncStatus copyWith({
    bool? enabled,
    String? reason,
    int? pending,
    bool? running,
    DateTime? lastSync,
    String? lastError,
    bool clearError = false,
    int? lastSent,
    int? rejected,
  }) =>
      SyncStatus(
        enabled: enabled ?? this.enabled,
        download: download,
        reason: reason ?? this.reason,
        pending: pending ?? this.pending,
        running: running ?? this.running,
        lastSync: lastSync ?? this.lastSync,
        lastError: clearError ? null : (lastError ?? this.lastError),
        lastSent: lastSent ?? this.lastSent,
        rejected: rejected ?? this.rejected,
      );
}

/// Sube al servidor, cada [interval] y al volver a la app, los cambios de
/// la base local (jugadores, mazos, temporadas, torneos…). Funciona sin
/// conexión: los cambios esperan en la cola hasta que haya internet.
class SyncController extends Notifier<SyncStatus> with WidgetsBindingObserver {
  static const interval = Duration(seconds: 30);
  static const batchSize = 200;

  Timer? _timer;
  Timer? _first;
  bool _busy = false;

  /// Última sincronización lanzada por el temporizador o a mano.
  DateTime? _lastRun;
  bool _foreground = true;

  /// Torneos donde esta cuenta es juez (del ciclo anterior).
  Set<String> _judging = const {};

  /// El servidor aún no tiene /v1/poll (versión anterior).
  bool _noPoll = false;

  @override
  SyncStatus build() {
    final session = ref.watch(sessionProvider).value;
    final api = ref.watch(authApiProvider);
    ref.watch(databaseProvider);

    _stop();
    ref.onDispose(_stop);

    // Entrar o salir del modo visitante cambia lo que se sincroniza.
    void onVisitor() => ref.invalidateSelf();
    VisitorMode.on.addListener(onVisitor);
    ref.onDispose(() => VisitorMode.on.removeListener(onVisitor));

    final String? reason;
    if (api is! HttpAuthApi) {
      reason = 'La app aún no está conectada al servidor.';
    } else if (session == null && !VisitorMode.on.value) {
      reason = 'Inicia sesión con una cuenta de organizador.';
    } else {
      reason = null;
    }
    if (reason != null) return SyncStatus(reason: reason);
    final role = session?.account.role;
    // Visitante (sin sesión) y jugadores: solo bajan.
    // En la web (iPhone) todos bajan: los torneos se llevan desde Android.
    // Suben (llevan torneos) el administrador y los organizadores, también
    // desde la web (0.4.2); el resto baja.
    final download = role != AppRole.admin && role != AppRole.organizer;

    _timer = Timer.periodic(interval, (_) => sync(force: false));
    WidgetsBinding.instance.addObserver(this);
    // Primera subida al poco de abrir (Timer cancelable: si el proveedor se
    // reconstruye o se descarta antes, no queda una llamada suelta).
    _first = Timer(const Duration(seconds: 3), sync);
    return SyncStatus(enabled: true, download: download);
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _first?.cancel();
    _first = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // Al minimizar y volver se sincroniza, pero no más de una vez cada
    // [lifecycleCooldown] (minimizar y abrir seguido no repite la consulta).
    final recent = _lastRun != null && DateTime.now().difference(_lastRun!) < lifecycleCooldown;
    if (s == AppLifecycleState.resumed) {
      _foreground = true;
      if (!recent) sync();
    }
    if (s == AppLifecycleState.paused) {
      _foreground = false;
      if (!recent) sync(); // lo último antes de salir
    }
  }

  static const lifecycleCooldown = Duration(seconds: 30);

  /// Cada cuánto sincronizar: rápido solo cuando hay un torneo en juego (el
  /// plan gratis del servidor admite 100.000 peticiones al día).
  /// - Torneo en juego: 30 s con la app abierta, 60 s minimizada.
  /// - Inscripción desde la app abierta: 60 s / 5 min.
  /// - Si no: 2 min / 5 min.
  Future<Duration> _every() async {
    final rows = await _db
        .customSelect("SELECT status, online_registration AS o FROM tournaments WHERE deleted_at IS NULL AND status <> 'finished'")
        .get();
    final live = rows.any((r) => r.read<String>('status') != 'draft');
    final open = rows.any((r) => r.read<String>('status') == 'draft' && r.read<bool>('o'));
    if (live) return Duration(seconds: _foreground ? 30 : 60);
    if (open) return Duration(seconds: _foreground ? 60 : 300);
    return Duration(seconds: _foreground ? 120 : 300);
  }

  AppDatabase get _db => ref.read(databaseProvider);

  /// Pendientes sin lanzar (para los caminos de error).
  Future<int?> _pendingOrNull() async {
    try {
      return await _pendingCount();
    } catch (_) {
      return null;
    }
  }

  Future<int> _pendingCount() async {
    final r = await _db.customSelect('SELECT COUNT(*) AS n FROM sync_outbox').getSingle();
    return r.read<int>('n');
  }

  Future<String?> _state(String k) async {
    final r = await _db
        .customSelect('SELECT v FROM sync_state WHERE k = ?', variables: [Variable.withString(k)])
        .getSingleOrNull();
    return r?.read<String?>('v');
  }

  Future<void> _setState(String k, String v) => _db.customStatement(
      'INSERT OR REPLACE INTO sync_state (k, v) VALUES (?, ?)', [k, v]);

  /// Teléfono de jugador: vuelve a bajar todo desde el principio.
  Future<void> redownloadAll() async {
    if (!ref.mounted) return;
    final id = ref.read(sessionProvider).value?.account.id;
    if (id == null) return;
    await _db.customStatement('DELETE FROM sync_state WHERE k = ?', ['pull_seq:$id']);
    if (!ref.mounted) return;
    await sync();
  }

  /// Vuelve a poner en cola todas las filas (por si el servidor perdió algo).
  Future<void> resendAll() async {
    if (!ref.mounted) return;
    await enqueueAllRows(_db);
    if (!ref.mounted) return;
    await sync();
  }

  /// Sube lo que haya en la cola. No lanza: deja el error en el estado.
  /// [force] = false (temporizador): solo si ya toca según [_every].
  Future<void> sync({bool force = true}) async {
    // El temporizador o el ciclo de vida pueden llamar con el proveedor ya
    // descartado: entonces no se puede usar ref ni state.
    if (!ref.mounted || !state.enabled || _busy) return;
    final session = ref.read(sessionProvider).value;
    final api = ref.read(authApiProvider);
    if (api is! HttpAuthApi) return;
    if (session == null) {
      // Visitante: solo lo público.
      if (VisitorMode.on.value) await _syncVisitor(api, force: force);
      return;
    }
    if (!force && _lastRun != null) {
      try {
        // Margen de 3 s: el temporizador no cae justo a los 30 s.
        var every = await _every();
        // Con el servidor fallando, se espera más entre intentos (no se le
        // carga más mientras se recupera).
        if (state.lastError != null && every < const Duration(minutes: 2)) {
          every = const Duration(minutes: 2);
        }
        if (DateTime.now().difference(_lastRun!) + const Duration(seconds: 3) < every) return;
      } catch (_) {}
      if (!ref.mounted || _busy) return;
    }
    _lastRun = DateTime.now();
    _busy = true;
    state = state.copyWith(running: true);
    var sent = 0;
    var rejected = 0;
    var lostControl = false;
    try {
      // Todo lo que se va a consultar en este ciclo, en una sola petición.
      await _poll(session, api);
      if (!ref.mounted) return;
      if (state.download) {
        final got = await _pull(session, api);
        if (!ref.mounted) return;
        state = state.copyWith(
          running: false,
          pending: 0,
          lastSync: DateTime.now(),
          lastSent: got,
          clearError: true,
        );
        unawaited(checkNotifications(ref));
        return;
      }
      // Inscripciones desde la app aceptadas: se inscriben aquí (y se suben
      // con el resto de cambios).
      await _applyRegistrations(session, api);
      // Resultados confirmados por los jugadores y drops desde el móvil.
      await _applyPlay(session, api);
      // Correcciones puntuales de datos (una sola vez, se suben con el resto).
      await applyDataFixes(_db);
      // Primera vez que esta cuenta sube desde este teléfono: todo. Salvo si
      // lo que hay aquí vino del servidor (el teléfono o la web ya bajaba
      // datos con esta cuenta, p. ej. antes de que la web pudiera llevar
      // torneos o antes de pasar a organizador): eso ya está en el servidor
      // y subirlo de nuevo pisaría datos más nuevos o incompletos (lo que no
      // se le envía, como el cover de torneos ajenos).
      //
      // Base nueva (teléfono recién instalado o web con los datos del sitio
      // borrados): primero se baja lo del servidor y solo se sube todo si el
      // servidor estaba vacío. Antes se subía todo sin bajar: el catálogo de
      // mazos y la escala de puntos que la app crea al abrir (con ids nuevos)
      // llegaban al servidor duplicados, y en los demás teléfonos el mazo
      // nuevo reemplazaba al de siempre por tener el mismo nombre: los mazos
      // de los torneos "desaparecían" (13/12).
      const key = 'all_enqueued_for';
      if (await _state(key) != session.account.id) {
        final seqKey = 'pull_seq:${session.account.id}';
        if (await _state(seqKey) == null) {
          final got = await _pull(session, api);
          final seq = int.tryParse(await _state(seqKey) ?? '') ?? 0;
          if (got == 0 && seq == 0) await enqueueAllRows(_db);
        }
        await _setState(key, session.account.id);
      }
      while (true) {
        final batch = await _db
            .customSelect('SELECT tbl, row_id, changed_at FROM sync_outbox '
                'ORDER BY changed_at LIMIT $batchSize')
            .get();
        if (batch.isEmpty) break;
        final rows = await _payload(batch);
        final res = await api.request('POST', 'v1/sync/push',
            body: {'rows': rows}, token: session.token);
        final bad = (res['rejected'] as List?) ?? const [];
        rejected += bad.length;
        if (bad.any((b) => b is Map && b['reason'] == 'not_controller')) lostControl = true;
        sent += rows.length - bad.length;
        // Se quitan de la cola solo si no cambiaron mientras se enviaban.
        await _db.transaction(() async {
          for (final e in batch) {
            await _db.customStatement(
              'DELETE FROM sync_outbox WHERE tbl = ? AND row_id = ? AND changed_at = ?',
              [e.read<String>('tbl'), e.read<String>('row_id'), e.read<int>('changed_at')],
            );
          }
        });
        if (batch.length < batchSize || !ref.mounted) break;
      }
      if (!ref.mounted) return;
      // Otro teléfono lleva alguno de estos torneos: se baja todo de nuevo
      // para quedarse con lo que tiene el servidor.
      if (lostControl) await _setState('pull_seq:${session.account.id}', '0');
      // Bajar también: así otro teléfono de la misma cuenta (o el
      // administrador) puede seguir un torneo si este se queda sin batería.
      await _pullOrganizer(session, api);
      if (_noPoll) await _beat(session, api);
      if (!ref.mounted) return;
      final pending = await _pendingCount();
      if (!ref.mounted) return;
      state = state.copyWith(
        running: false,
        pending: pending,
        lastSync: DateTime.now(),
        lastSent: sent,
        rejected: rejected,
        clearError: true,
      );
      unawaited(checkNotifications(ref));
    } on AuthNetworkException catch (e) {
      final pending = await _pendingOrNull();
      if (ref.mounted) state = state.copyWith(running: false, pending: pending, lastError: e.message);
    } on AuthException catch (e) {
      final pending = await _pendingOrNull();
      if (ref.mounted) {
        state = state.copyWith(running: false, pending: pending, lastError: e.message);
        // Sesión vencida o rol cambiado: se actualiza la cuenta.
        if (e.sessionInvalid || e.status == 403) {
          unawaited(ref.read(sessionProvider.notifier).refreshAccount());
        }
      }
    } catch (e) {
      if (ref.mounted) state = state.copyWith(running: false, lastError: 'Error al sincronizar: $e');
    } finally {
      _busy = false;
    }
  }

  /// Solicitudes aceptadas → inscripciones locales; bajas → se quitan.
  /// Si el servidor aún no tiene esta función (versión anterior), se ignora.
  Future<void> _applyRegistrations(Session session, HttpAuthApi api) async {
    try {
      await applyAcceptedRegistrations(
        _db,
        RegistrationsApi(api, session),
        lockedHere: (id) => ref.read(controlsProvider)[id]?.locked ?? false,
      );
    } on AuthNetworkException {
      rethrow;
    } catch (_) {
      // Servidor sin inscripciones desde la app u otro fallo: no frena la subida.
    }
  }

  Future<void> _applyPlay(Session session, HttpAuthApi api) async {
    try {
      await applyPlayActions(_db, ref.read(tournamentServiceProvider), PlayApi(api, session));
    } on AuthNetworkException {
      rethrow;
    } catch (_) {
      // Servidor sin esta función u otro fallo: no frena la subida.
    }
  }

  // ───────────────────── Visitante (sin cuenta) ─────────────────────

  /// Baja lo público (ranking, tier list, mazos, torneos terminados o con
  /// inscripción abierta). Cada 5 min, o al momento si se pide a mano.
  Future<void> _syncVisitor(HttpAuthApi api, {required bool force}) async {
    if (!force && _lastRun != null && DateTime.now().difference(_lastRun!) < const Duration(minutes: 5)) {
      return;
    }
    _lastRun = DateTime.now();
    _busy = true;
    state = state.copyWith(running: true);
    try {
      const seqKey = 'pull_seq:visitor';
      var since = int.tryParse(await _state(seqKey) ?? '') ?? 0;
      // Primera descarga: el servidor no completa torneos (llega todo igual).
      final boot = since == 0;
      var total = 0;
      while (ref.mounted) {
        final res = await api.request('GET', 'v1/public/pull?since=$since${boot ? '&boot=1' : ''}');
        final rows = [
          for (final r in (res['rows'] as List?) ?? const []) (r as Map).cast<String, Object?>(),
        ];
        if (rows.isNotEmpty) await _apply(rows);
        total += rows.length;
        since = (res['seq'] as num?)?.toInt() ?? since;
        await _setState(seqKey, '$since');
        if (res['more'] != true) break;
      }
      if (ref.mounted) {
        state = state.copyWith(running: false, pending: 0, lastSync: DateTime.now(), lastSent: total, clearError: true);
      }
    } on AuthException catch (e) {
      if (ref.mounted) state = state.copyWith(running: false, lastError: e.message);
    } catch (e) {
      if (ref.mounted) state = state.copyWith(running: false, lastError: 'Error al sincronizar: $e');
    } finally {
      _busy = false;
    }
  }

  // ───────────────────── Una petición por ciclo ─────────────────────

  /// Ruta de bajada. [boot]: primera descarga (desde 0); el servidor no
  /// completa torneos aparte porque llegan todas las filas igualmente.
  static String pullPath(int since, {bool boot = false}) =>
      'v1/sync/pull?since=$since${boot ? '&boot=1' : ''}';

  /// Pregunta al servidor, en UNA petición (/v1/poll), todo lo que las
  /// pantallas, los avisos y la sincronización van a consultar en este ciclo,
  /// y lo deja guardado unos segundos en [HttpAuthApi]: las consultas
  /// siguientes ya no salen a internet. Si falla, cada parte se pide sola.
  Future<void> _poll(Session session, HttpAuthApi api) async {
    if (_noPoll) return;
    final account = session.account;
    final organizer = !state.download;
    final since = int.tryParse(await _state('pull_seq:${account.id}') ?? '') ?? 0;
    final tq = await _db
        .customSelect('SELECT id, status, online_registration AS o FROM tournaments '
            "WHERE deleted_at IS NULL AND status <> 'finished'")
        .get();
    final live = [
      for (final r in tq)
        if (r.read<String>('status') != 'draft') r.read<String>('id'),
    ];
    final drafts = [
      for (final r in tq)
        if (r.read<String>('status') == 'draft') (r.read<String>('id'), r.read<bool>('o')),
    ];
    String q(String id) => Uri.encodeQueryComponent(id);
    final gets = <String>[
      pullPath(since, boot: since == 0),
      'v1/me/judging',
      'v1/registrations/mine',
      if (organizer) ...['v1/play/todo', 'v1/registrations/todo'],
      // Cuentas nuevas sin confirmar (aviso al organizador y al administrador).
      if (organizer) 'v1/admin/pending-accounts',
      for (final id in live) ...[
        if (account.playerId != null) 'v1/play/mine?tournament=${q(id)}',
        if (organizer || _judging.contains(id)) 'v1/play?tournament=${q(id)}',
      ],
      if (organizer)
        for (final (id, online) in drafts)
          if (online) 'v1/registrations?tournament=${q(id)}',
    ];
    try {
      final res = await api.request('POST', 'v1/poll', token: session.token, body: {
        'gets': gets.take(30).toList(),
        if (organizer && HttpAuthApi.deviceId != null)
          'beat': [...live, for (final (id, _) in drafts) id],
      });
      HttpAuthApi.prime(session.token, ((res['results'] as Map?) ?? const {}).cast<String, Object?>());
      final judging = (res['results'] as Map?)?['v1/me/judging'];
      if (judging is Map && judging['data'] is Map) {
        _judging = {for (final t in ((judging['data'] as Map)['tournaments'] as List?) ?? const []) '$t'};
      }
      final beat = res['beat'];
      if (beat is Map && ref.mounted) {
        await ref.read(controlsProvider.notifier).replace([
          for (final c in (beat['controls'] as List?) ?? const [])
            TournamentControl.fromJson((c as Map).cast<String, Object?>()),
        ]);
      }
    } on AuthNetworkException {
      rethrow;
    } on AuthException catch (e) {
      // Servidor anterior sin /v1/poll: cada parte se pide sola.
      if (e.message.contains('Ruta no encontrada')) _noPoll = true;
    } catch (_) {
      // Respuesta rara: este ciclo sin guardar nada.
    }
  }

  // ───────────────────── Varios teléfonos por torneo ─────────────────────

  Future<void> _pullOrganizer(Session session, HttpAuthApi api) async {
    try {
      await _pull(session, api);
    } on AuthNetworkException {
      rethrow;
    } catch (_) {
      // Servidor anterior: no frena la subida.
    }
  }

  /// Avisa al servidor de que este teléfono sigue llevando sus torneos y
  /// apunta qué torneos lleva otro teléfono (esos quedan solo para consultar).
  Future<void> _beat(Session session, HttpAuthApi api) async {
    if (HttpAuthApi.deviceId == null) return;
    try {
      final ids = [
        for (final t in await _db.select(_db.tournaments).get())
          if (t.deletedAt == null && t.status != TournamentStatus.finished) t.id,
      ];
      final list = ids.isEmpty ? const <TournamentControl>[] : await ControlApi(api, session).beat(ids);
      if (ref.mounted) await ref.read(controlsProvider.notifier).replace(list);
    } on AuthNetworkException {
      rethrow;
    } catch (_) {
      // Servidor sin esta función: cada teléfono sigue como antes.
    }
  }

  /// Este teléfono pasa a llevar el torneo (el otro se quedó sin batería o
  /// sin datos). Lo que el otro no llegó a subir se pierde.
  Future<void> takeControl(String tournamentId) async {
    final session = ref.read(sessionProvider).value;
    final api = ref.read(authApiProvider);
    if (session == null || api is! HttpAuthApi) {
      throw const AuthException('Sin conexión con el servidor.');
    }
    final c = await ControlApi(api, session).take(tournamentId);
    if (!ref.mounted) return;
    await ref.read(controlsProvider.notifier).put(c);
    // Lo último que subió el otro teléfono, sin pisarlo con lo de aquí: lo
    // que este teléfono tenía en cola de ese torneo ya fue rechazado.
    await _setState('pull_seq:${session.account.id}', '0');
    for (var i = 0; i < 60 && _busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await sync();
  }

  // ───────────────────── Bajar (jugadores y jueces) ─────────────────────

  final Map<String, Set<String>> _columns = {};

  /// Columnas de una tabla local (para ignorar las que no existan aquí).
  Future<Set<String>> _cols(String t) async => _columns[t] ??= {
        for (final r in await _db.customSelect('PRAGMA table_info($t)').get())
          r.read<String>('name'),
      };

  /// Baja los cambios que esta cuenta puede ver y los guarda en la base
  /// local (sin volver a ponerlos en la cola de subida). Devuelve cuántas
  /// filas llegaron.
  Future<int> _pull(Session session, HttpAuthApi api) async {
    final account = session.account;
    // Si cambia la ficha vinculada, se baja todo de nuevo.
    final seqKey = 'pull_seq:${account.id}';
    final playerKey = 'pull_player:${account.id}';
    // Si cambia la ficha o los torneos donde es juez, se baja todo de nuevo.
    var judging = '';
    try {
      judging = ((await PlayApi(api, session).judging()).toList()..sort()).join(',');
    } on AuthNetworkException {
      rethrow;
    } catch (_) {
      // Servidor sin jueces por torneo: no cambia nada.
    }
    final player = '${account.playerId ?? ''}|$judging';
    var since = int.tryParse(await _state(seqKey) ?? '') ?? 0;
    if ((await _state(playerKey) ?? '') != player) since = 0;
    final boot = since == 0;
    var total = 0;
    while (ref.mounted) {
      final res = await api.request('GET', pullPath(since, boot: boot), token: session.token);
      final rows = [
        for (final r in (res['rows'] as List?) ?? const []) (r as Map).cast<String, Object?>(),
      ];
      if (rows.isNotEmpty) await _apply(rows);
      total += rows.length;
      since = (res['seq'] as num?)?.toInt() ?? since;
      await _setState(seqKey, '$since');
      await _setState(playerKey, player);
      if (res['more'] != true) break;
    }
    return total;
  }

  Future<void> _apply(List<Map<String, Object?>> rows) async {
    // Con las claves foráneas desactivadas: las filas pueden llegar en
    // cualquier orden (p. ej. una partida antes que su ronda).
    await _db.customStatement('PRAGMA foreign_keys = OFF');
    try {
      await _db.transaction(() async {
        await _db.customStatement("INSERT OR REPLACE INTO sync_state (k, v) VALUES ('applying', '1')");
        // Cambios de este teléfono aún sin subir: no se pisan con lo del servidor.
        final waiting = {
          for (final q in await _db.customSelect('SELECT tbl, row_id FROM sync_outbox').get())
            '${q.read<String>('tbl')}/${q.read<String>('row_id')}',
        };
        for (final r in rows) {
          final t = r['t'];
          final id = r['id'];
          if (t is! String || id is! String || !(kSyncTables.contains(t) || kPullOnlyTables.contains(t))) continue;
          if (waiting.contains('$t/$id')) continue;
          final data = r['data'];
          if (r['deleted'] == true || data is! Map) {
            await _db.customStatement('DELETE FROM $t WHERE id = ?', [id]);
            continue;
          }
          // Misma clave natural (nombre del mazo, temporada) con otro id: se
          // queda la fila más antigua (los ids son UUID v7, ordenados por
          // fecha). Con INSERT OR REPLACE, una copia nueva borraba la de
          // siempre y sus torneos quedaban sin mazo.
          if (await keepOlderRow(_db, t, id, data)) continue;
          final cols = await _cols(t);
          final entries = [
            for (final e in data.entries)
              if (e.key is String && cols.contains(e.key)) MapEntry(e.key as String, _value(e.key as String, e.value)),
          ];
          if (entries.isEmpty) continue;
          await _db.customStatement(
            'INSERT OR REPLACE INTO $t (${entries.map((e) => e.key).join(', ')}) '
            'VALUES (${List.filled(entries.length, '?').join(', ')})',
            [for (final e in entries) e.value],
          );
        }
        await _db.customStatement("DELETE FROM sync_state WHERE k = 'applying'");
      });
    } finally {
      await _db.customStatement('PRAGMA foreign_keys = ON');
    }
    // Avisar a las pantallas de que cambiaron los datos.
    _db.markTablesUpdated(_db.allTables);
  }

  /// Las fechas de la base local son texto ISO 8601: si llega un número
  /// (segundos o milisegundos), se convierte. Una fecha como número rompía
  /// la pantalla que la leía ("Invalid date format …Z").
  static Object? _value(String column, Object? v) {
    if (v is num && column.endsWith('_at')) {
      final ms = v < 1e11 ? v * 1000 : v;
      return DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true).toIso8601String();
    }
    return v;
  }

  /// Filas actuales de la cola (o "borrada" si ya no existe).
  Future<List<Map<String, Object?>>> _payload(List<QueryRow> batch) async {
    final byTable = <String, List<QueryRow>>{};
    for (final e in batch) {
      byTable.putIfAbsent(e.read<String>('tbl'), () => []).add(e);
    }
    final out = <Map<String, Object?>>[];
    for (final MapEntry(key: t, value: entries) in byTable.entries) {
      if (!kSyncTables.contains(t)) continue;
      final ids = [for (final e in entries) e.read<String>('row_id')];
      final found = <String, Map<String, Object?>>{};
      for (var i = 0; i < ids.length; i += 90) {
        final chunk = ids.sublist(i, i + 90 > ids.length ? ids.length : i + 90);
        final rows = await _db
            .customSelect(
              'SELECT * FROM $t WHERE id IN (${List.filled(chunk.length, '?').join(',')})',
              variables: [for (final id in chunk) Variable.withString(id)],
            )
            .get();
        for (final r in rows) {
          found[r.data['id']! as String] = Map<String, Object?>.from(r.data);
        }
      }
      for (final e in entries) {
        final id = e.read<String>('row_id');
        final data = found[id];
        out.add({
          't': t,
          'id': id,
          'changedAt': e.read<int>('changed_at'),
          if (data == null) 'deleted': true else 'data': data,
        });
      }
    }
    return out;
  }

  /// Cuenta los pendientes (para Ajustes).
  Future<void> refreshPending() async {
    if (!ref.mounted) return;
    final pending = await _pendingCount();
    if (ref.mounted) state = state.copyWith(pending: pending);
  }
}

final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);

// ───────────────────── Filas duplicadas al bajar ─────────────────────

/// Columnas que identifican una fila además del id (únicas en la base o,
/// en la escala de puntos, por lógica).
const _naturalKeys = {
  'decks': ['game', 'normalized_name'],
  'seasons': ['game', 'year', 'quarter'],
  'points_scale_entries': ['top_cut_size', 'position_from'],
};

/// Columnas que apuntan a cada una de esas tablas.
const _references = {
  'decks': [
    ('matches', 'deck1_id'),
    ('matches', 'deck2_id'),
    ('tournament_players', 'deck_id'),
    ('deck_snapshots', 'deck_id'),
    ('official_matches', 'deck1_id'),
    ('official_matches', 'deck2_id'),
  ],
  'seasons': [
    ('tournaments', 'season_id'),
    ('season_results', 'season_id'),
    ('ranking_snapshots', 'season_id'),
    ('deck_snapshots', 'season_id'),
  ],
};

/// Si ya hay aquí otra fila con la misma clave natural que [data]:
/// - es más antigua → se descarta la que llega (true);
/// - es más nueva (p. ej. el catálogo que la app crea al abrir una base
///   nueva) → se borra la de aquí, sin subirla, y lo que apuntaba a ella
///   pasa a apuntar a la que llega (false).
/// Los ids son UUID v7: ordenados por fecha de creación.
@visibleForTesting
Future<bool> keepOlderRow(GeneratedDatabase db, String t, String id, Map data) async {
  final keys = _naturalKeys[t];
  if (keys == null) return false;
  final values = [for (final k in keys) data[k]];
  if (values.any((v) => v == null)) return false;
  final others = await db.customSelect(
    'SELECT id FROM $t WHERE ${keys.map((k) => '$k = ?').join(' AND ')} AND id <> ?',
    variables: [for (final v in [...values, id]) Variable(v)],
  ).get();
  for (final o in others) {
    final otherId = o.read<String>('id');
    if (otherId.compareTo(id) < 0) return true;
  }
  for (final o in others) {
    final otherId = o.read<String>('id');
    for (final (tbl, col) in _references[t] ?? const <(String, String)>[]) {
      await db.customStatement('UPDATE $tbl SET $col = ? WHERE $col = ?', [id, otherId]);
    }
    await db.customStatement('DELETE FROM $t WHERE id = ?', [otherId]);
    await db.customStatement('DELETE FROM sync_outbox WHERE tbl = ? AND row_id = ?', [t, otherId]);
  }
  return false;
}

