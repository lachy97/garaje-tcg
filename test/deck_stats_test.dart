import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/enums.dart';
import 'package:garaje_tcg/features/decks/domain/deck_stats.dart';

DeckEntryRow _e(String deck, String player, {int top = 16, int? pos, int pts = 0, int n = 32, int cp = 500}) => DeckEntryRow(
    deckId: deck,
    deckName: deck.toUpperCase(),
    playerId: player,
    topCutSize: top,
    finalPosition: pos,
    points: pts,
    participants: n,
    championPoints: cp);

DeckMatchRow _m(String d1, String d2, MatchResult r, {bool top = false}) =>
    DeckMatchRow(deck1Id: d1, deck2Id: d2, result: r, isTopCut: top);

void main() {
  test('Puntos de Power por resultado en el Top', () {
    expect(_e('x', 'p', pos: 1).placementPoints, 8);
    expect(_e('x', 'p', pos: 2).placementPoints, 6);
    expect(_e('x', 'p', pos: 3).placementPoints, 4);
    expect(_e('x', 'p', pos: 4).placementPoints, 4);
    expect(_e('x', 'p', pos: 5).placementPoints, 2);
    expect(_e('x', 'p', pos: 8).placementPoints, 2);
    expect(_e('x', 'p', pos: 9).placementPoints, 1);
    expect(_e('x', 'p', pos: 16).placementPoints, 1);
    expect(_e('x', 'p', pos: 17).placementPoints, 0); // fuera del Top 16
    expect(_e('x', 'p', top: 8, pos: 9).placementPoints, 0); // fuera del Top 8
    // Sin Top Cut: cuentan los 4 primeros
    expect(_e('x', 'p', top: 0, pos: 1).placementPoints, 8);
    expect(_e('x', 'p', top: 0, pos: 4).placementPoints, 4);
    expect(_e('x', 'p', top: 0, pos: 5).placementPoints, 0);
    expect(_e('x', 'p').placementPoints, 0); // sin posición
  });

  test('Datos de cada mazo (inscripciones, Tops, puntos, espejos, presencia)', () {
    final list = DeckStats.compute(
      entries: [
        _e('bw', 'p1', top: 8, pos: 1, pts: 500), // campeón
        _e('bw', 'p2', top: 8, pos: 5, pts: 100),
        _e('bw', 'p3', top: 8, pos: 20),
        _e('bw', 'p4', top: 8, pos: 30),
        _e('tw', 'p5', top: 8, pos: 2, pts: 400),
        _e('tw', 'p6', top: 8, pos: 3, pts: 300),
        _e('gb', 'p7', top: 8, pos: 8, pts: 100),
        _e('gb', 'p8', top: 8, pos: 12),
        _e('zz', 'p9', top: 8, pos: 25),
        _e('zz', 'p10', top: 8, pos: 26),
      ],
      matches: [
        _m('bw', 'tw', MatchResult.p1Win, top: true),
        _m('bw', 'bw', MatchResult.p1Win), // espejo: no cuenta para el WR
        _m('gb', 'zz', MatchResult.draw),
      ],
    );
    final by = {for (final d in list) d.deckId: d};
    expect(by['bw']!.points, 600);
    expect(by['tw']!.points, 700);
    expect(by['bw']!.bestScore, 100);
    expect(by['tw']!.bestScore, 80);
    expect(by['bw']!.topCuts, 2);
    expect(by['bw']!.conversion, closeTo(2 / 4, 1e-9));
    // Rendimiento: puntos ÷ los del campeón (500) de cada inscripción.
    expect(by['bw']!.performanceSum, closeTo(100 + 20, 1e-9));
    expect(by['bw']!.played, 1);
    expect(by['bw']!.mirrors, 1);
    expect(by['gb']!.winrate, 0.5);
    expect(by['bw']!.presence, closeTo(4 / 10, 1e-9));
    // Con menos de 3 inscripciones: Pocos datos (y al final).
    for (final id in ['tw', 'gb', 'zz']) {
      expect(by[id]!.tier, DeckTier.few);
    }
    expect(by['bw']!.tier, isNot(DeckTier.few));
    expect(list.first.deckId, 'bw');
    expect(by['bw']!.topWins, 1);
    expect(by['tw']!.topLosses, 1);
  });

  test('Poder: 50 = mazo promedio; tiers, Rogue/Local y Pocos datos', () {
    List<DeckEntryRow> many(String deck, int n, {int tops = 0, int wins = 0}) => [
          for (var i = 0; i < n; i++)
            _e(deck, '$deck$i', top: 8, n: 32, pos: i < wins ? 1 : (i < tops ? 5 : 20), pts: i < wins ? 500 : (i < tops ? 100 : 0)),
        ];
    final list = DeckStats.compute(
      entries: [
        ...many('meta', 10, tops: 6, wins: 3),
        ...many('mid', 10, tops: 3),
        ...many('low', 10, tops: 1),
        ...many('rog', 4),
        ...many('one', 1, tops: 1, wins: 1),
      ],
      matches: const [],
    );
    final by = {for (final d in list) d.deckId: d};
    // Promedio ponderado por inscripciones del Poder = 50.
    final pool = list.where((d) => d.entries >= DeckStats.minEntries);
    final w = pool.fold<int>(0, (a, d) => a + d.entries);
    expect(pool.fold<double>(0, (a, d) => a + d.score * d.entries) / w, closeTo(50, 1e-6));
    expect(by['meta']!.score, greaterThan(by['mid']!.score));
    expect(by['mid']!.score, greaterThan(by['low']!.score));
    expect(by['meta']!.tier, DeckTier.s);
    expect(by['rog']!.tier, DeckTier.rogue, reason: '4 inscripciones sin Top Cut');
    expect(by['one']!.tier, DeckTier.few, reason: '1 inscripción, aunque ganó');
    // Orden: S … D, Rogue/Local, Pocos datos.
    expect(list.map((d) => d.deckId).toList().sublist(3), ['rog', 'one']);
    expect([for (final d in list) d.rank], [1, 2, 3, 4, 5]);
  });

  test('Winrate: 70 % en 10 partidas no supera a 60 % en 100', () {
    final small = DeckSeasonStats('s', 'S')..mWins = 7..mLosses = 3;
    final big = DeckSeasonStats('b', 'B')..mWins = 60..mLosses = 40;
    expect(big.adjustedWinrate, greaterThan(small.adjustedWinrate));
  });

  test('Torneos sin Top Cut: no cuentan para la conversión ni el mejor resultado', () {
    final x = DeckStats.compute(
      entries: [
        _e('x', 'p1', top: 4, pos: 3, pts: 200, n: 8),
        _e('x', 'p2', top: 4, pos: 9, n: 8),
        _e('x', 'p1', top: 0, pos: 1, n: 5), // sin Top Cut
      ],
      matches: const [],
    ).single;
    expect(x.entries, 3);
    expect(x.pilots.length, 2);
    expect(x.tcEntries, 2);
    expect(x.topCuts, 1);
    expect(x.titles, 1);
    expect(x.bestScore, 65);
    expect(x.presence, 1.0);
    // El Power de siempre (ficha del mazo) sigue contando el Top 4 sin Top Cut.
    expect(x.topEntries, 2);
    expect(x.power, 4 + 8);
  });

  test('Doble derrota cuenta como derrota para los dos mazos', () {
    final list = DeckStats.compute(
      entries: [_e('x', 'p1'), _e('y', 'p2')],
      matches: [_m('x', 'y', MatchResult.doubleLoss)],
    );
    for (final d in list) {
      expect(d.swissLosses, 1);
      expect(d.losses, 1);
      expect(d.tier, DeckTier.few);
    }
  });

  test('Umbrales de tier por el Poder', () {
    expect(DeckStats.tierFor(58), DeckTier.s);
    expect(DeckStats.tierFor(57.99), DeckTier.a);
    expect(DeckStats.tierFor(54), DeckTier.a);
    expect(DeckStats.tierFor(53.9), DeckTier.b);
    expect(DeckStats.tierFor(50), DeckTier.b);
    expect(DeckStats.tierFor(49.9), DeckTier.c);
    expect(DeckStats.tierFor(45), DeckTier.c);
    expect(DeckStats.tierFor(44.9), DeckTier.d);
  });

  test('Empate total se ordena por nombre', () {
    final a = DeckSeasonStats('a', 'Beta');
    final b = DeckSeasonStats('b', 'Alfa');
    final ranked = DeckStats.rank([a, b]);
    expect(ranked.first.name, 'Alfa');
  });
}
