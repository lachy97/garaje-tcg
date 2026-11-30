import 'ranking_score.dart';

/// Fila del ranking de jugadores con todas sus estadísticas.
/// Dart puro: se construye desde la BD en RankingDao y se puntúa con
/// [RankingRow.scoreAndRank] (ver `ranking_score.dart`).
class RankingRow {
  const RankingRow({
    required this.playerId,
    required this.nickname,
    required this.points,
    required this.tournaments,
    required this.bestPosition,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
    this.lastDeck,
    this.rank = 0,
    this.games,
    this.bestLabel,
    this.titles = 0,
    this.bestScore = 0,
    this.topCuts = 0,
    this.tcTournaments = 0,
    this.expectedSum = 0,
    this.importedTops = 0,
    this.imported = false,
    this.score,
  });

  final String playerId;
  final String nickname;

  /// PT: suma de los puntos de ranking de sus torneos.
  final int points;

  /// Torneos disputados (terminados, con inscripción válida).
  final int tournaments;
  final int bestPosition;
  final int wins;
  final int losses;
  final int draws;
  final String? lastDeck;
  final int rank;

  /// Partidas jugadas tal como vienen en un ranking importado (temporadas
  /// anteriores a la app, sin partidas: el Excel no siempre cuadra con
  /// V+D+E). null = V+D+E.
  final int? games;

  /// Mejor posición como texto ("Top 8", "Sin Top") cuando no se sabe el
  /// puesto exacto (rankings importados). null = "Nº".
  final String? bestLabel;

  /// Torneos ganados (1.º).
  final int titles;

  /// Mejor resultado (100 = campeón… 0 = sin Top Cut). Informativo.
  final int bestScore;

  /// Top Cuts alcanzados y torneos con Top Cut disputados (los torneos sin
  /// Top Cut no cuentan para la conversión).
  final int topCuts;
  final int tcTournaments;

  /// Suma de la conversión esperada (Base_j) de esos torneos.
  final double expectedSum;

  /// Top Cuts que se saben de temporadas importadas (en el global: 1 si su
  /// mejor puesto fue un Top). No cuentan para la conversión.
  final int importedTops;

  /// Veces que entró a un Top Cut (las del desempate).
  int get tops => topCuts + importedTops;

  /// Ranking importado (T1–T3 2026, antes de la app): sin torneos, así que
  /// no lleva desempate; vale el orden oficial por puntos.
  final bool imported;

  /// Puntuación y su desglose (null: ranking importado).
  final RankingComponents? score;

  int get played => games ?? wins + losses + draws;

  /// "1º", "Top 8"…
  String get bestText => bestLabel ?? (bestPosition > 0 ? '$bestPositionº' : '—');

  /// Victorias / partidas jugadas (los BYE no cuentan como partida). Es el
  /// criterio del orden antiguo (rankings importados).
  double get winrate => played == 0 ? 0 : wins / played;

  /// Winrate real en % con el empate como media victoria (null sin partidas).
  double? get winratePct => RankingScore.winrate(wins, draws, played);

  /// Conversión real a Top Cut en %.
  double get conversionPct => RankingScore.conversion(topCuts, tcTournaments);

  RankingRow copyWith({
    int? rank,
    int? wins,
    int? losses,
    int? draws,
    String? lastDeck,
    RankingComponents? score,
  }) =>
      RankingRow(
        games: games,
        bestLabel: bestLabel,
        playerId: playerId,
        nickname: nickname,
        points: points,
        tournaments: tournaments,
        bestPosition: bestPosition,
        wins: wins ?? this.wins,
        losses: losses ?? this.losses,
        draws: draws ?? this.draws,
        lastDeck: lastDeck ?? this.lastDeck,
        rank: rank ?? this.rank,
        titles: titles,
        bestScore: bestScore,
        topCuts: topCuts,
        tcTournaments: tcTournaments,
        expectedSum: expectedSum,
        importedTops: importedTops,
        imported: imported,
        score: score ?? this.score,
      );

  /// Desglose del desempate con los máximos [max] de la clasificación.
  RankingComponents components(RankingMax max) => RankingComponents.of(
        tops: tops,
        tournaments: tournaments,
        wins: wins,
        draws: draws,
        games: played,
        tcTournaments: tcTournaments,
        max: max,
      );

  /// Máximos de [rows] (Tops, winrate ajustado, torneos).
  static RankingMax maxOf(Iterable<RankingRow> rows) => rows.fold(
        const RankingMax(),
        (m, r) => m.include(
            tops: r.tops,
            winrate: RankingScore.adjustedWinrate(r.wins, r.draws, r.played),
            tournaments: r.tournaments),
      );

  /// Orden (30/11, decisión de Lachy): 1) más puntos de torneo; 2) mejor
  /// desempate (Tops 40 % + WR ajustado 35 % + torneos 25 %, 2 decimales);
  /// 3) más Tops; 4) mejor WR ajustado; 5) más torneos. Último: nombre.
  static int compareScore(RankingRow a, RankingRow b) {
    final sa = a.score!, sb = b.score!;
    int desc(double x, double y) => RankingScore.round2(y).compareTo(RankingScore.round2(x));
    if (a.points != b.points) return b.points.compareTo(a.points);
    final t = desc(sa.total, sb.total);
    if (t != 0) return t;
    if (a.tops != b.tops) return b.tops.compareTo(a.tops);
    final w = desc(sa.adjustedWinrate, sb.adjustedWinrate);
    if (w != 0) return w;
    if (a.tournaments != b.tournaments) return b.tournaments.compareTo(a.tournaments);
    return a.nickname.toLowerCase().compareTo(b.nickname.toLowerCase());
  }

