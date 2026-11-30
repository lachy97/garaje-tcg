import 'dart:math';

import '../models.dart';
import 'standings_calculator.dart';

class PairingOutcome {
  const PairingOutcome(this.pairings, {this.rematches = 0});

  /// Mesas en orden (mesa 1 = mejores puntuaciones). El BYE va al final.
  final List<Pairing> pairings;

  /// > 0 solo si era imposible evitar repetir rivales (torneos muy pequeños).
  final int rematches;
}

/// Motor de pairings Swiss.
///
/// 1. Ronda 1: orden aleatorio.
/// 2. Rondas siguientes (desde el 30/11/2026): por la tabla de clasificación
///    (puntos → OMW% → OOMW% → GW%, la de [StandingsCalculator]): 1 vs 2,
///    3 vs 4, 5 vs 6…
/// 3. Número impar: BYE al jugador más bajo de la tabla que aún no tuvo BYE.
/// 4. Sin revanchas: si a uno le toca un rival con el que ya jugó, se
///    empareja con el siguiente de la tabla con quien no haya jugado
///    (backtracking). Solo si es imposible evitarlo se repite rival, lo
///    menos posible.
class SwissPairingEngine {
  SwissPairingEngine({Random? random, this.maxSteps = 50000})
      : _random = random ?? Random();

  final Random _random;

  /// Límite de pasos del backtracking por intento (protege teléfonos lentos).
  final int maxSteps;
  int _steps = 0;

  PairingOutcome pairRound({
    required int round,
    required List<SwissPlayer> players,
    required List<MatchRecord> previous,
  }) {
    final active = players.where((p) => p.isActiveFor(round)).map((p) => p.id).toList();
    if (active.length < 2) {
      throw const TournamentException('Se necesitan al menos 2 jugadores activos');
    }

    // Historial: rivales previos y BYEs
    final opponents = {for (final id in active) id: <String>{}};
    final hadBye = <String>{};
    for (final m in previous) {
      if (m.isBye) {
        hadBye.add(m.player1Id);
        continue;
      }
      opponents[m.player1Id]?.add(m.player2Id!);
      opponents[m.player2Id!]?.add(m.player1Id);
    }

    // Orden: ronda 1 (o sin resultados aún) al azar; después, la tabla de
    // clasificación (1, 2, 3…), así se cruzan 1 vs 2, 3 vs 4…
    final List<String> order;
    if (round <= 1 || !previous.any((m) => m.result.isReported)) {
      order = [...active]..shuffle(_random);
    } else {
      final activeSet = active.toSet();
      order = [
        for (final s in StandingsCalculator.compute(players: players, matches: previous))
          if (activeSet.contains(s.playerId)) s.playerId,
      ];
      // Por si alguien no saliera en la tabla (no debería), al final.
      order.addAll(active.where((id) => !order.contains(id)));
    }

    String? byePlayer;
    List<(String, String)>? pairs;

    if (order.length.isOdd) {
      // Candidatos al BYE: de abajo hacia arriba, primero los que no tuvieron BYE
      final candidates = [
        ...order.reversed.where((id) => !hadBye.contains(id)),
        ...order.reversed.where(hadBye.contains),
      ];
      for (final c in candidates) {
        final rest = [...order]..remove(c);
        final solved = _trySolve(rest, opponents);
        if (solved != null) {
          byePlayer = c;
          pairs = solved;
          break;
        }
      }
      if (pairs == null) {
        byePlayer = candidates.first;
        final rest = [...order]..remove(byePlayer);
        final greedy = _greedy(rest, opponents);
        return _build(greedy.$1, byePlayer, rematches: greedy.$2);
      }
    } else {
      pairs = _trySolve(order, opponents);
      if (pairs == null) {
        final greedy = _greedy(order, opponents);
        return _build(greedy.$1, null, rematches: greedy.$2);
      }
    }
    return _build(pairs, byePlayer);
  }

