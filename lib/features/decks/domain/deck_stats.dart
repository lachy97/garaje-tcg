import '../../../core/db/enums.dart';
import '../../ranking/domain/ranking_score.dart';

/// Un match de la temporada visto desde la BD (sin BYE, ya reportado).
class DeckMatchRow {
  const DeckMatchRow({
    required this.deck1Id,
    required this.deck2Id,
    required this.result,
    required this.isTopCut,
  });

  final String? deck1Id;
  final String? deck2Id;
  final MatchResult result;
  final bool isTopCut;
}

/// Una inscripción (jugador + mazo) en un torneo terminado de la temporada.
class DeckEntryRow {
  const DeckEntryRow({
    required this.deckId,
    required this.deckName,
    required this.playerId,
    required this.topCutSize,
    this.finalPosition,
    this.imagePath,
    this.points = 0,
    this.participants = 0,
  });

  final String deckId;
  final String deckName;
  final String? imagePath;
  final String playerId;

  /// Top Cut de ese torneo (0 = sin Top).
  final int topCutSize;
  final int? finalPosition;

  /// Puntos de ranking que ganó el piloto en ese torneo (`season_results`).
  final int points;

  /// Inscritos del torneo.
  final int participants;

  /// Hasta qué puesto se considera "Top" en ese torneo: el Top Cut o, si el
  /// torneo no tuvo Top Cut, los 4 primeros (Power y ficha del mazo).
  int get topLimit => topCutSize > 0 ? topCutSize : 4;

  bool get madeTop => finalPosition != null && finalPosition! <= topLimit;

  /// Como en el ranking de jugadores: el torneo tiene Top Cut y cuenta para
  /// la conversión; entró a ese Top Cut.
  bool get countsForTopCut => topCutSize > 0 && participants > 0;
  bool get madeTopCut => countsForTopCut && finalPosition != null && finalPosition! >= 1 && finalPosition! <= topCutSize;

  /// Puntos de Power por el resultado en el Top (fuera del Top: 0).
  int get placementPoints {
    final pos = finalPosition;
    if (!madeTop || pos == null) return 0;
    if (pos == 1) return 8;
    if (pos == 2) return 6;
    if (pos <= 4) return 4;
    if (pos <= 8) return 2;
    return 1; // Top 16 / Top 32
  }
}

/// [rogue] = mazos que no entraron a ningún Top Cut en la temporada.
enum DeckTier { s, a, b, c, rogue }

extension DeckTierLabel on DeckTier {
  String get label => switch (this) {
        DeckTier.s => 'S',
        DeckTier.a => 'A',
        DeckTier.b => 'B',
        DeckTier.c => 'C',
        DeckTier.rogue => 'R',
      };
}

/// Estadísticas de un mazo en la temporada + puntuación de la tier list.
///
/// Desde el 26/11/2026, con las mismas fórmulas que el ranking de jugadores
/// (`ranking_score.dart`, ver docs/DECISIONES.md):
///   Puntuación = P × 0,50 + M × 0,15 + WR ajustado × 0,20 + TC ajustado × 0,15
///   - P: puntos de ranking ganados con el mazo ÷ los del mejor mazo × 100.
///   - M: su mejor resultado (1º 100 … Top 16 20 · Top 32 10 · sin Top Cut 0).
///   - WR ajustado: sin espejos, empate = media victoria; confianza con 30
///     partidas y 5 inscripciones.
///   - TC ajustado: Top Cuts ÷ inscripciones en torneos con Top Cut, frente a
///     lo esperado (plazas ÷ inscritos de cada torneo); confianza con 5.
///   Tier relativo a la mejor puntuación: S ≥ 80 % · A ≥ 60 % · B ≥ 40 % · C el
///   resto · Rogue/Local = ningún Top Cut.
///   Orden: puntuación → puntos → títulos → WR ajustado → conversión ajustada
///   → presencia → nombre.
class DeckSeasonStats {
  DeckSeasonStats(this.deckId, this.name, {this.imagePath});

  final String deckId;
  final String name;
  final String? imagePath;

  int entries = 0; // inscripciones (veces jugado en un torneo)
  final Set<String> pilots = {};
  int swissWins = 0;
  int swissLosses = 0;
  int swissDraws = 0;
  int topWins = 0;
  int topLosses = 0;
  int topEntries = 0;
  int titles = 0;
  int? bestPosition;

