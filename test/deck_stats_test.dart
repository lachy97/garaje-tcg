import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/enums.dart';
import 'package:garaje_tcg/features/decks/domain/deck_stats.dart';

DeckEntryRow _e(String deck, String player, {int top = 16, int? pos, int pts = 0, int n = 32}) => DeckEntryRow(
    deckId: deck,
    deckName: deck.toUpperCase(),
    playerId: player,
    topCutSize: top,
    finalPosition: pos,
    points: pts,
    participants: n);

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

  test('Como el ranking: puntos y desempate (Tops, WR ajustado, inscripciones)', () {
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
        _e('zz', 'p9', top: 8, pos: 25), // sin Top Cut → Rogue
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
    // Desempate: Tops, WR ajustado e inscripciones respecto al mejor.
    expect(by['bw']!.breakdown!.topsScore, 100);
    expect(by['bw']!.breakdown!.tournamentsScore, 100);
    expect(by['bw']!.bestScore, 100);
    expect(by['tw']!.bestScore, 80);
    expect(by['gb']!.bestScore, 35);
    // Conversión: Top Cuts ÷ inscripciones en torneos con Top Cut.
    expect(by['bw']!.topCuts, 2);
    expect(by['bw']!.conversion, closeTo(2 / 4, 1e-9));
    // Sin espejos y con el empate como media victoria.
    expect(by['bw']!.played, 1);
    expect(by['bw']!.mirrors, 1);
    expect(by['gb']!.winrate, 0.5);
    expect(by['bw']!.presence, closeTo(4 / 10, 1e-9));
    // Orden por puntos; el que no entró a ningún Top Cut es Rogue.
    for (var i = 1; i < list.length; i++) {
      expect(list[i - 1].points >= list[i].points, isTrue);
    }
    expect(list.first.deckId, 'tw');
    expect(by['zz']!.tier, DeckTier.rogue);
    expect(by['zz']!.rank, 4);
    expect(list.first.tier, DeckTier.s);
    // Las partidas de siempre se siguen contando (ficha del mazo).
    expect(by['bw']!.topWins, 1);
    expect(by['tw']!.topLosses, 1);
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
      expect(d.tier, DeckTier.rogue);
    }
  });

  test('Umbrales de tier relativos a los puntos del mejor mazo', () {
    expect(DeckStats.tierFor(75, 100), DeckTier.s);
    expect(DeckStats.tierFor(74.9, 100), DeckTier.a);
    expect(DeckStats.tierFor(50, 100), DeckTier.a);
    expect(DeckStats.tierFor(49, 100), DeckTier.b);
    expect(DeckStats.tierFor(25, 100), DeckTier.b);
    expect(DeckStats.tierFor(24, 100), DeckTier.c);
    expect(DeckStats.tierFor(0, 100), DeckTier.rogue);
    expect(DeckStats.tierFor(0, 0), DeckTier.rogue);
  });

  test('A igualdad de puntos: el desempate (Tops, WR ajustado, inscripciones)', () {
    final list = DeckStats.compute(
      entries: [
        _e('a', 'p1', top: 8, pos: 1, pts: 200),
        _e('b', 'p2', top: 8, pos: 5, pts: 100),
        _e('b', 'p3', top: 8, pos: 6, pts: 100),
      ],
      matches: const [],
    );
    expect(list.first.deckId, 'b', reason: '2 Tops y 2 inscripciones contra 1');
    expect(list.first.tier, DeckTier.s);
    expect(list.last.tier, DeckTier.s, reason: 'mismos puntos');
  });

  test('Empate total se ordena por nombre', () {
    final a = DeckSeasonStats('a', 'Beta');
    final b = DeckSeasonStats('b', 'Alfa');
    final ranked = DeckStats.rank([a, b]);
    expect(ranked.first.name, 'Alfa');
  });
}