  /// Ronda 1 con enfrentamientos definidos a mano por el organizador.
  /// [fixed]: parejas (jugador, rival); rival null = BYE (solo uno, y solo si
  /// el número de jugadores es impar). El resto se empareja al azar; si
  /// queda uno suelto recibe el BYE.
  /// [tables]: mesa elegida para una pareja definida (clave: su primer
  /// jugador). Las parejas sin mesa, primero las definidas y luego las al
  /// azar, ocupan las mesas libres más bajas.
  PairingOutcome pairFirstRoundWith({
    required List<SwissPlayer> players,
    required List<(String, String?)> fixed,
    Map<String, int> tables = const {},
  }) {
    final active = players.where((p) => p.isActiveFor(1)).map((p) => p.id).toList();
    if (active.length < 2) {
      throw const TournamentException('Se necesitan al menos 2 jugadores activos');
    }
    final pool = active.toSet();
    final used = <String>{};
    String? fixedBye;
    for (final (a, b) in fixed) {
      for (final id in [a, if (b != null) b]) {
        if (!pool.contains(id)) {
          throw const TournamentException('Un jugador del enfrentamiento no está inscrito.');
        }
        if (!used.add(id)) {
          throw const TournamentException('Un jugador aparece en dos enfrentamientos.');
        }
      }
      if (b == null) {
        if (fixedBye != null) throw const TournamentException('Solo puede haber un BYE.');
        if (active.length.isEven) {
          throw const TournamentException('Con un número par de jugadores no hay BYE.');
        }
        fixedBye = a;
      }
    }
    final rest = active.where((id) => !used.contains(id)).toList()..shuffle(_random);
    String? bye = fixedBye;
    if (rest.length.isOdd) bye = rest.removeLast();
    final pairs = <(String, String)>[
      for (final (a, b) in fixed)
        if (b != null) (a, b),
      for (var i = 0; i + 1 < rest.length; i += 2) (rest[i], rest[i + 1]),
    ];
    final tableOf = assignTables(
      pairCount: pairs.length,
      chosen: {
        for (var i = 0; i < pairs.length; i++)
          if (tables[pairs[i].$1] case final t?) i: t,
      },
    );
    final ordered = [
      for (var i = 0; i < pairs.length; i++)
        Pairing(player1Id: pairs[i].$1, player2Id: pairs[i].$2, table: tableOf[i]),
    ]..sort((x, y) => x.table!.compareTo(y.table!));
    return PairingOutcome([
      ...ordered,
      if (bye != null) Pairing(player1Id: bye),
    ]);
  }

  /// Número de mesa de cada pareja (por su posición). [chosen]: mesas
  /// elegidas a mano (1..[pairCount], sin repetir); el resto, en orden, toma
  /// las libres más bajas.
  static List<int> assignTables({required int pairCount, Map<int, int> chosen = const {}}) {
    final used = <int>{};
    for (final t in chosen.values) {
      if (t < 1 || t > pairCount) {
        throw TournamentException('La mesa $t no existe (hay $pairCount mesas).');
      }
      if (!used.add(t)) throw TournamentException('La mesa $t está elegida dos veces.');
    }
    final out = List<int>.filled(pairCount, 0);
    var next = 1;
    for (var i = 0; i < pairCount; i++) {
      final t = chosen[i];
      if (t != null) {
        out[i] = t;
        continue;
      }
      while (used.contains(next)) {
        next++;
      }
      used.add(next);
      out[i] = next;
    }
    return out;
  }

  PairingOutcome _build(List<(String, String)> pairs, String? bye, {int rematches = 0}) {
    var table = 1;
    return PairingOutcome([
      for (final (a, b) in pairs) Pairing(player1Id: a, player2Id: b, table: table++),
      if (bye != null) Pairing(player1Id: bye),
    ], rematches: rematches);
  }

  /// Backtracking sin rematches. null si no hay solución (o se agotó el presupuesto).
  List<(String, String)>? _trySolve(List<String> pool, Map<String, Set<String>> opp) {
    _steps = 0;
    try {
      return _solve(pool, opp);
    } on _BudgetExceeded {
      return null;
    }
  }

  List<(String, String)>? _solve(List<String> pool, Map<String, Set<String>> opp) {
    if (pool.isEmpty) return const [];
    if (++_steps > maxSteps) throw const _BudgetExceeded();

    // Poda: si alguien ya jugó contra todos los que quedan, no hay solución.
    for (final p in pool) {
      final played = opp[p]!;
      if (pool.every((q) => q == p || played.contains(q))) return null;
    }

    final a = pool.first;
    for (var i = 1; i < pool.length; i++) {
      final b = pool[i];
      if (opp[a]!.contains(b)) continue;
      final rest = [...pool]
        ..removeAt(i)
        ..removeAt(0);
      final sub = _solve(rest, opp);
      if (sub != null) return [(a, b), ...sub];
    }
    return null;
  }

  /// Plan B: empareja en orden evitando rivales repetidos cuando se puede.
  (List<(String, String)>, int) _greedy(List<String> order, Map<String, Set<String>> opp) {
    final pool = [...order];
    final pairs = <(String, String)>[];
    var rematches = 0;
    while (pool.length >= 2) {
      final a = pool.removeAt(0);
      var idx = pool.indexWhere((b) => !opp[a]!.contains(b));
      if (idx < 0) {
        idx = 0;
        rematches++;
      }
      pairs.add((a, pool.removeAt(idx)));
    }
    return (pairs, rematches);
  }
}

class _BudgetExceeded implements Exception {
  const _BudgetExceeded();
}
