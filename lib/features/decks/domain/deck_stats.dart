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

/// Estadísticas de un mazo en la temporada y su puesto en la tier list.
///
/// Desde el 30/11/2026, igual que el ranking de jugadores
/// (`ranking_score.dart`, ver docs/DECISIONES.md):
///   - Orden: primero los **puntos** de ranking ganados por sus pilotos con el
///     mazo. A igualdad, el **desempate** = Tops × 0,40 + WR × 0,35 +
///     Inscripciones × 0,25, cada uno de 0 a 100 respecto al mejor mazo
///     (Tops = inscripciones que entraron al Top Cut; WR = winrate ajustado
///     sin espejos). Después: Tops → WR ajustado → inscripciones → presencia
///     → nombre.
///   - Tier por los puntos respecto al mejor mazo: S ≥ 80 % · A ≥ 60 % ·
///     B ≥ 40 % · C el resto · Rogue/Local = ningún Top Cut.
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

  /// Puesto en la tabla (1 = mejor), tier y desglose del desempate. Se
  /// asignan en [DeckStats.rank].
  int rank = 0;
  DeckTier tier = DeckTier.rogue;
  RankingComponents? breakdown;

  /// Conversión real a Top Cut (0-1): Top Cuts ÷ inscripciones en torneos
  /// con Top Cut.
  double get conversion => tcEntries == 0 ? 0 : topCuts / tcEntries;

  /// Desempate (0–100): ordena a igualdad de puntos.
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

  /// Winrate ajustado sin espejos (en %).
  double get adjustedWinrate => RankingScore.adjustedWinrate(mWins, mDraws, played);

  /// Desglose del desempate con los máximos [max] de la tabla.
  RankingComponents components(RankingMax max) => RankingComponents.of(
        tops: topCuts,
        tournaments: entries,
        wins: mWins,
        draws: mDraws,
        games: played,
        tcTournaments: tcEntries,
        max: max,
      );
}

class DeckStats {
  const DeckStats._();

  /// Umbrales de tier respecto a los puntos del mejor mazo de la temporada.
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

  /// Máximos de [list] (Tops, winrate ajustado, inscripciones).
  static RankingMax maxOf(Iterable<DeckSeasonStats> list) => list.fold(
        const RankingMax(),
        (m, d) => m.include(tops: d.topCuts, winrate: d.adjustedWinrate, tournaments: d.entries),
      );

  /// Calcula el desempate de cada mazo.
  static void scoreAll(List<DeckSeasonStats> list) {
    final max = maxOf(list);
    for (final d in list) {
      d.breakdown = d.components(max);
    }
  }

  /// Ordena (puntos → desempate con 2 decimales → Tops → WR ajustado →
  /// inscripciones → presencia → nombre) y asigna puesto y tier.
  static List<DeckSeasonStats> rank(List<DeckSeasonStats> list) {
    scoreAll(list);
    int desc(double x, double y) => RankingScore.round2(y).compareTo(RankingScore.round2(x));
    list.sort((a, b) {
      var c = b.points.compareTo(a.points);
      if (c != 0) return c;
      c = desc(a.score, b.score);
      if (c != 0) return c;
      c = b.topCuts.compareTo(a.topCuts);
      if (c != 0) return c;
      c = desc(a.adjustedWinrate, b.adjustedWinrate);
      if (c != 0) return c;
      c = b.entries.compareTo(a.entries);
      if (c != 0) return c;
      c = b.presence.compareTo(a.presence);
      if (c != 0) return c;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    final best = list.isEmpty ? 0 : list.first.points;
    for (var i = 0; i < list.length; i++) {
      list[i]
        ..rank = i + 1
        ..tier = list[i].topCuts == 0 ? DeckTier.rogue : tierFor(list[i].points, best);
    }
    return list;
  }

  /// Tier por los puntos respecto a los del mejor mazo (sin Top Cut: Rogue,
  /// eso lo decide [rank]).
  static DeckTier tierFor(num points, num best) {
    if (points <= 0 || best <= 0) return DeckTier.rogue;
    final r = points / best;
    for (final MapEntry(key: tier, value: min) in tierThresholds.entries) {
      if (r >= min) return tier;
    }
    return DeckTier.c;
  }
}