  /// Suma de puntos por resultados en el Top (8/6/4/2/1). Se sigue
  /// calculando para la ficha del mazo; ya no ordena la tier list.
  int power = 0;

  /// Puntos de ranking ganados por sus pilotos con este mazo.
  int points = 0;

  /// M: mejor resultado (0–100).
  int bestScore = 0;

  /// Inscripciones en torneos con Top Cut, cuántas entraron y la suma de la
  /// conversión esperada (Base_j) de esos torneos.
  int tcEntries = 0;
  int topCuts = 0;
  double expectedSum = 0;

  /// Partidas contra otros mazos (sin espejos): para el winrate.
  int mWins = 0;
  int mLosses = 0;
  int mDraws = 0;

  /// Espejos (contra el mismo mazo).
  int mirrors = 0;

  /// Fracción del total de inscripciones de la temporada (0-1). Se asigna en
  /// [DeckStats.compute].
  double presence = 0;

  /// Puesto en la tabla (1 = mejor), tier y desglose de la puntuación. Se
  /// asignan en [DeckStats.rank].
  int rank = 0;
  DeckTier tier = DeckTier.rogue;
  RankingComponents? breakdown;

  /// Conversión real a Top Cut (0-1): Top Cuts ÷ inscripciones en torneos
  /// con Top Cut.
  double get conversion => tcEntries == 0 ? 0 : topCuts / tcEntries;

  /// Valor que ordena la tier list (la puntuación, 0–100).
  double get score => breakdown?.total ?? 0;

  /// Partidas sin espejos (las del winrate).
  int get played => mWins + mLosses + mDraws;
  int get wins => mWins;
  int get losses => mLosses;
  int get draws => mDraws;

  int get swissPlayed => swissWins + swissLosses + swissDraws;
  int get topPlayed => topWins + topLosses;

  /// Winrate real sin espejos (0-1), con el empate como media victoria.
  double get winrate => played == 0 ? 0 : (mWins + 0.5 * mDraws) / played;

  /// Componentes con [maxPoints] = puntos del mejor mazo.
  RankingComponents components(int maxPoints) {
    final p = RankingScore.pointsComponent(points, maxPoints);
    final wr = RankingScore.adjustedWinrate(mWins, mDraws, played, entries);
    final tc = RankingScore.adjustedConversion(topCuts, tcEntries, expectedSum);
    return RankingComponents(
      points: p,
      best: bestScore,
      winrate: RankingScore.winrate(mWins, mDraws, played),
      winrateConfidence: RankingScore.winrateConfidence(played, entries),
      adjustedWinrate: wr,
      conversion: RankingScore.conversion(topCuts, tcEntries),
      expectedConversion: tcEntries == 0 ? 0 : expectedSum / tcEntries,
      topCutConfidence: RankingScore.topCutConfidence(tcEntries),
      adjustedConversion: tc,
      total: RankingScore.total(p, bestScore.toDouble(), wr, tc),
    );
  }
}

class DeckStats {
  const DeckStats._();

  /// Umbrales de tier respecto a la mejor puntuación de la temporada.
  /// S ≥ 80 % · A ≥ 60 % · B ≥ 40 % · C el resto · Rogue/Local = sin Top Cut.
  static const tierThresholds = {DeckTier.s: 0.80, DeckTier.a: 0.60, DeckTier.b: 0.40};

