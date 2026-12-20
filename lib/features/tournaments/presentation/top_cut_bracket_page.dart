import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/common.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/enums.dart';
import '../../../core/db/daos/tournaments_dao.dart' show RegisteredPlayer;
import 'providers.dart';

/// Cuadro del Top Cut (brackets): una columna por ronda (Top 16, Cuartos,
/// Semis, Final), cada cruce con sus dos jugadores (puesto del Swiss,
/// nombre y juegos ganados) y el ganador resaltado. Las rondas que aún no
/// se jugaron salen con "Por definir". Debajo de la final, el 3.er puesto.
class TopCutBracketPage extends ConsumerWidget {
  const TopCutBracketPage({super.key, required this.tournament});

  final Tournament tournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = tournament;
    final rounds = ref.watch(roundsProvider(t.id));
    final matches = ref.watch(tournamentMatchesProvider(t.id));
    final registered = ref.watch(registeredProvider(t.id)).value ?? const <RegisteredPlayer>[];
    final names = {for (final r in registered) r.player.id: r.player.nickname};
    final seeds = {
      for (final r in registered)
        if (r.entry.swissPosition != null) r.player.id: r.entry.swissPosition!,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('CUADRO DEL TOP CUT')),
      body: AsyncView(
        value: rounds,
        builder: (rs) => AsyncView(
          value: matches,
          builder: (ms) {
            final data = BracketData.from(rounds: rs, matches: ms, topCutSize: t.topCutSize);
            if (data == null) {
              return const EmptyState(
                icon: Icons.account_tree_outlined,
                title: 'Aún no hay Top Cut',
                subtitle: 'El cuadro aparece al empezar el Top Cut.',
              );
            }
            return InteractiveViewer(
              constrained: false,
              minScale: 0.4,
              maxScale: 2,
              boundaryMargin: const EdgeInsets.all(80),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _Bracket(data: data, names: names, seeds: seeds),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Cruces del Top Cut por ronda (las que faltan, vacías).
class BracketData {
  const BracketData({required this.columns, required this.labels, this.thirdPlace});

  /// columns[k][i] = cruce i de la ronda k (null = aún no se juega).
  final List<List<Match?>> columns;
  final List<String> labels;
  final Match? thirdPlace;

  /// Cruce [i] de la ronda [k] aún sin generar: ganadores ya conocidos de
  /// los dos cruces de la ronda anterior que llegan a él.
  (String?, String?) expected(int k, int i) {
    String? w(Match? m) => m == null ? null : winnerOf(m);
    final prev = columns[k - 1];
    return (w(prev[2 * i]), 2 * i + 1 < prev.length ? w(prev[2 * i + 1]) : null);
  }

  /// Ganador de la final (o null).
  String? get champion {
    final f = columns.last.first;
    return f == null ? null : winnerOf(f);
  }

  static String? winnerOf(Match m) => switch (m.result) {
        MatchResult.p1Win => m.player1Id,
        MatchResult.p2Win => m.player2Id,
        _ => null,
      };

  static String labelFor(int size) => switch (size) {
        2 => 'Final',
        4 => 'Semis',
        8 => 'Cuartos',
        _ => 'Top $size',
      };

  /// null si el torneo aún no tiene Top Cut.
  static BracketData? from({required List<Round> rounds, required List<Match> matches, required int topCutSize}) {
    final top = rounds.where((r) => r.phase == RoundPhase.topCut).toList()..sort((a, b) => a.number.compareTo(b.number));
    if (top.isEmpty) return null;
    // Tamaño: el de la primera ronda del Top (el real, si se redujo por drops).
    final size = top.first.bracketSize ?? (topCutSize > 1 ? topCutSize : 2);
    if (size < 2 || (size & (size - 1)) != 0) return null;
    var roundsCount = 0;
    while ((size >> roundsCount) >= 2) {
      roundsCount++;
    }
    final columns = <List<Match?>>[];
    final labels = <String>[];
    Match? third;
    for (var k = 0; k < roundsCount; k++) {
      final n = size >> (k + 1);
      final col = List<Match?>.filled(n, null);
      final round = k < top.length ? top[k] : null;
      if (round != null) {
        for (final m in matches.where((m) => m.roundId == round.id)) {
          if (m.isThirdPlace) {
            third = m;
            continue;
          }
          final slot = (m.tableNumber ?? 0) - 1;
          if (slot >= 0 && slot < n) col[slot] = m;
        }
      }
      columns.add(col);
      labels.add(labelFor(size >> k));
    }
    return BracketData(columns: columns, labels: labels, thirdPlace: third);
  }
}

const _boxW = 190.0;
const _boxH = 64.0;
const _gapX = 36.0;
const _slotH = 84.0;
const _headerH = 32.0;

class _Bracket extends StatelessWidget {
  const _Bracket({required this.data, required this.names, required this.seeds});

  final BracketData data;
  final Map<String, String> names;
  final Map<String, int> seeds;

  @override
  Widget build(BuildContext context) {
    final first = data.columns.first.length;
    final height = _headerH + first * _slotH;
    final cols = data.columns.length;
    final champion = data.champion;
    // Cada cruce de la ronda k ocupa 2^k huecos de la primera, centrado.
    double top(int k, int i) {
      final span = _slotH * (1 << k);
      return _headerH + span * i + (span - _boxH) / 2;
    }

    double left(int k) => k * (_boxW + _gapX);
    final width = left(cols) + _boxW + 8;
    final finalTop = top(cols - 1, 0);
    return SizedBox(
      width: width,
      height: math.max(height, finalTop + _boxH + (data.thirdPlace != null ? 140 : 40)),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _Lines(columns: data.columns.map((c) => c.length).toList(), top: top, left: left, color: AppColors.outline),
            ),
          ),
          for (var k = 0; k < cols; k++) ...[
            Positioned(
              left: left(k),
              top: 0,
              width: _boxW,
              child: Text(data.labels[k].toUpperCase(),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: AppColors.neon)),
            ),
            for (var i = 0; i < data.columns[k].length; i++)
              Positioned(
                left: left(k),
                top: top(k, i),
                width: _boxW,
                height: _boxH,
                child: _MatchBox(
                  match: data.columns[k][i],
                  names: names,
                  seeds: seeds,
                  // Ronda aún sin generar: los ganadores que ya se conocen.
                  expected: data.columns[k][i] == null && k > 0 ? data.expected(k, i) : null,
                ),
              ),
          ],
          // Campeón.
          Positioned(
            left: left(cols),
            top: finalTop,
            width: _boxW,
            height: _boxH,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: champion != null ? const Color(0xFFE9C46A) : AppColors.outline, width: 1.5),
              ),
              child: Row(
                children: [
                  Icon(Icons.emoji_events, color: champion == null ? AppColors.textSecondary : const Color(0xFFE9C46A)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(champion == null ? 'Campeón' : names[champion] ?? '?',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontWeight: FontWeight.w900,
                            color: champion == null ? AppColors.textSecondary : AppColors.textPrimary)),
                  ),
                ],
              ),
            ),
          ),
          if (data.thirdPlace != null) ...[
            Positioned(
              left: left(cols - 1),
              top: finalTop + _boxH + 40,
              width: _boxW,
              child: Text('3.ER PUESTO',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: AppColors.neon)),
            ),
            Positioned(
              left: left(cols - 1),
              top: finalTop + _boxH + 64,
              width: _boxW,
              height: _boxH,
              child: _MatchBox(match: data.thirdPlace, names: names, seeds: seeds),
            ),
          ],
        ],
      ),
    );
  }
}

