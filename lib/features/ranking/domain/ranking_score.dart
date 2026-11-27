import 'dart:math';

/// Puntuación del ranking de jugadores (desde el 26/11/2026). Dart puro, sin
/// base de datos: se prueba en `test/ranking_score_test.dart`.
///
/// RANKING = P × 0,50 + M × 0,15 + WR_ajustado × 0,20 + TC_ajustado × 0,15
///
/// Los cuatro componentes van de 0 a 100:
/// - **P**: puntos de ranking del jugador ÷ los del que más tiene × 100.
/// - **M**: mejor resultado (1º 100, 2º 80, 3º 65, 4º 50, Top 8 35,
///   Top 16 20, Top 32 10, sin Top Cut 0).
/// - **WR ajustado**: winrate (empate = media victoria) acercado al 50 % según
///   la confianza de la muestra (30 partidas y 5 torneos = confianza total).
/// - **TC ajustado**: conversión a Top Cut acercada a la esperada (plazas ÷
///   participantes de cada torneo) según la confianza (5 torneos).
///
/// Los puntos de cada torneo son los de siempre (`points_scale_entries`): no
/// se cambian ni se añaden.
class RankingScore {
  RankingScore._();

  /// Pesos de cada componente.
  static const wPoints = 0.50;
  static const wBest = 0.15;
  static const wWinrate = 0.20;
  static const wTopCut = 0.15;

  /// Muestra de referencia del winrate (confianza total).
  static const refGames = 30;
  static const refTournaments = 5;

  /// Torneos con Top Cut para confiar del todo en la conversión.
  static const refTopCutTournaments = 5;

  /// Puntuación del mejor resultado en un torneo: [position] final y
  /// [topCutSize] del torneo (0 = sin Top Cut). Fuera del Top Cut, 0.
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

  /// P: puntos sobre los del que más tiene (0 si nadie tiene puntos).
  static double pointsComponent(int points, int maxPoints) =>
      maxPoints <= 0 || points <= 0 ? 0 : points / maxPoints * 100;

  /// Winrate real en %: (victorias + ½ empates) ÷ partidas. null sin partidas.
  static double? winrate(int wins, int draws, int games) => games <= 0 ? null : (wins + 0.5 * draws) / games * 100;

  /// Confianza del winrate: MIN(1, √((partidas/30) × (torneos/5))).
  static double winrateConfidence(int games, int tournaments) {
    if (games <= 0 || tournaments <= 0) return 0;
    return min(1, sqrt((games / refGames) * (tournaments / refTournaments)));
  }

  /// Winrate ajustado: 50 + (WR − 50) × confianza. Sin partidas, 50.
  static double adjustedWinrate(int wins, int draws, int games, int tournaments) {
    final wr = winrate(wins, draws, games);
    if (wr == null) return 50;
    return 50 + (wr - 50) * winrateConfidence(games, tournaments);
  }

  /// Conversión real en %: Top Cuts ÷ torneos con Top Cut. Sin torneos, 0.
  static double conversion(int topCuts, int tcTournaments) =>
      tcTournaments <= 0 ? 0 : topCuts / tcTournaments * 100;

  /// Conversión esperada en un torneo: plazas del Top Cut ÷ participantes.
  static double expectedConversion(int topCutSize, int participants) {
    if (topCutSize <= 0 || participants <= 0) return 0;
    return min(topCutSize, participants) / participants * 100;
  }

  /// Confianza de la conversión: MIN(1, torneos/5).
  static double topCutConfidence(int tcTournaments) =>
      tcTournaments <= 0 ? 0 : min(1, tcTournaments / refTopCutTournaments);

  /// Conversión ajustada: Base + (Conversión − Base) × confianza, con Base =
  /// la media de lo esperado en sus torneos ([baseSum] ÷ torneos). Sin
  /// torneos con Top Cut, 0.
  static double adjustedConversion(int topCuts, int tcTournaments, double baseSum) {
    if (tcTournaments <= 0) return 0;
    final base = baseSum / tcTournaments;
    return base + (conversion(topCuts, tcTournaments) - base) * topCutConfidence(tcTournaments);
  }

  static double total(double p, double m, double wr, double tc) =>
      p * wPoints + m * wBest + wr * wWinrate + tc * wTopCut;

  /// Redondeo a 2 decimales (lo que se ve y lo que decide un empate).
  static double round2(double v) => (v * 100).roundToDouble() / 100;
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

/// Desglose de la puntuación de un jugador (todo de 0 a 100, salvo total).
class RankingComponents {
  const RankingComponents({
    required this.points,
    required this.best,
    required this.winrate,
    required this.winrateConfidence,
    required this.adjustedWinrate,
    required this.conversion,
    required this.expectedConversion,
    required this.topCutConfidence,
    required this.adjustedConversion,
    required this.total,
  });

  /// P.
  final double points;

  /// M.
  final int best;

  /// Winrate real (null sin partidas).
  final double? winrate;
  final double winrateConfidence;
  final double adjustedWinrate;

  /// Conversión real, esperada (Base_TC) y confianza.
  final double conversion;
  final double expectedConversion;
  final double topCutConfidence;
  final double adjustedConversion;

  /// Puntuación final (sin redondear; se muestra con 2 decimales).
  final double total;
}
