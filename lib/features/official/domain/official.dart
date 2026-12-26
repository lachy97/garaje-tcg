import '../../../core/db/app_database.dart';

/// Partidas oficiales fuera de torneo: cálculo de resultados, récords, tabla
/// y cara a cara. Van totalmente aparte de los torneos: nada de aquí entra en
/// el ranking ni en las estadísticas de jugadores y mazos.

enum OfficialOutcome { pending, p1, p2, draw }

/// Resultado de una partida según su marcador (null = pendiente).
OfficialOutcome outcomeOf(OfficialMatch m) {
  final g1 = m.games1, g2 = m.games2;
  if (g1 == null || g2 == null) return OfficialOutcome.pending;
  if (g1 > g2) return OfficialOutcome.p1;
  if (g2 > g1) return OfficialOutcome.p2;
  return OfficialOutcome.draw;
}

/// Marcador "2-1" (con los juegos empatados en medio si hay: "1-1-1").
String scoreText(OfficialMatch m) {
  if (outcomeOf(m) == OfficialOutcome.pending) return 'vs';
  final d = m.gamesDraw ?? 0;
  return d > 0 ? '${m.games1}-$d-${m.games2}' : '${m.games1}-${m.games2}';
}

/// Marcador válido: de 0 a 3 cada número, al menos un juego jugado y como
/// mucho 5 juegos.
String? validateScore(int g1, int draws, int g2) {
  if (g1 < 0 || g2 < 0 || draws < 0 || g1 > 3 || g2 > 3 || draws > 3) {
    return 'Cada número va de 0 a 3.';
  }
  final total = g1 + g2 + draws;
  if (total == 0) return 'Pon al menos un juego.';
  if (total > 5) return 'Como mucho 5 juegos.';
  return null;
}

/// Récord de un jugador (victorias, derrotas, empates y juegos).
class OfficialRecord {
  int wins = 0;
  int losses = 0;
  int draws = 0;
  int gamesWon = 0;
  int gamesLost = 0;

  int get played => wins + losses + draws;

  /// % de victorias (los empates cuentan como partida jugada).
  double get winRate => played == 0 ? 0 : wins / played;

  String get text => draws > 0 ? '$wins-$losses-$draws' : '$wins-$losses';

  void add(OfficialMatch m, String playerId) {
    final o = outcomeOf(m);
    if (o == OfficialOutcome.pending) return;
    final first = m.player1Id == playerId;
    if (!first && m.player2Id != playerId) return;
    gamesWon += (first ? m.games1 : m.games2) ?? 0;
    gamesLost += (first ? m.games2 : m.games1) ?? 0;
    if (o == OfficialOutcome.draw) {
      draws++;
    } else if ((o == OfficialOutcome.p1) == first) {
      wins++;
    } else {
      losses++;
    }
  }
}

/// Récord de [playerId] en [matches].
OfficialRecord recordOf(String playerId, Iterable<OfficialMatch> matches) {
  final r = OfficialRecord();
  for (final m in matches) {
    r.add(m, playerId);
  }
  return r;
}

class OfficialStanding {
  OfficialStanding(this.playerId) : record = OfficialRecord();

  final String playerId;
  final OfficialRecord record;
}

/// Tabla de las partidas oficiales: más victorias, luego mejor % de
/// victorias, menos derrotas y mejor diferencia de juegos. Solo jugadores
/// con alguna partida terminada.
List<OfficialStanding> officialStandings(Iterable<OfficialMatch> matches) {
  final by = <String, OfficialStanding>{};
  for (final m in matches) {
    if (outcomeOf(m) == OfficialOutcome.pending) continue;
    for (final p in [m.player1Id, m.player2Id]) {
      (by[p] ??= OfficialStanding(p)).record.add(m, p);
    }
  }
  final list = by.values.toList()
    ..sort((a, b) {
      final x = a.record, y = b.record;
      var c = y.wins.compareTo(x.wins);
      if (c != 0) return c;
      c = y.winRate.compareTo(x.winRate);
      if (c != 0) return c;
      c = x.losses.compareTo(y.losses);
      if (c != 0) return c;
      return (y.gamesWon - y.gamesLost).compareTo(x.gamesWon - x.gamesLost);
    });
  return list;
}

/// Partidas entre [a] y [b] (en cualquier orden de mesa).
List<OfficialMatch> headToHead(String a, String b, Iterable<OfficialMatch> matches) => [
      for (final m in matches)
        if ((m.player1Id == a && m.player2Id == b) || (m.player1Id == b && m.player2Id == a)) m,
    ];

/// Partidas de [playerId].
List<OfficialMatch> matchesOf(String playerId, Iterable<OfficialMatch> matches) => [
      for (final m in matches)
        if (m.player1Id == playerId || m.player2Id == playerId) m,
    ];
