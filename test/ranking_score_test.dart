import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/features/ranking/domain/ranking_row.dart';
import 'package:garaje_tcg/features/ranking/domain/ranking_score.dart';
import 'package:garaje_tcg/features/tournaments/application/tournament_service.dart';
import 'package:garaje_tcg/features/tournaments/domain/game_score.dart';

/// Puntuación del ranking (26/11/2026): fórmulas de `docs/DECISIONES.md`.
void main() {
  var n = 0;
  RankingEntry e(
    String player, {
    int pos = 20,
    int pts = 0,
    int cut = 8,
    int players = 32,
    int w = 0,
    int l = 0,
    int d = 0,
  }) =>
      RankingEntry(
        playerId: player,
        nickname: player,
        tournamentId: 't${n++}',
        tournamentName: 'Torneo',
        date: DateTime(2026, 11, 1).add(Duration(days: n)),
        position: pos,
        points: pts,
        topCutSize: cut,
        participants: players,
        wins: w,
        losses: l,
        draws: d,
      );

  /// Ranking de las participaciones dadas (como el de una temporada).
  List<RankingRow> rank(List<RankingEntry> entries) {
    final acc = <String, RankingAcc>{};
    for (final x in entries) {
      acc.putIfAbsent(x.playerId, () => RankingAcc(x.playerId, x.nickname)).addEntry(x);
    }
    return RankingRow.scoreAndRank([for (final a in acc.values) a.toRow()]);
  }

  RankingRow of(List<RankingRow> rows, String id) => rows.firstWhere((r) => r.playerId == id);
  const eps = 1e-9;

  group('fórmulas', () {
    test('winrate ajustado: ejemplos del documento', () {
      // 10 partidas, 1 torneo, 90 % → 60,3 %.
      expect(RankingScore.adjustedWinrate(9, 0, 10, 1), closeTo(50 + 40 * sqrt(10 / 30 * 1 / 5), eps));
      expect(RankingScore.round2(RankingScore.adjustedWinrate(9, 0, 10, 1)), 60.33);
      // 30 partidas, 5 torneos, 75 % → 75 %.
      expect(RankingScore.adjustedWinrate(22, 1, 30, 5), closeTo(75, eps));
      // 60 partidas, 10 torneos, 70 % → 70 % (confianza tope 1).
      expect(RankingScore.adjustedWinrate(42, 0, 60, 10), closeTo(70, eps));
      expect(RankingScore.winrateConfidence(60, 10), 1);
    });

    test('empate = media victoria; sin partidas, WR neutral 50', () {
      expect(RankingScore.winrate(2, 2, 4), 75);
      expect(RankingScore.winrate(0, 0, 0), isNull);
      expect(RankingScore.adjustedWinrate(0, 0, 0, 0), 50);
      expect(RankingScore.adjustedWinrate(0, 0, 0, 3), 50);
    });

    test('conversión esperada por torneo (plazas ÷ participantes)', () {
      expect(RankingScore.expectedConversion(8, 32), 25);
      expect(RankingScore.expectedConversion(16, 64), 25);
      expect(RankingScore.expectedConversion(8, 16), 50);
      expect(RankingScore.expectedConversion(0, 16), 0);
      expect(RankingScore.expectedConversion(8, 0), 0);
    });

    test('mejor posición: escala y fuera del Top Cut', () {
      expect(RankingScore.bestScoreFor(1, 8), 100);
      expect(RankingScore.bestScoreFor(2, 16), 80);
      expect(RankingScore.bestScoreFor(3, 4), 65);
      expect(RankingScore.bestScoreFor(4, 8), 50);
      expect(RankingScore.bestScoreFor(7, 8), 35);
      expect(RankingScore.bestScoreFor(12, 16), 20);
      expect(RankingScore.bestScoreFor(20, 32), 10);
      expect(RankingScore.bestScoreFor(6, 4), 0, reason: 'Top 4: el 6.º no entró');
      expect(RankingScore.bestScoreFor(9, 8), 0);
      expect(RankingScore.bestScoreFor(1, 0), 0, reason: 'torneo sin Top Cut');
      expect(RankingScore.bestScoreFromImported(1, null), 100);
      expect(RankingScore.bestScoreFromImported(0, 'Top 8'), 35);
      expect(RankingScore.bestScoreFromImported(0, 'Top 16'), 20);
      expect(RankingScore.bestScoreFromImported(0, 'Sin Top'), 0);
    });

    test('sin puntos en la clasificación: P = 0 (sin dividir por 0)', () {
      expect(RankingScore.pointsComponent(0, 0), 0);
      expect(RankingScore.pointsComponent(300, 600), 50);
    });
  });

  group('escenarios', () {
    test('1. gana un torneo Top 8 (32 jugadores)', () {
      final r = rank([e('a', pos: 1, pts: 500, cut: 8, players: 32, w: 5)]).single;
      final s = r.score!;
      expect(s.points, 100);
      expect(s.best, 100);
      expect(s.adjustedWinrate, closeTo(50 + 50 * sqrt(5 / 30 * 1 / 5), eps));
      expect(s.expectedConversion, 25);
      expect(s.adjustedConversion, closeTo(25 + (100 - 25) * 0.2, eps));
      expect(s.total, closeTo(100 * .5 + 100 * .15 + s.adjustedWinrate * .2 + 40 * .15, eps));
      expect(RankingScore.round2(s.total), 82.83);
      expect(r.titles, 1);
    });

    test('2. gana un torneo Top 16 (64 jugadores)', () {
      final rows = rank([
        e('a', pos: 1, pts: 600, cut: 16, players: 64, w: 7),
        e('b', pos: 9, pts: 100, cut: 16, players: 64, w: 5, l: 2),
      ]);
      expect(of(rows, 'a').score!.best, 100);
      expect(of(rows, 'b').score!.best, 20);
      expect(of(rows, 'b').score!.points, closeTo(100 / 600 * 100, eps));
      expect(of(rows, 'a').score!.expectedConversion, 25);
    });

    test('3. dos segundos lugares', () {
      final r = rank([
        e('a', pos: 2, pts: 400, w: 4, l: 1),
        e('a', pos: 2, pts: 400, w: 4, l: 1),
      ]).single;
      expect(r.points, 800);
      expect(r.score!.best, 80);
      expect(r.titles, 0);
      expect(r.topCuts, 2);
      expect(r.tournaments, 2);
    });

    test('4. varios Top Cuts seguidos: con 5 torneos, confianza total', () {
      final r = rank([for (var i = 0; i < 5; i++) e('a', pos: 5, pts: 100, w: 4, l: 1)]).single;
      expect(r.topCuts, 5);
      expect(r.score!.conversion, 100);
      expect(r.score!.topCutConfidence, 1);
      expect(r.score!.adjustedConversion, closeTo(100, eps));
      expect(r.score!.best, 35);
    });

    test('5. 90 % en solo 10 partidas: se acerca al 50 %', () {
      final r = rank([e('a', w: 9, l: 1)]).single;
      expect(r.score!.winrate, closeTo(90, eps));
      expect(RankingScore.round2(r.score!.adjustedWinrate), 60.33);
    });

    test('6. 75 % en 100 partidas (10 torneos): se queda en 75 %', () {
      final r = rank([for (var i = 0; i < 10; i++) e('a', w: 7, l: 2, d: 1)]).single;
      expect(r.played, 100);
      expect(r.score!.winrate, closeTo(75, eps));
      expect(r.score!.adjustedWinrate, closeTo(75, eps));
    });

    test('7. un solo torneo: confianzas bajas', () {
      final r = rank([e('a', pos: 3, pts: 300, w: 4, l: 2)]).single;
      expect(r.score!.winrateConfidence, closeTo(sqrt(6 / 30 * 1 / 5), eps));
      expect(r.score!.topCutConfidence, closeTo(0.2, eps));
      expect(r.score!.adjustedConversion, closeTo(25 + 75 * 0.2, eps));
    });

    test('8. muchos torneos sin Top Cut: conversión y mejor posición a 0', () {
      final rows = rank([
        for (var i = 0; i < 6; i++) e('a', pos: 20, w: 2, l: 3),
        e('b', pos: 1, pts: 500, w: 5),
      ]);
      final a = of(rows, 'a').score!;
      expect(a.conversion, 0);
      expect(a.adjustedConversion, closeTo(0, eps), reason: 'confianza total: se queda en su 0 %');
      expect(a.best, 0);
      expect(a.points, 0);
    });

    test('9. sin partidas registradas: WR neutral y sin dividir por 0', () {
      final r = rank([e('a', pos: 20)]).single;
      expect(r.played, 0);
      expect(r.score!.winrate, isNull);
      expect(r.score!.adjustedWinrate, 50);
      expect(r.score!.points, 0);
      expect(r.score!.total, closeTo(50 * .2 + r.score!.adjustedConversion * .15, eps));
    });

    test('10. torneos con distinta cantidad de jugadores: Base = media de cada torneo', () {
      final r = rank([
        e('a', pos: 3, pts: 300, cut: 8, players: 16, w: 4),
        e('a', pos: 20, cut: 8, players: 32, w: 2, l: 3),
      ]).single;
      expect(r.score!.expectedConversion, closeTo((50 + 25) / 2, eps));
      expect(r.score!.conversion, 50);
      expect(r.score!.adjustedConversion, closeTo(37.5 + (50 - 37.5) * 0.4, eps));
    });

    test('11. torneos Top 8 y Top 16; los torneos sin Top Cut no cuentan para la conversión', () {
      final r = rank([
        e('a', pos: 6, pts: 100, cut: 8, players: 24, w: 4, l: 2),
        e('a', pos: 12, pts: 100, cut: 16, players: 48, w: 4, l: 3),
        e('a', pos: 1, pts: 0, cut: 0, players: 5, w: 3), // sin Top Cut (< 6)
      ]).single;
      expect(r.tournaments, 3, reason: 'cuenta para torneos y winrate');
      expect(r.tcTournaments, 2);
      expect(r.topCuts, 2);
      expect(r.score!.best, 35, reason: 'ganar un torneo sin Top Cut no es un Top Cut');
      expect(r.score!.expectedConversion, closeTo((8 / 24 * 100 + 16 / 48 * 100) / 2, eps));
      expect(r.score!.winrateConfidence, closeTo(sqrt(16 / 30 * 3 / 5), eps));
      expect(r.titles, 1);
    });

    test('12. puntuaciones iguales: puntos, títulos, WR ajustado, conversión, nombre', () {
      // Iguales en todo: decide el nombre.
      final same = rank([
        e('Zoe', pos: 5, pts: 100, w: 3, l: 2),
        e('Ana', pos: 5, pts: 100, w: 3, l: 2),
      ]);
      expect(same.map((r) => r.playerId), ['Ana', 'Zoe']);
      expect(same.map((r) => r.rank), [1, 2]);

      // Misma puntuación (2 decimales), distinto desempate.
      RankingRow row(String id, {int pts = 0, int titles = 0, double wr = 50, double tc = 0}) => RankingRow(
            playerId: id,
            nickname: id,
            points: pts,
            tournaments: 1,
            bestPosition: 1,
            titles: titles,
            score: RankingComponents(
              points: 0, best: 0, winrate: wr, winrateConfidence: 1, adjustedWinrate: wr,
              conversion: tc, expectedConversion: 0, topCutConfidence: 1, adjustedConversion: tc,
              total: 70.004,
            ),
          );
      int cmp(RankingRow a, RankingRow b) => RankingRow.compareScore(a, b);
      expect(cmp(row('a', pts: 500), row('b', pts: 400)), lessThan(0));
      // Los puntos mandan sobre la puntuación.
      final hi = RankingRow(playerId: 'h', nickname: 'h', points: 100, tournaments: 1, bestPosition: 1,
          score: const RankingComponents(points: 0, best: 0, winrate: 50, winrateConfidence: 1, adjustedWinrate: 50,
              conversion: 0, expectedConversion: 0, topCutConfidence: 1, adjustedConversion: 0, total: 99));
      expect(cmp(row('a', pts: 200), hi), lessThan(0));
      expect(cmp(row('a', titles: 1), row('b', titles: 2)), greaterThan(0));
      expect(cmp(row('a', wr: 61), row('b', wr: 60)), lessThan(0));
      expect(cmp(row('a', tc: 10), row('b', tc: 20)), greaterThan(0));
    });

    test('el orden: primero los puntos; a igualdad, la puntuación', () {
      // b tiene más puntos: va primero (a tiene más títulos y mejor winrate).
      final rows = rank([
        e('a', pos: 1, pts: 500, w: 6),
        e('a', pos: 1, pts: 500, w: 6),
        e('a', pos: 3, pts: 300, w: 5, l: 1),
        e('b', pos: 2, pts: 400, w: 4, l: 2),
        e('b', pos: 2, pts: 400, w: 4, l: 2),
        e('b', pos: 2, pts: 400, w: 4, l: 2),
        e('b', pos: 3, pts: 300, w: 1, l: 4),
      ]);
      expect(of(rows, 'b').points, 1500);
      expect(of(rows, 'a').points, 1300);
      expect(rows.first.playerId, 'b');
      // Mismos puntos: decide la puntuación.
      final tie = rank([
        e('x', pos: 5, pts: 100, w: 1, l: 4),
        e('y', pos: 5, pts: 100, w: 5),
      ]);
      expect(tie.first.playerId, 'y');
    });
  });

  group('global con temporadas importadas', () {
    test('suma puntos, partidas y mejor resultado; la importada no da conversión', () {
      final imported = RankingRow(
        playerId: 'a', nickname: 'a', points: 2000, tournaments: 8, bestPosition: 0,
        bestLabel: 'Top 8', wins: 20, losses: 10, draws: 0, games: 31, imported: true,
      );
      final app = rank([e('a', pos: 2, pts: 400, w: 4, l: 1)]).single;
      final acc = RankingAcc('a', 'a')
        ..addRow(imported)
        ..addRow(app);
      final r = RankingRow.scoreAndRank([acc.toRow()]).single;
      expect(r.points, 2400);
      expect(r.tournaments, 9);
      expect(r.played, 36, reason: 'PJ del Excel + partidas de la app');
      expect(r.bestScore, 80);
      expect(r.tcTournaments, 1);
      expect(r.topCuts, 1);
    });
  });

  group('con la base de datos', () {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

    Future<AppDatabase?> open() async {
      try {
        final db = AppDatabase(NativeDatabase.memory());
        await db.customSelect('SELECT 1').get();
        return db;
      } catch (e) {
        stderr.writeln('SQLite no disponible, prueba omitida: $e');
        return null;
      }
    }

    /// Torneo completo: Swiss (gana siempre el jugador 1 de la mesa) y Top Cut.
    Future<Tournament> play(AppDatabase db, List<Player> players, {required DateTime date, int topCut = 4}) async {
      final s = TournamentService(db);
      final t = await db.tournamentsDao.createTournament(
          name: 'T ${date.month}/${date.day}', date: date, swissRounds: 3, topCutSize: topCut);
      for (final p in players) {
        await db.tournamentsDao.registerPlayer(t.id, p.id);
      }
      Future<void> reportAll() async {
        final rounds = await db.tournamentsDao.roundsOf(t.id);
        for (final m in await db.tournamentsDao.matchesOfTournament(t.id)) {
          if (m.roundId == rounds.last.id && !m.isBye && !m.result.isReported) {
            await s.reportScore(m.id, const GameScore(2, 0, 0));
          }
        }
      }

      for (var i = 0; i < 3; i++) {
        await s.generateNextSwissRound(t.id);
        await reportAll();
      }
      await s.startTopCut(t.id);
      for (var i = 0; i < 6; i++) {
        final now = (await db.tournamentsDao.getById(t.id))!;
        if (now.status == TournamentStatus.finished) break;
        await reportAll();
        await s.advanceTopCut(t.id);
      }
      final done = (await db.tournamentsDao.getById(t.id))!;
      expect(done.status, TournamentStatus.finished);
      return done;
    }

    test('13. corregir o borrar un resultado cambia el ranking; 14. cada temporada aparte', () async {
      final db = await open();
      if (db == null) return;
      final players = [for (var i = 1; i <= 8; i++) await db.playersDao.create(nickname: 'J$i')];
      final t1 = await play(db, players, date: DateTime(2026, 11, 7));
      final season = t1.seasonId;

      var rows = await db.rankingDao.seasonRanking(season);
      expect(rows.length, 8);
      expect(rows.every((r) => r.score != null), isTrue);
      final played = (await db.tournamentsDao.matchesOfTournament(t1.id)).where((m) => !m.isBye).length;
      expect(rows.fold<int>(0, (a, r) => a + r.played), 2 * played, reason: 'cada partida, una vez por jugador');
      final top = rows.where((r) => r.topCuts == 1).length;
      expect(top, 4);
      expect(rows.every((r) => r.tcTournaments == 1), isTrue);
      expect(rows.first.score!.expectedConversion, closeTo(4 / 8 * 100, 1e-9));
      // El 1.º: todos los puntos y el título.
      final winner = rows.firstWhere((r) => r.titles == 1);
      expect(winner.points, 400);
      expect(winner.score!.best, 100);

      // 13a. Se corrige una partida (empate): cambia su WR.
      final m = (await db.tournamentsDao.matchesOfTournament(t1.id)).firstWhere((m) => !m.isBye);
      await (db.update(db.matches)..where((x) => x.id.equals(m.id))).write(
          const MatchesCompanion(result: Value(MatchResult.draw), games1: Value(1), gamesDraw: Value(1), games2: Value(1)));
      rows = await db.rankingDao.seasonRanking(season);
      final p1 = rows.firstWhere((r) => r.playerId == m.player1Id);
      expect(p1.draws, 1);

      // 14. Otra temporada (T1 2027): su ranking va aparte; el global suma.
      final t2 = await play(db, players, date: DateTime(2027, 2, 6));
      expect(t2.seasonId, isNot(season));
      final r2 = await db.rankingDao.seasonRanking(t2.seasonId);
      expect(r2.every((r) => r.tournaments == 1), isTrue);
      final global = await db.rankingDao.globalRanking();
      expect(global.every((r) => r.tournaments == 2), isTrue);
      expect(global.fold<int>(0, (a, r) => a + r.points), 2 * (400 + 300 + 200 + 100));

      // 13b. Se borra el torneo de la otra temporada: el global vuelve a 1.
      await db.tournamentsDao.softDelete(t2.id);
      final after = await db.rankingDao.globalRanking();
      expect(after.every((r) => r.tournaments == 1), isTrue);

      // Cierre: la foto guarda la puntuación y el mismo orden.
      final before = await db.rankingDao.seasonRanking(season);
      await db.rankingDao.closeSeason(season);
      final frozen = await db.rankingDao.seasonRanking(season);
      expect(frozen.map((r) => r.playerId), before.map((r) => r.playerId));
      expect(frozen.first.score!.total, closeTo(before.first.score!.total, 1e-9));
      await db.close();
    });
  });
}
