import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/enums.dart';
import 'package:garaje_tcg/features/tournaments/domain/models.dart';
import 'package:garaje_tcg/features/tournaments/domain/swiss/standings_calculator.dart';
import 'package:garaje_tcg/features/tournaments/domain/swiss/swiss_pairing_engine.dart';

/// Emparejamiento desde la ronda 2 por la tabla: 1 vs 2, 3 vs 4… sin
/// revanchas (30/11/2026).
void main() {
  MatchRecord win(int round, String a, String b) =>
      MatchRecord(round: round, player1Id: a, player2Id: b, result: MatchResult.p1Win, games1: 2, games2: 0);
  MatchRecord close(int round, String a, String b) =>
      MatchRecord(round: round, player1Id: a, player2Id: b, result: MatchResult.p1Win, games1: 2, games2: 1);

  List<(String, String?)> pairsOf(PairingOutcome o) => [for (final p in o.pairings) (p.player1Id, p.player2Id)];

  test('ronda 2: 1 vs 2, 3 vs 4… según la tabla de clasificación', () {
    final players = [for (final id in 'abcdefgh'.split('')) SwissPlayer(id)];
    // Ronda 1: a, c, e, g ganan (a y c 2-0; e y g 2-1 → peor GW%).
    final previous = [win(1, 'a', 'b'), win(1, 'c', 'd'), close(1, 'e', 'f'), close(1, 'g', 'h')];
    final table = [
      for (final s in StandingsCalculator.compute(players: players, matches: previous)) s.playerId,
    ];
    final out = SwissPairingEngine(random: Random(1)).pairRound(round: 2, players: players, previous: previous);
    expect(out.rematches, 0);
    expect(pairsOf(out), [
      (table[0], table[1]),
      (table[2], table[3]),
      (table[4], table[5]),
      (table[6], table[7]),
    ]);
    // Siempre igual (no hay azar desde la ronda 2).
    final again = SwissPairingEngine(random: Random(99)).pairRound(round: 2, players: players, previous: previous);
    expect(pairsOf(again), pairsOf(out));
  });

  test('sin revancha: si el 1 ya jugó con el 2, juega con el 3', () {
    final players = [for (final id in 'abcd'.split('')) SwissPlayer(id)];
    // a 6 pts, b 3, c 3, d 0; a ya jugó con b.
    final previous = [win(1, 'a', 'b'), win(1, 'c', 'd'), win(2, 'a', 'c'), win(2, 'b', 'd')];
    final table = [
      for (final s in StandingsCalculator.compute(players: players, matches: previous)) s.playerId,
    ];
    expect(table.first, 'a');
    final out = SwissPairingEngine().pairRound(round: 3, players: players, previous: previous);
    expect(out.rematches, 0);
    // a ya jugó con b y c: le toca d; b y c entre sí.
    expect(pairsOf(out).toSet(), {('a', 'd'), (table[1], table[2])});
  });

  test('número impar: BYE al más bajo de la tabla que no lo tuvo', () {
    final players = [for (final id in 'abcde'.split('')) SwissPlayer(id)];
    final previous = [
      win(1, 'a', 'b'),
      win(1, 'c', 'd'),
      const MatchRecord(round: 1, player1Id: 'e', result: MatchResult.p1Win),
    ];
    final table = [
      for (final s in StandingsCalculator.compute(players: players, matches: previous)) s.playerId,
    ];
    final out = SwissPairingEngine().pairRound(round: 2, players: players, previous: previous);
    final bye = out.pairings.last;
    expect(bye.isBye, isTrue);
    expect(bye.player1Id, isNot('e'), reason: 'e ya tuvo BYE');
    expect(bye.player1Id, table.lastWhere((id) => id != 'e'));
  });

  test('ronda 1: al azar', () {
    final players = [for (var i = 0; i < 16; i++) SwissPlayer('p$i')];
    final a = SwissPairingEngine(random: Random(1)).pairRound(round: 1, players: players, previous: const []);
    final b = SwissPairingEngine(random: Random(2)).pairRound(round: 1, players: players, previous: const []);
    expect(pairsOf(a), isNot(pairsOf(b)));
  });
}
