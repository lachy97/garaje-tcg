import 'dart:math';

/// Ranking de jugadores y tier list (desde el 30/11/2026). Dart puro, sin
/// base de datos: se prueba en `test/ranking_score_test.dart`.
///
/// **Orden**: primero los puntos de ranking (PT, la escala de siempre de
/// `points_scale_entries`). A igualdad de puntos decide el **desempate**:
///
///   DESEMPATE = Tops × 0,40 + WR × 0,35 + Torneos × 0,25
///
/// Cada componente va de 0 a 100 respecto al mejor de la clasificación:
/// - **Tops**: veces que entró a un Top Cut ÷ las del que más tiene × 100.
/// - **WR**: winrate ajustado ÷ el mejor winrate ajustado × 100.
/// - **Torneos**: torneos jugados ÷ los del que más jugó × 100.
///
/// **Winrate ajustado** (también para el mejor mazo, el rival más difícil…):
/// (victorias + ½ empates + 10) ÷ (partidas + 20) × 100. Es sumarle 20
/// partidas "imaginarias" al 50 %: con pocas partidas se queda cerca del
/// 50 %, con muchas se acerca al real. Así un 70 % en 10 partidas (56,7)
/// no supera a un 60 % en 100 (58,3).
///
/// El resto de datos de la tabla (mejor puesto, conversión…) es informativo.
class RankingScore {
  RankingScore._();

  /// Pesos del desempate.
  static const wTops = 0.40;
  static const wWinrate = 0.35;
  static const wTournaments = 0.25;

  /// Partidas "imaginarias" al 50 % que se suman al winrate.
  static const priorGames = 20;

  /// Puntuación del mejor resultado en un torneo: [position] final y
  /// [topCutSize] del torneo (0 = sin Top Cut). Fuera del Top Cut, 0.
  /// Informativo (se guarda en las fotos de temporada).
  static int bestScoreFor(int position, int topCutSize) {
    if (topCutSize <= 0 || position <= 0 || position > topCutSize) return 0;
    return switch (position) {
      1 => 100,
      2 => 80,
      3 => 65,
      4 => 50,
      <= 8 => 35,
      <= 16 => 20,
      _ => 10, // 17.º a 32.º de un Top 32
    };
  }

  /// Mejor resultado de un ranking importado (temporadas anteriores a la
  /// app): el puesto (1–4) o el texto ("Top 8", "Top 16", "Sin Top").
  static int bestScoreFromImported(int position, String? label) {
    if (label == null) return position >= 1 && position <= 4 ? bestScoreFor(position, 4) : 0;
    final l = label.toLowerCase();
    if (l.contains('32')) return 10;
    if (l.contains('16')) return 20;
    if (l.contains('8')) return 35;
    return 0;
  }

  /// Winrate real en %: (victorias + ½ empates) ÷ partidas. null sin partidas.
  static double? winrate(int wins, int draws, int games) => games <= 0 ? null : (wins + 0.5 * draws) / games * 100;

  /// Winrate ajustado a la cantidad de partidas (en %). Sin partidas, 50.
  static double adjustedWinrate(int wins, int draws, int games) =>
      (wins + 0.5 * draws + priorGames / 2) / (max(0, games) + priorGames) * 100;

  /// [value] respecto al máximo de la clasificación (0–100).
  static double relative(num value, num maxValue) =>
      maxValue <= 0 || value <= 0 ? 0 : min(100, value / maxValue * 100);

  /// Conversión real en %: Top Cuts ÷ torneos con Top Cut. Sin torneos, 0.
  static double conversion(int topCuts, int tcTournaments) =>
      tcTournaments <= 0 ? 0 : topCuts / tcTournaments * 100;

  /// Conversión esperada en un torneo: plazas del Top Cut ÷ participantes.
  static double expectedConversion(int topCutSize, int participants) {
    if (topCutSize <= 0 || participants <= 0) return 0;
    return min(topCutSize, participants) / participants * 100;
  }

  static double total(double tops, double wr, double tournaments) =>
      tops * wTops + wr * wWinrate + tournaments * wTournaments;

  /// Redondeo a 2 decimales (lo que se ve y lo que decide un empate).
  static double round2(double v) => (v * 100).roundToDouble() / 100;

