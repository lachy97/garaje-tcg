import '../../../core/db/enums.dart';
import 'dart:math' as math;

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
    this.championPoints = 0,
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

  /// Puntos de ranking del campeón de ese torneo (los más altos).
  final int championPoints;

  /// Rendimiento en ese torneo (0–100): sus puntos ÷ los del campeón.
  double get performance => championPoints <= 0 ? 0 : points / championPoints * 100;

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

/// Tiers de la tier list (en este orden en la pantalla y en la imagen):
/// S, A, B, C, D por el Poder; [rogue] = Rogue/Local (3 o más inscripciones
/// y ningún Top Cut); [few] = pocos datos (menos de 3 inscripciones).
enum DeckTier { s, a, b, c, d, rogue, few }

extension DeckTierLabel on DeckTier {
  String get label => switch (this) {
        DeckTier.s => 'S',
        DeckTier.a => 'A',
        DeckTier.b => 'B',
        DeckTier.c => 'C',
        DeckTier.d => 'D',
        DeckTier.rogue => 'R',
        DeckTier.few => '–',
      };
}

/// Desglose del Poder de un mazo: los cuatro datos, el promedio de la
/// temporada de cada uno y cuánto se separa (en desviaciones típicas).
class DeckScore {
  const DeckScore({
    required this.conversion,
    required this.winrate,
    required this.performance,
    required this.impactPct,
    required this.impact,
    required this.z,
    required this.mean,
    required this.power,
    this.compared = 0,
  });

  /// Conversión ajustada (esperada = 50, el doble = 100).
  final double conversion;

  /// Winrate ajustado sin espejos (%).
  final double winrate;

  /// Rendimiento ajustado (media de la temporada = 50, el doble = 100).
  final double performance;

  /// % de todos los Top Cut de la temporada que se llevó, y su raíz (lo que
  /// entra en la fórmula).
  final double impactPct;
  final double impact;

  /// Desviaciones respecto al mazo promedio: conv, wr, rend, impact.
  final ({double conversion, double winrate, double performance, double impact}) z;

  /// Promedio de la temporada de cada dato (por inscripciones).
  final ({double conversion, double winrate, double performance, double impact}) mean;

  /// Poder (50 = mazo promedio; cada 10 = una desviación típica).
  final double power;

  /// Mazos con los que se compara (los de 3 o más inscripciones). Con 0
  /// todavía no hay promedio y el Poder vale 50.
  final int compared;
}

/// Estadísticas de un mazo en la temporada y su puesto en la tier list.
///
/// Desde el 01/12/2026 (ver docs/DECISIONES.md), por el **Poder**:
///   Poder = 50 + 10 × z(Conversión·0,35 + Winrate·0,30 + Rendimiento·0,20
///           + Impacto·0,15)
///   - Conversión: (Tops + 5 × esperada) ÷ (torneos con Top Cut + 5), con la
///     esperada (plazas ÷ inscritos) = 50 y el doble = 100.
///   - Winrate: (V + ½E + 10) ÷ (PJ + 20), sin espejos.
///   - Rendimiento: puntos ÷ puntos del campeón en cada torneo, con 5 usos
///     imaginarios a la media; la media = 50 y el doble = 100.
///   - Impacto: √(% de todos los Top Cut de la temporada).
///   Cada dato se compara con el mazo promedio (por inscripciones, entre los
///   que tienen 3 o más) y la suma se vuelve a escalar: 50 = promedio.
///   Tiers: S ≥ 58 · A ≥ 54 · B ≥ 50 · C ≥ 45 · D el resto · Rogue/Local = 3+
///   inscripciones sin Top Cut · Pocos datos = menos de 3 inscripciones.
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

  /// Suma del rendimiento de cada inscripción (puntos ÷ los del campeón ×
  /// 100).
  double performanceSum = 0;

  /// Puesto en la tabla (1 = mejor), tier y desglose del Poder. Se asignan
  /// en [DeckStats.rank].
  int rank = 0;
  DeckTier tier = DeckTier.few;
  DeckScore? breakdown;

  /// Conversión real a Top Cut (0-1): Top Cuts ÷ inscripciones en torneos
  /// con Top Cut.
  double get conversion => tcEntries == 0 ? 0 : topCuts / tcEntries;

  /// Poder (50 = mazo promedio de la temporada).
  double get score => breakdown?.power ?? 0;

  /// Partidas sin espejos (las del winrate).
  int get played => mWins + mLosses + mDraws;
  int get wins => mWins;
  int get losses => mLosses;
  int get draws => mDraws;

  int get swissPlayed => swissWins + swissLosses + swissDraws;
  int get topPlayed => topWins + topLosses;

  /// Winrate real sin espejos (0-1), con el empate como media victoria.
  double get winrate => played == 0 ? 0 : (mWins + 0.5 * mDraws) / played;

  /// Winrate ajustado sin espejos (en %).
  double get adjustedWinrate => RankingScore.adjustedWinrate(mWins, mDraws, played);

}

class DeckStats {
  const DeckStats._();

  /// Pesos del Poder.
  static const wConversion = 0.35;
  static const wWinrate = 0.30;
  static const wPerformance = 0.20;
  static const wImpact = 0.15;

  /// Usos "imaginarios" a lo normal en la conversión y el rendimiento.
  static const prior = 5;