  /// Calcula el desempate (con los máximos de [rows]), ordena (puntos y
  /// después desempate, ver [compareScore]) y numera (1, 2, 3…).
  static List<RankingRow> scoreAndRank(Iterable<RankingRow> rows) {
    final all = rows.toList();
    final max = maxOf(all);
    final scored = [for (final r in all) r.copyWith(score: r.components(max))]..sort(compareScore);
    return [for (var i = 0; i < scored.length; i++) scored[i].copyWith(rank: i + 1)];
  }

  /// Puntúa sin cambiar el orden ni el puesto (foto de una temporada
  /// cerrada: el orden es el que quedó al cerrarla).
  static List<RankingRow> scoreOnly(List<RankingRow> rows) {
    final max = maxOf(rows);
    return [for (final r in rows) r.copyWith(score: r.components(max))];
  }

  /// Orden antiguo (rankings importados): 1) puntos ↓, 2) mejor posición ↑,
  /// 3) winrate ↓, 4) menos torneos jugados ↑. Último recurso: nombre.
  static int compare(RankingRow a, RankingRow b) {
    if (a.points != b.points) return b.points.compareTo(a.points);
    if (a.bestPosition != b.bestPosition) return a.bestPosition.compareTo(b.bestPosition);
    final wr = b.winrate - a.winrate;
    if (wr.abs() > 1e-9) return wr > 0 ? 1 : -1;
    if (a.tournaments != b.tournaments) return a.tournaments.compareTo(b.tournaments);
    return a.nickname.toLowerCase().compareTo(b.nickname.toLowerCase());
  }

  /// Ordena por el orden antiguo y numera (1, 2, 3…).
  static List<RankingRow> sortAndRank(Iterable<RankingRow> rows) {
    final list = rows.toList()..sort(compare);
    return [for (var i = 0; i < list.length; i++) list[i].copyWith(rank: i + 1)];
  }
}

/// Acumula las participaciones de un jugador ([RankingEntry]) en una fila.
class RankingAcc {
  RankingAcc(this.playerId, this.nickname);

  final String playerId;
  String nickname;
  int points = 0, tournaments = 0, wins = 0, losses = 0, draws = 0, titles = 0;
  int best = 0, bestScore = 0, topCuts = 0, tcTournaments = 0, importedTops = 0;

  /// Partidas jugadas cuando alguna temporada importada trae su propio PJ.
  int? games;
  String? bestLabel;
  double expectedSum = 0;
  String? lastDeck;

  void addEntry(RankingEntry e) {
    points += e.points;
    tournaments++;
    wins += e.wins;
    losses += e.losses;
    draws += e.draws;
    if (games != null) games = games! + e.games;
    if (e.position == 1) titles++;
    _best(e.position, null);
    if (e.bestScore > bestScore) bestScore = e.bestScore;
    if (e.countsForTopCut) {
      tcTournaments++;
      expectedSum += e.expected;
      if (e.madeTopCut) topCuts++;
    }
  }

  /// Suma una fila ya hecha (otra temporada, para el ranking global). Las
  /// importadas no traen torneos: suman puntos, partidas, torneos, mejor
  /// resultado y 1 Top si su mejor puesto fue un Top, pero no la conversión.
  void addRow(RankingRow r) {
    points += r.points;
    tournaments += r.tournaments;
    final before = wins + losses + draws;
    wins += r.wins;
    losses += r.losses;
    draws += r.draws;
    if (r.games != null || games != null) games = (games ?? before) + r.played;
    titles += r.imported ? (r.bestPosition == 1 && r.bestLabel == null ? 1 : 0) : r.titles;
    _best(r.bestPosition, r.bestLabel);
    final m = r.imported ? RankingScore.bestScoreFromImported(r.bestPosition, r.bestLabel) : r.bestScore;
    if (m > bestScore) bestScore = m;
    topCuts += r.topCuts;
    tcTournaments += r.tcTournaments;
    // De una importada solo se sabe si llegó a algún Top (su mejor puesto).
    importedTops += r.imported ? (m > 0 ? 1 : 0) : r.importedTops;
    expectedSum += r.expectedSum;
    // Las temporadas llegan en orden: se queda el último mazo conocido.
    if (r.lastDeck != null) lastDeck = r.lastDeck;
  }

  void _best(int position, String? label) {
    // Mejor posición: la más baja (0 = sin dato).
    if (position > 0 && (best == 0 || position < best)) {
      best = position;
      bestLabel = label;
    }
  }

  RankingRow toRow() => RankingRow(
        playerId: playerId,
        nickname: nickname,
        points: points,
        tournaments: tournaments,
        bestPosition: best,
        bestLabel: bestLabel,
        wins: wins,
        losses: losses,
        draws: draws,
        games: games,
        lastDeck: lastDeck,
        titles: titles,
        bestScore: bestScore,
        topCuts: topCuts,
        tcTournaments: tcTournaments,
        expectedSum: expectedSum,
        importedTops: importedTops,
      );
}
