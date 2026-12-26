import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/auth/auth_providers.dart';
import 'package:garaje_tcg/core/auth/permissions.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/core/db/database_provider.dart';
import 'package:garaje_tcg/features/official/data/official_repository.dart';
import 'package:garaje_tcg/features/official/domain/official.dart';
import 'package:garaje_tcg/features/official/presentation/official_page.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Partidas oficiales fuera de torneo (26/12).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('es'));

  OfficialMatch m(String a, String b, [int? g1, int? g2, int gd = 0]) => OfficialMatch(
        id: '$a$b$g1$g2',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        sessionId: 's',
        position: 0,
        player1Id: a,
        player2Id: b,
        games1: g1,
        gamesDraw: g1 == null ? null : gd,
        games2: g2,
      );

  test('resultado, marcador y validación', () {
    expect(outcomeOf(m('a', 'b')), OfficialOutcome.pending);
    expect(outcomeOf(m('a', 'b', 2, 1)), OfficialOutcome.p1);
    expect(outcomeOf(m('a', 'b', 0, 2)), OfficialOutcome.p2);
    expect(outcomeOf(m('a', 'b', 1, 1, 1)), OfficialOutcome.draw);
    expect(scoreText(m('a', 'b', 2, 1)), '2-1');
    expect(scoreText(m('a', 'b', 1, 1, 1)), '1-1-1');
    expect(scoreText(m('a', 'b')), 'vs');
    expect(validateScore(2, 0, 1), isNull);
    expect(validateScore(0, 0, 0), isNotNull);
    expect(validateScore(4, 0, 0), isNotNull);
    expect(validateScore(3, 3, 0), isNotNull);
  });

  test('tabla, récord y cara a cara (las pendientes no cuentan)', () {
    final all = [
      m('a', 'b', 2, 0),
      m('b', 'a', 2, 1),
      m('a', 'c', 2, 1),
      m('c', 'b', 1, 1, 1),
      m('a', 'c'), // pendiente
    ];
    final t = officialStandings(all);
    expect(t.map((s) => s.playerId), ['a', 'b', 'c']);
    final a = t.first.record;
    expect((a.wins, a.losses, a.draws, a.played), (2, 1, 0, 3));
    expect((a.gamesWon, a.gamesLost), (5, 3));
    expect(t[1].record.text, '1-1-1');
    final h = headToHead('a', 'b', all);
    expect(h.length, 2);
    final r = recordOf('a', h);
    expect((r.wins, r.losses), (1, 1));
    expect(matchesOf('c', all).length, 3);
  });

  Future<AppDatabase?> openDb(WidgetTester tester) async {
    try {
      final db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
      return db;
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return null;
    }
  }

  testWidgets('sesión, partidas y resultado; se suben y borrar la sesión borra sus partidas', (tester) async {
    final db = await openDb(tester);
    if (db == null) return;
    await tester.runAsync(() async {
      await db.into(db.players).insert(PlayersCompanion.insert(id: const Value('p1'), nickname: 'Ana'));
      await db.into(db.players).insert(PlayersCompanion.insert(id: const Value('p2'), nickname: 'Beto'));
      final repo = OfficialRepository(db);
      final sid = await repo.createSession(name: 'Retos', day: DateTime(2026, 12, 28));
      expect((await db.select(db.officialSessions).getSingle()).day, '2026-12-28');
      await expectLater(repo.addMatch(sessionId: sid, player1Id: 'p1', player2Id: 'p1'), throwsArgumentError);
      final a = await repo.addMatch(sessionId: sid, player1Id: 'p1', player2Id: 'p2');
      final b = await repo.addMatch(sessionId: sid, player1Id: 'p2', player2Id: 'p1', note: ' revancha ');
      final rows = await db.select(db.officialMatches).get();
      expect(rows.firstWhere((r) => r.id == b).position, 1);
      expect(rows.firstWhere((r) => r.id == b).note, 'revancha');
      await repo.setScore(a, (2, 0, 1));
      await expectLater(repo.setScore(b, (0, 0, 0)), throwsArgumentError);
      final data = OfficialData(
        await repo.watchSessions().first,
        await repo.watchMatches().first,
      );
      expect(data.played.length, 1);
      expect(officialStandings(data.matches).first.playerId, 'p1');
      // Van a la cola de subida (se sincronizan como las demás tablas).
      final queued = await db.customSelect("SELECT tbl FROM sync_outbox WHERE tbl LIKE 'official_%'").get();
      expect(queued.map((q) => q.read<String>('tbl')).toSet(), {'official_sessions', 'official_matches'});
      await repo.deleteSession(sid);
      expect(await repo.watchSessions().first, isEmpty);
      expect(await repo.watchMatches().first, isEmpty);
    });
    await tester.runAsync(db.close);
  });

  testWidgets('la pantalla muestra sesiones, tabla y el aviso de que van aparte', (tester) async {
    final db = await openDb(tester);
    if (db == null) return;
    await tester.runAsync(() async {
      await db.into(db.players).insert(PlayersCompanion.insert(id: const Value('p1'), nickname: 'Ana'));
      await db.into(db.players).insert(PlayersCompanion.insert(id: const Value('p2'), nickname: 'Beto'));
      final repo = OfficialRepository(db);
      final sid = await repo.createSession(name: 'Retos de diciembre', day: DateTime(2026, 12, 28));
      final a = await repo.addMatch(sessionId: sid, player1Id: 'p1', player2Id: 'p2');
      await repo.setScore(a, (2, 0, 1));
      await repo.addMatch(sessionId: sid, player1Id: 'p2', player2Id: 'p1');
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionsProvider.overrideWithValue(const Permissions.visitor()),
      ],
      child: const MaterialApp(home: OfficialPage()),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.text('Retos de diciembre'), findsOneWidget);
    expect(find.textContaining('1 pendiente'), findsOneWidget);
    expect(find.textContaining('No cuentan para los torneos'), findsOneWidget);
    // Visitante: sin botón para crear.
    expect(find.text('Nueva sesión'), findsNothing);
    await tester.tap(find.byTooltip('Tabla'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('1-0-0'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