  /// Compara dos registros por el winrate ajustado (mayor primero); a
  /// igualdad, más partidas primero.
  static int compareWinrate(int w1, int d1, int g1, int w2, int d2, int g2) {
    final c = adjustedWinrate(w2, d2, g2).compareTo(adjustedWinrate(w1, d1, g1));
    return c != 0 ? c : g2.compareTo(g1);
  }
}

/// Máximos de una clasificación (para pasar cada componente a 0–100).
class RankingMax {
  const RankingMax({this.tops = 0, this.winrate = 0, this.tournaments = 0});

  final int tops;
  final double winrate;
  final int tournaments;

  RankingMax include({required int tops, required double winrate, required int tournaments}) => RankingMax(
        tops: tops > this.tops ? tops : this.tops,
        winrate: winrate > this.winrate ? winrate : this.winrate,
        tournaments: tournaments > this.tournaments ? tournaments : this.tournaments,
      );
}

/// Una participación en un torneo terminado (inscripción válida y fila en
/// `season_results`), con las partidas de ese torneo.
class RankingEntry {
  const RankingEntry({
    required this.playerId,
    required this.nickname,
    required this.tournamentId,
    required this.tournamentName,
    required this.date,
    required this.position,
    required this.points,
    required this.topCutSize,
    required this.participants,
    this.wins = 0,
    this.losses = 0,
    this.draws = 0,
  });

  final String playerId;
  final String nickname;
  final String tournamentId;
  final String tournamentName;
  final DateTime date;
  final int position;
  final int points;

  /// Tamaño del Top Cut (el real, si se redujo por drops). 0 = sin Top Cut.
  final int topCutSize;

  /// Inscritos del torneo.
  final int participants;
  final int wins;
  final int losses;
  final int draws;

  int get games => wins + losses + draws;

  /// Torneo con Top Cut: cuenta para la conversión. Los que no tienen Top
  /// Cut (menos de 6 jugadores) solo cuentan para el winrate y los torneos.
  bool get countsForTopCut => topCutSize > 0 && participants > 0;

  /// Entró al Top Cut.
  bool get madeTopCut => countsForTopCut && position >= 1 && position <= topCutSize;

  /// Conversión esperada en este torneo (Base_j).
  double get expected => RankingScore.expectedConversion(topCutSize, participants);

  int get bestScore => RankingScore.bestScoreFor(position, topCutSize);
}

/// Desglose del desempate de un jugador o de un mazo.
class RankingComponents {
  const RankingComponents({
    required this.tops,
    required this.tournaments,
    required this.games,
    required this.winrate,
    required this.adjustedWinrate,
    required this.conversion,
    required this.topsScore,
    required this.winrateScore,
    required this.tournamentsScore,
    required this.max,
  });

  /// Calcula el desglose con los máximos [max] de la clasificación.
  factory RankingComponents.of({
    required int tops,
    required int tournaments,
    required int wins,
    required int draws,
    required int games,
    required int tcTournaments,
    required RankingMax max,
  }) {
    final wr = RankingScore.adjustedWinrate(wins, draws, games);
    return RankingComponents(
      tops: tops,
      tournaments: tournaments,
      games: games,
      winrate: RankingScore.winrate(wins, draws, games),
      adjustedWinrate: wr,
      conversion: RankingScore.conversion(tops, tcTournaments),
      topsScore: RankingScore.relative(tops, max.tops),
      winrateScore: RankingScore.relative(wr, max.winrate),
      tournamentsScore: RankingScore.relative(tournaments, max.tournaments),
      max: max,
    );
  }

  /// Datos de base: Top Cuts, torneos (o inscripciones) y partidas.
  final int tops;
  final int tournaments;
  final int games;

  /// Winrate real (null sin partidas) y ajustado, en %.
  final double? winrate;
  final double adjustedWinrate;

  /// Conversión real a Top Cut (informativa).
  final double conversion;

  /// Componentes de 0 a 100.
  final double topsScore;
  final double winrateScore;
  final double tournamentsScore;

  /// Máximos de la clasificación.
  final RankingMax max;

  /// Desempate (sin redondear; se muestra con 2 decimales).
  double get total => RankingScore.total(topsScore, winrateScore, tournamentsScore);
}