  static List<DeckSeasonStats> compute({
    required List<DeckEntryRow> entries,
    required List<DeckMatchRow> matches,
  }) {
    final byId = <String, DeckSeasonStats>{};
    for (final e in entries) {
      final s = byId[e.deckId] ??= DeckSeasonStats(e.deckId, e.deckName, imagePath: e.imagePath);
      s.entries++;
      s.pilots.add(e.playerId);
      if (e.madeTop) s.topEntries++;
      s.power += e.placementPoints;
      s.points += e.points;
      final pos = e.finalPosition;
      if (pos != null) {
        if (pos == 1) s.titles++;
        if (s.bestPosition == null || pos < s.bestPosition!) s.bestPosition = pos;
        final m = RankingScore.bestScoreFor(pos, e.topCutSize);
        if (m > s.bestScore) s.bestScore = m;
      }
      if (e.countsForTopCut) {
        s.tcEntries++;
        s.expectedSum += RankingScore.expectedConversion(e.topCutSize, e.participants);
        if (e.madeTopCut) s.topCuts++;
      }
    }

    void win(String? id, bool top) {
      final s = id == null ? null : byId[id];
      if (s == null) return;
      top ? s.topWins++ : s.swissWins++;
    }

    void loss(String? id, bool top) {
      final s = id == null ? null : byId[id];
      if (s == null) return;
      top ? s.topLosses++ : s.swissLosses++;
    }

    void draw(String? id) {
      final s = id == null ? null : byId[id];
      if (s != null) s.swissDraws++;
    }

    // Winrate sin espejos: [res] 0 victoria, 1 derrota, 2 empate.
    void vs(String? id, int res) {
      final s = id == null ? null : byId[id];
      if (s == null) return;
      switch (res) {
        case 0:
          s.mWins++;
        case 1:
          s.mLosses++;
        default:
          s.mDraws++;
      }
    }

    for (final m in matches) {
      final mirror = m.deck1Id != null && m.deck1Id == m.deck2Id;
      if (mirror && m.result != MatchResult.pending) byId[m.deck1Id]?.mirrors++;
      switch (m.result) {
        case MatchResult.p1Win:
          win(m.deck1Id, m.isTopCut);
          loss(m.deck2Id, m.isTopCut);
          if (!mirror) {
            vs(m.deck1Id, 0);
            vs(m.deck2Id, 1);
          }
        case MatchResult.p2Win:
          win(m.deck2Id, m.isTopCut);
          loss(m.deck1Id, m.isTopCut);
          if (!mirror) {
            vs(m.deck2Id, 0);
            vs(m.deck1Id, 1);
          }
        case MatchResult.draw:
          draw(m.deck1Id);
          draw(m.deck2Id);
          if (!mirror) {
            vs(m.deck1Id, 2);
            vs(m.deck2Id, 2);
          }
        case MatchResult.doubleLoss:
          loss(m.deck1Id, m.isTopCut);
          loss(m.deck2Id, m.isTopCut);
          if (!mirror) {
            vs(m.deck1Id, 1);
            vs(m.deck2Id, 1);
          }
        case MatchResult.pending:
          break;
      }
    }
    final total = entries.length;
    for (final s in byId.values) {
      s.presence = total == 0 ? 0 : s.entries / total;
    }
    return rank(byId.values.toList());
  }

  /// Puntúa, ordena (puntuación con 2 decimales → puntos → títulos → WR
  /// ajustado → conversión ajustada → presencia → nombre) y asigna puesto y
  /// tier.
  static List<DeckSeasonStats> rank(List<DeckSeasonStats> list) {
    final maxPoints = list.fold<int>(0, (m, d) => d.points > m ? d.points : m);
    for (final d in list) {
      d.breakdown = d.components(maxPoints);
    }
    int desc(double x, double y) => RankingScore.round2(y).compareTo(RankingScore.round2(x));
    list.sort((a, b) {
      final sa = a.breakdown!, sb = b.breakdown!;
      var c = desc(sa.total, sb.total);
      if (c != 0) return c;
      c = b.points.compareTo(a.points);
      if (c != 0) return c;
      c = b.titles.compareTo(a.titles);
      if (c != 0) return c;
      c = desc(sa.adjustedWinrate, sb.adjustedWinrate);
      if (c != 0) return c;
      c = desc(sa.adjustedConversion, sb.adjustedConversion);
      if (c != 0) return c;
      c = b.presence.compareTo(a.presence);
      if (c != 0) return c;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final best = list.isEmpty ? 0.0 : list.first.score;
    for (var i = 0; i < list.length; i++) {
      list[i]
        ..rank = i + 1
        ..tier = list[i].topCuts == 0 ? DeckTier.rogue : tierFor(list[i].score, best);
    }
    return list;
  }

  /// Tier por la puntuación respecto a la mejor (sin Top Cut: Rogue, eso lo
  /// decide [rank]).
  static DeckTier tierFor(double score, double best) {
    if (score <= 0 || best <= 0) return DeckTier.rogue;
    final r = score / best;
    for (final MapEntry(key: tier, value: min) in tierThresholds.entries) {
      if (r >= min) return tier;
    }
    return DeckTier.c;
  }
}