class _MatchBox extends StatelessWidget {
  const _MatchBox({required this.match, required this.names, required this.seeds, this.expected});

  final Match? match;

  /// Cruce aún sin generar: jugadores que ya se sabe que llegan.
  final (String?, String?)? expected;
  final Map<String, String> names;
  final Map<String, int> seeds;

  @override
  Widget build(BuildContext context) {
    final m = match;
    final winner = m == null ? null : BracketData.winnerOf(m);
    Widget line(String? id, int? games) {
      final won = id != null && id == winner;
      final lost = winner != null && id != winner;
      final seed = id == null ? null : seeds[id];
      return Expanded(
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(seed == null ? '' : '$seed',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            Expanded(
              child: Text(id == null ? 'Por definir' : names[id] ?? '?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: won ? FontWeight.w900 : FontWeight.w600,
                    color: id == null || lost ? AppColors.textSecondary : (won ? AppColors.neon : AppColors.textPrimary),
                  )),
            ),
            if (games != null)
              Text('$games',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: won ? AppColors.neon : AppColors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: winner != null ? AppColors.neon.withValues(alpha: 0.6) : AppColors.outline),
      ),
      child: Column(
        children: [
          line(m?.player1Id ?? expected?.$1, m?.result.isReported == true ? m?.games1 : null),
          Divider(height: 1, color: AppColors.outline),
          line(m?.player2Id ?? expected?.$2, m?.result.isReported == true ? m?.games2 : null),
        ],
      ),
    );
  }
}

/// Líneas que unen cada par de cruces con el de la ronda siguiente.
class _Lines extends CustomPainter {
  _Lines({required this.columns, required this.top, required this.left, required this.color});

  final List<int> columns;
  final double Function(int k, int i) top;
  final double Function(int k) left;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (var k = 0; k < columns.length; k++) {
      for (var i = 0; i < columns[k]; i++) {
        final y = top(k, i) + _boxH / 2;
        final x = left(k) + _boxW;
        final midX = x + _gapX / 2;
        // Hacia el cruce siguiente (o hacia el campeón).
        final ny = k + 1 < columns.length ? top(k + 1, i ~/ 2) + _boxH / 2 : y;
        final path = Path()
          ..moveTo(x, y)
          ..lineTo(midX, y)
          ..lineTo(midX, ny)
          ..lineTo(x + _gapX, ny);
        canvas.drawPath(path, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Lines old) => old.columns != columns || old.color != color;
}
