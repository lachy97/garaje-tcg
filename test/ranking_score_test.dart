import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/features/ranking/domain/ranking_row.dart';
import 'package:garaje_tcg/features/ranking/domain/ranking_score.dart';
import 'package:garaje_tcg/features/tournaments/application/tournament_service.dart';
import 'package:garaje_tcg/features/tournaments/domain/game_score.dart';

/// Ranking (30/11/2026): puntos y desempate, ver `docs/DECISIONES.md`.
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
    test('winrate ajustado: 20 partidas imaginarias al 50 %', () {
      // 70 % en 10 partidas no supera a 60 % en 100 (el ejemplo de Lachy).
      final small = RankingScore.adjustedWinrate(7, 0, 10);
      final big = RankingScore.adjustedWinrate(60, 0, 100);
      expect(small, closeTo(17 / 30 * 100, eps));
      expect(big, closeTo(70 / 120 * 100, eps));
      expect(big, greaterThan(small));
      // Con muchas partidas se acerca al real.
      expect(RankingScore.adjustedWinrate(750, 0, 1000), closeTo(760 / 1020 * 100, eps));
      expect(RankingScore.compareWinrate(60, 0, 100, 7, 0, 10), lessThan(0));
    });

    test('empate = media victoria; sin partidas, WR neutral 50', () {
      expect(RankingScore.winrate(2, 2, 4), 75);
      expect(RankingScore.winrate(0, 0, 0), isNull);
      expect(RankingScore.adjustedWinrate(0, 0, 0), 50);
      expect(RankingScore.adjustedWinrate(0, 2, 2), 50);
    });

    test('relativo al máximo (sin dividir por 0)', () {
      expect(RankingScore.relative(0, 0), 0);
      expect(RankingScore.relative(3, 0), 0);
      expect(RankingScore.relative(3, 6), 50);
      expect(RankingScore.relative(6, 6), 100);
    });

    test('desempate = Tops 40 % + WR 35 % + torneos 25 %', () {
      expect(RankingScore.total(100, 100, 100), closeTo(100, eps));
      expect(RankingScore.total(50, 80, 20), closeTo(20 + 28 + 5, eps));
    });

    test('conversión esperada y mejor posición (informativos)', () {
      expect(RankingScore.expectedConversion(8, 32), 25);
      expect(RankingScore.expectedConversion(0, 16), 0);
      expect(RankingScore.bestScoreFor(1, 8), 100);
      expect(RankingScore.bestScoreFor(6, 4), 0, reason: 'Top 4: el 6.º no entró');
      expect(RankingScore.bestScoreFor(1, 0), 0, reason: 'torneo sin Top Cut');
      expect(RankingScore.bestScoreFromImported(0, 'Top 8'), 35);
      expect(RankingScore.bestScoreFromImported(0, 'Sin Top'), 0);
    });
  });

  group('escenarios', () {
    test('1. un jugador solo: todo al máximo de la clasificación', () {
      final r = rank([e('a', pos: 1, pts: 500, cut: 8, players: 32, w: 5)]).single;
      final s = r.score!;
      expect(s.tops, 1);
      expect(s.topsScore, 100);
      expect(s.tournamentsScore, 100);
      expect(s.winrateScore, 100);
      expect(s.adjustedWinrate, closeTo(15 / 25 * 100, eps));
      expect(s.total, closeTo(100, eps));
      expect(r.titles, 1);
    });

    test('2. los componentes son relativos al mejor de la tabla', () {
      final rows = rank([
        e('a', pos: 1, pts: 500, w: 5),
        e('a', pos: 3, pts: 300, w: 4, l: 1),
        e('b', pos: 2, pts: 400, w: 4, l: 1),
        e('b', pos: 20, w: 1, l: 4),
        e('b', pos: 20, w: 1, l: 4),
        e('b', pos: 20, w: 1, l: 4),
      ]);
      final a = of(rows, 'a').score!, b = of(rows, 'b').score!;
      expect(a.max.tops, 2);
      expect(a.max.tournaments, 4);
      expect(a.topsScore, 100);
      expect(b.topsScore, 50);
      expect(a.tournamentsScore, 50);
      expect(b.tournamentsScore, 100);
      expect(a.winrateScore, 100, reason: 'a tiene el mejor WR ajustado');
      expect(b.winrateScore, closeTo(b.adjustedWinrate / a.adjustedWinrate * 100, eps));
      expect(a.total, closeTo(100 * .4 + 100 * .35 + 50 * .25, eps));
    });

    test('3. los puntos mandan sobre el desempate', () {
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
    });

    test('4. a igualdad de puntos: más Tops gana', () {
      final rows = rank([
        e('x', pos: 5, pts: 100, w: 3, l: 2),
        e('x', pos: 6, pts: 100, w: 3, l: 2),
        e('y', pos: 1, pts: 200, w: 5),
      ]);
      expect(of(rows, 'x').points, of(rows, 'y').points);
      expect(rows.first.playerId, 'x', reason: '2 Tops y 2 torneos contra 1 Top');
    });

    test('5. a igualdad de puntos y Tops: el winrate ajustado', () {
      final rows = rank([
        e('x', pos: 5, pts: 100, w: 1, l: 4),
        e('y', pos: 5, pts: 100, w: 5),
      ]);
      expect(rows.first.playerId, 'y');
    });

    test('6. más torneos = mejor (participación)', () {
      final rows = rank([
        e('x', pos: 5, pts: 100, w: 2, l: 2),
        e('y', pos: 5, pts: 100, w: 2, l: 2),
        e('y', pos: 20, w: 2, l: 2),
      ]);
      // y: mismos puntos, mismos Tops, mismo WR (4-4 = 50 %) y más torneos.
      expect(rows.first.playerId, 'y');
    });

    test('7. sin partidas: WR neutral y sin dividir por 0', () {
      final r = rank([e('a', pos: 20)]).single;
      expect(r.played, 0);
      expect(r.score!.winrate, isNull);
      expect(r.score!.adjustedWinrate, 50);
      expect(r.score!.topsScore, 0);
    });

    test('8. torneos sin Top Cut cuentan para torneos y winrate, no para los Tops', () {
      final r = rank([
        e('a', pos: 6, pts: 100, cut: 8, players: 24, w: 4, l: 2),
        e('a', pos: 1, pts: 0, cut: 0, players: 5, w: 3), // sin Top Cut (< 6)
      ]).single;
      expect(r.tournaments, 2);
      expect(r.tcTournaments, 1);
      expect(r.tops, 1);
      expect(r.titles, 1);
    });

    test('9. iguales en todo: decide el nombre; comparación por pasos', () {
      final same = rank([
        e('Zoe', pos: 5, pts: 100, w: 3, l: 2),
        e('Ana', pos: 5, pts: 100, w: 3, l: 2),
      ]);
      expect(same.map((r) => r.playerId), ['Ana', 'Zoe']);
      expect(same.map((r) => r.rank), [1, 2]);

      RankingRow row(String id, {int pts = 0, int topCuts = 0, int w = 0, int games = 0, int torn = 1}) =>
          RankingRow(playerId: id, nickname: id, points: pts, tournaments: torn, bestPosition: 1,
              topCuts: topCuts, wins: w, losses: games - w);
      int cmp(RankingRow a, RankingRow b) {
        final rows = [a, b];
        final max = RankingRow.maxOf(rows);
        return RankingRow.compareScore(a.copyWith(score: a.components(max)), b.copyWith(score: b.components(max)));
      }

      expect(cmp(row('a', pts: 500), row('b', pts: 400)), lessThan(0));
      expect(cmp(row('a', pts: 200), row('b', pts: 100, topCuts: 5, w: 50, games: 50, torn: 9)), lessThan(0));
      expect(cmp(row('a', topCuts: 1), row('b', topCuts: 2)), greaterThan(0));
      expect(cmp(row('a', w: 60, games: 100), row('b', w: 7, games: 10)), lessThan(0));
    });
  });

  group('global con temporadas importadas', () {
    test('suma puntos, partidas, torneos y 1 Top si su mejor puesto fue un Top', () {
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
      expect(r.tops, 2, reason: '1 de la app + 1 de la importada (Top 8)');
      expect(r.conversionPct, 100, reason: 'la importada no cuenta para la conversión');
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
      // El 1.º: todos los puntos y el título.
      final winner = rows.firstWhere((r) => r.titles == 1);
      expect(winner.points, 400);
      expect(winner.bestScore, 100);
      expect(rows.first.playerId, winner.playerId, reason: 'más puntos');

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

      // Cierre: la foto guarda los datos y el mismo orden.
      final before = await db.rankingDao.seasonRanking(season);
      await db.rankingDao.closeSeason(season);
      final frozen = await db.rankingDao.seasonRanking(season);
      expect(frozen.map((r) => r.playerId), before.map((r) => r.playerId));
      expect(frozen.first.score!.total, closeTo(before.first.score!.total, 1e-9));
      await db.close();
    });
  });
}
