import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../domain/official.dart';

/// Sesiones y partidas oficiales fuera de torneo (se suben al servidor como
/// cualquier otra tabla y las recibe toda la comunidad).
class OfficialRepository {
  OfficialRepository(this.db);

  final AppDatabase db;

  Stream<List<OfficialSession>> watchSessions() => (db.select(db.officialSessions)
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.desc(s.day), (s) => OrderingTerm.desc(s.createdAt)]))
      .watch();

  Stream<List<OfficialMatch>> watchMatches() => (db.select(db.officialMatches)
        ..where((m) => m.deletedAt.isNull())
        ..orderBy([(m) => OrderingTerm.asc(m.position), (m) => OrderingTerm.asc(m.createdAt)]))
      .watch();

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<String> createSession({required String name, required DateTime day, String? notes}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('Ponle un nombre a la sesión.');
    final row = await db.into(db.officialSessions).insertReturning(OfficialSessionsCompanion.insert(
          name: n,
          day: _day(day),
          notes: Value(_clean(notes)),
        ));
    return row.id;
  }

  Future<void> updateSession(String id, {required String name, required DateTime day, String? notes}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('Ponle un nombre a la sesión.');
    await (db.update(db.officialSessions)..where((s) => s.id.equals(id))).write(OfficialSessionsCompanion(
      name: Value(n),
      day: Value(_day(day)),
      notes: Value(_clean(notes)),
      updatedAt: Value(DateTime.now()),
    ));
  }

  /// Borra la sesión y sus partidas (borrado lógico: se sincroniza).
  Future<void> deleteSession(String id) => db.transaction(() async {
        final now = DateTime.now();
        await (db.update(db.officialMatches)..where((m) => m.sessionId.equals(id) & m.deletedAt.isNull()))
            .write(OfficialMatchesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        await (db.update(db.officialSessions)..where((s) => s.id.equals(id)))
            .write(OfficialSessionsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      });

  /// Añade una partida al final de la sesión.
  Future<String> addMatch({
    required String sessionId,
    required String player1Id,
    required String player2Id,
    String? deck1Id,
    String? deck2Id,
    String? note,
  }) async {
    if (player1Id == player2Id) throw ArgumentError('Elige dos jugadores distintos.');
    final last = await (db.selectOnly(db.officialMatches)
          ..addColumns([db.officialMatches.position.max()])
          ..where(db.officialMatches.sessionId.equals(sessionId) & db.officialMatches.deletedAt.isNull()))
        .map((r) => r.read(db.officialMatches.position.max()))
        .getSingleOrNull();
    final row = await db.into(db.officialMatches).insertReturning(OfficialMatchesCompanion.insert(
          sessionId: sessionId,
          player1Id: player1Id,
          player2Id: player2Id,
          position: Value((last ?? -1) + 1),
          deck1Id: Value(deck1Id),
          deck2Id: Value(deck2Id),
          note: Value(_clean(note)),
        ));
    return row.id;
  }

  /// Cambia jugadores y mazos de una partida.
  Future<void> updateMatch(
    String id, {
    required String player1Id,
    required String player2Id,
    String? deck1Id,
    String? deck2Id,
    String? note,
  }) async {
    if (player1Id == player2Id) throw ArgumentError('Elige dos jugadores distintos.');
    await (db.update(db.officialMatches)..where((m) => m.id.equals(id))).write(OfficialMatchesCompanion(
      player1Id: Value(player1Id),
      player2Id: Value(player2Id),
      deck1Id: Value(deck1Id),
      deck2Id: Value(deck2Id),
      note: Value(_clean(note)),
      updatedAt: Value(DateTime.now()),
    ));
  }

  /// Anota el marcador (o lo quita con null: vuelve a pendiente).
  Future<void> setScore(String id, (int, int, int)? score) async {
    if (score != null) {
      final error = validateScore(score.$1, score.$2, score.$3);
      if (error != null) throw ArgumentError(error);
    }
    await (db.update(db.officialMatches)..where((m) => m.id.equals(id))).write(OfficialMatchesCompanion(
      games1: Value(score?.$1),
      gamesDraw: Value(score?.$2),
      games2: Value(score?.$3),
      updatedAt: Value(DateTime.now()),
    ));
  }

  Future<void> deleteMatch(String id) {
    final now = DateTime.now();
    return (db.update(db.officialMatches)..where((m) => m.id.equals(id)))
        .write(OfficialMatchesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  static String? _clean(String? s) {
    final t = s?.trim();
    return t == null || t.isEmpty ? null : t;
  }
}

final officialRepositoryProvider = Provider<OfficialRepository>(
  (ref) => OfficialRepository(ref.watch(databaseProvider)),
);

final officialSessionsProvider = StreamProvider.autoDispose<List<OfficialSession>>(
  (ref) => ref.watch(officialRepositoryProvider).watchSessions(),
);

final _officialMatchesRaw = StreamProvider.autoDispose<List<OfficialMatch>>(
  (ref) => ref.watch(officialRepositoryProvider).watchMatches(),
);

/// Todo lo de las partidas oficiales, listo para las pantallas.
class OfficialData {
  OfficialData(this.sessions, List<OfficialMatch> all)
      : matches = [
          // Solo las de sesiones que existen, de la más reciente a la más
          // antigua (y en su orden dentro de cada sesión).
          for (final s in sessions)
            ...all.where((m) => m.sessionId == s.id),
        ];

  final List<OfficialSession> sessions;
  final List<OfficialMatch> matches;

  late final Map<String, OfficialSession> sessionById = {for (final s in sessions) s.id: s};

  List<OfficialMatch> ofSession(String id) => [for (final m in matches) if (m.sessionId == id) m];

  /// Partidas terminadas (las que cuentan en la tabla y los récords).
  List<OfficialMatch> get played => [for (final m in matches) if (outcomeOf(m) != OfficialOutcome.pending) m];
}

final officialDataProvider = Provider.autoDispose<AsyncValue<OfficialData>>((ref) {
  final s = ref.watch(officialSessionsProvider);
  final m = ref.watch(_officialMatchesRaw);
  if (s.hasError) return AsyncValue.error(s.error!, s.stackTrace ?? StackTrace.current);
  if (m.hasError) return AsyncValue.error(m.error!, m.stackTrace ?? StackTrace.current);
  final sv = s.value, mv = m.value;
  if (sv == null || mv == null) return const AsyncValue.loading();
  return AsyncValue.data(OfficialData(sv, mv));
});

/// Nombres de todas las fichas (también las borradas: una partida antigua
/// puede ser de alguien que ya no está).
final officialPlayerNamesProvider = StreamProvider.autoDispose<Map<String, String>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.players).watch().map((l) => {for (final p in l) p.id: p.nickname});
});

/// Mazos por id (también los borrados, por lo mismo).
final officialDecksProvider = StreamProvider.autoDispose<Map<String, Deck>>((ref) {
  final db = ref.watch(databaseProvider);
  return db.select(db.decks).watch().map((l) => {for (final d in l) d.id: d});
});