  /// Inscripciones mínimas para entrar en un tier (si no, Pocos datos).
  static const minEntries = 3;

  /// Poder mínimo de cada tier (D: el resto).
  static const tierThresholds = {DeckTier.s: 58.0, DeckTier.a: 54.0, DeckTier.b: 50.0, DeckTier.c: 45.0};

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
      s.performanceSum += e.performance;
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

  /// Calcula el Poder de cada mazo (ver [DeckSeasonStats]).
  static void scoreAll(List<DeckSeasonStats> list) {
    final totalEntries = list.fold<int>(0, (a, d) => a + d.entries);
    final totalTops = list.fold<int>(0, (a, d) => a + d.topCuts);
    final totalTc = list.fold<int>(0, (a, d) => a + d.tcEntries);
    // Conversión general (por si un mazo no jugó torneos con Top Cut) y
    // rendimiento medio por inscripción.
    final convGeneral = totalTc == 0 ? 0.0 : totalTops / totalTc;
    final perfMean = totalEntries == 0 ? 0.0 : list.fold<double>(0, (a, d) => a + d.performanceSum) / totalEntries;
    const k = prior;

    double conv(DeckSeasonStats d) {
      final expected = d.tcEntries == 0 ? convGeneral : d.expectedSum / 100 / d.tcEntries;
      if (expected <= 0) return 50;
      final adj = (d.topCuts + k * expected) / (d.tcEntries + k);
      return math.min(100, 50 * adj / expected);
    }

    double perf(DeckSeasonStats d) {
      if (perfMean <= 0) return 50;
      return math.min(100, 50 * ((d.performanceSum + k * perfMean) / (d.entries + k)) / perfMean);
    }

    double impactPct(DeckSeasonStats d) => totalTops == 0 ? 0 : d.topCuts / totalTops * 100;

    final values = {
      for (final d in list)
        d: [conv(d), d.adjustedWinrate, perf(d), math.sqrt(impactPct(d))],
    };
    // Promedio y desviación por inscripciones, entre los que tienen datos.
    final pool = list.where((d) => d.entries >= minEntries).toList();
    (double, double) stats(double Function(DeckSeasonStats) f) {
      final w = pool.fold<int>(0, (a, d) => a + d.entries);
      if (w == 0) return (0, 0);
      final m = pool.fold<double>(0, (a, d) => a + f(d) * d.entries) / w;
      final v = pool.fold<double>(0, (a, d) => a + d.entries * (f(d) - m) * (f(d) - m)) / w;
      return (m, math.sqrt(v));
    }

    final st = [for (var i = 0; i < 4; i++) stats((d) => values[d]![i])];
    double zOf(DeckSeasonStats d, int i) => st[i].$2 <= 1e-9 ? 0 : (values[d]![i] - st[i].$1) / st[i].$2;
    const weights = [wConversion, wWinrate, wPerformance, wImpact];
    final raw = {
      for (final d in list) d: [for (var i = 0; i < 4; i++) weights[i] * zOf(d, i)].fold<double>(0, (a, b) => a + b),
    };
    final (rm, rsd) = stats((d) => raw[d]!);
    for (final d in list) {
      final v = values[d]!;
      d.breakdown = DeckScore(
        conversion: v[0],
        winrate: v[1],
        performance: v[2],
        impactPct: impactPct(d),
        impact: v[3],
        z: (conversion: zOf(d, 0), winrate: zOf(d, 1), performance: zOf(d, 2), impact: zOf(d, 3)),
        mean: (conversion: st[0].$1, winrate: st[1].$1, performance: st[2].$1, impact: st[3].$1),
        power: rsd <= 1e-9 ? 50 : 50 + 10 * (raw[d]! - rm) / rsd,
        compared: pool.length,
      );
    }
  }

  /// Tier de un mazo ya puntuado.
  static DeckTier tierOf(DeckSeasonStats d) {
    if (d.entries < minEntries) return DeckTier.few;
    if (d.topCuts == 0) return DeckTier.rogue;
    return tierFor(d.score);
  }

  /// Tier por el Poder (S, A, B, C o D).
  static DeckTier tierFor(double power) {
    for (final MapEntry(key: tier, value: min) in tierThresholds.entries) {
      if (RankingScore.round2(power) >= min) return tier;
    }
    return DeckTier.d;
  }

  /// Calcula el Poder, asigna tier y ordena: por tier (S … D, Rogue/Local,
  /// Pocos datos) y dentro de cada uno por Poder (2 decimales) → Tops →
  /// inscripciones → nombre. Numera 1, 2, 3…
  static List<DeckSeasonStats> rank(List<DeckSeasonStats> list) {
    scoreAll(list);
    for (final d in list) {
      d.tier = tierOf(d);
    }
    int desc(double x, double y) => RankingScore.round2(y).compareTo(RankingScore.round2(x));
    list.sort((a, b) {
      var c = a.tier.index.compareTo(b.tier.index);
      if (c != 0) return c;
      c = desc(a.score, b.score);
      if (c != 0) return c;
      c = b.topCuts.compareTo(a.topCuts);
      if (c != 0) return c;
      c = b.entries.compareTo(a.entries);
      if (c != 0) return c;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    for (var i = 0; i < list.length; i++) {
      list[i].rank = i + 1;
    }
    return list;
  }
}
