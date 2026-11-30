import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../app/widgets/neon_table.dart';
import '../../../core/db/database_provider.dart';
import '../domain/ranking_row.dart';
import '../domain/ranking_score.dart';
import 'ranking_table.dart';

/// Participaciones de un jugador en torneos terminados: de una temporada o,
/// con temporada null, de todas (ranking global).
final rankingEntriesProvider =
    FutureProvider.autoDispose.family<List<RankingEntry>, (String, String?)>((ref, key) {
  final (playerId, seasonId) = key;
  // Se vuelve a pedir cuando cambia el ranking (resultados, torneos).
  return ref.watch(rankingDaoProvider).rankingEntries(seasonId: seasonId, playerId: playerId);
});

/// Desglose de [row]: sus puntos, el desempate (Tops, winrate ajustado y
/// torneos), sus torneos (puntos, puesto, V-D-E) y cómo evolucionan su
/// winrate ajustado y su conversión.
/// [seasonId] null = ranking global. [total] = jugadores de la clasificación.
Future<void> showRankingDetail(BuildContext context, RankingRow row, {String? seasonId, required int total}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // Por encima de la barra de abajo.
      useRootNavigator: true,
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.92,
        child: _RankingDetail(row: row, seasonId: seasonId, total: total),
      ),
    );

class _RankingDetail extends ConsumerWidget {
  const _RankingDetail({required this.row, required this.seasonId, required this.total});

  final RankingRow row;
  final String? seasonId;
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = row.score!;
    final entries = ref.watch(rankingEntriesProvider((row.playerId, seasonId)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        // Cabecera: puesto, nombre, puntos y desempate.
        Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: AppColors.forest,
              foregroundColor: AppColors.neon,
              child: Text(row.nickname.isEmpty ? '?' : row.nickname.characters.first.toUpperCase(),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.nickname,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                  Text('${row.rank}º de $total · ${seasonId == null ? 'ranking global' : 'esta temporada'}',
                      style: TextStyle(color: AppColors.textSecondary)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${row.points}',
                    style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: AppColors.neon,
                        shadows: AppColors.textGlow(blur: 10))),
                Text('PUNTOS · desemp. ${fmt2(s.total)}',
                    style: TextStyle(fontSize: 11, letterSpacing: 1, color: AppColors.textSecondary)),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Chip('${row.titles}', row.titles == 1 ? 'campeonato' : 'campeonatos'),
            _Chip('${row.tops}', row.tops == 1 ? 'Top Cut' : 'Top Cuts'),
            _Chip('${row.tournaments}', row.tournaments == 1 ? 'torneo' : 'torneos'),
            _Chip('${row.wins}-${row.losses}-${row.draws}', 'V-D-E'),
            _Chip(row.bestText, 'mejor puesto'),
          ],
        ),
        const SectionLabel('Desempate (a igualdad de puntos)'),
        ScoreBreakdown(s: s),
        AsyncView(
          value: entries,
          builder: (list) => _History(row: row, entries: list, global: seasonId == null),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            context.push('/jugadores/${row.playerId}');
          },
          icon: const Icon(Icons.person_outline),
          label: const Text('Ver ficha del jugador'),
        ),
      ],
    );
  }
}

/// El desempate de un jugador o de un mazo: sus tres componentes (Tops,
/// winrate ajustado y torneos), con su peso, lo que aporta cada uno y la
/// cuenta completa.
class ScoreBreakdown extends StatelessWidget {
  const ScoreBreakdown({
    super.key,
    required this.s,
    this.tournamentsWord = ('torneo', 'torneos'),
    this.who = 'de la clasificación',
  });

  final RankingComponents s;

  /// Singular y plural de lo que cuenta (torneos o inscripciones).
  final (String, String) tournamentsWord;

  /// "de la clasificación" / "de la tier list": con quién se compara.
  final String who;

  @override
  Widget build(BuildContext context) {
    String n(int v, (String, String) w) => '$v ${v == 1 ? w.$1 : w.$2}';
    final m = s.max;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Component(
          label: 'Tops',
          weight: RankingScore.wTops,
          value: s.topsScore,
          detail: '${n(s.tops, ('vez', 'veces'))} en el Top Cut · el máximo $who (${m.tops}) vale 100',
        ),
        _Component(
          label: 'Winrate ajustado',
          weight: RankingScore.wWinrate,
          value: s.winrateScore,
          detail: s.winrate == null
              ? 'Sin partidas: 50 % · el mejor $who (${pct(m.winrate, decimals: 1)}) vale 100'
              : 'Real ${pct(s.winrate, decimals: 1)} en ${n(s.games, ('partida', 'partidas'))} → ajustado '
                  '${pct(s.adjustedWinrate, decimals: 1)} (se suman 20 partidas al 50 %: con pocas partidas '
                  'cuenta menos) · el mejor $who (${pct(m.winrate, decimals: 1)}) vale 100',
        ),
        _Component(
          label: tournamentsWord.$2[0].toUpperCase() + tournamentsWord.$2.substring(1),
          weight: RankingScore.wTournaments,
          value: s.tournamentsScore,
          detail: '${n(s.tournaments, tournamentsWord)} · el máximo $who (${m.tournaments}) vale 100',
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Desempate = ${fmt2(s.topsScore)} × 0,40 + ${fmt2(s.winrateScore)} × 0,35 + '
            '${fmt2(s.tournamentsScore)} × 0,25 = ${fmt2(s.total)}',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.outline, width: 0.8),
        ),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w900)),
          TextSpan(text: ' $label', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ])),
      );
}

/// Un componente: su valor de 0 a 100, su peso y lo que aporta.
class _Component extends StatelessWidget {
  const _Component({required this.label, required this.weight, required this.value, required this.detail});

  final String label;
  final double weight;
  final double value;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return NeonCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
              Text('${fmt2(value)} × ${(weight * 100).round()} % = ',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              Text(fmt2(value * weight), style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (value / 100).clamp(0, 1).toDouble(),
              minHeight: 6,
              color: AppColors.neon,
              backgroundColor: AppColors.surfaceHighest,
            ),
          ),
          const SizedBox(height: 6),
          Text(detail, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      ),
    );
  }
}

/// Torneo a torneo: puesto, puntos, V-D-E y cómo quedan su winrate y su
/// conversión ajustados después de cada uno (y su gráfica).
class _History extends StatelessWidget {
  const _History({required this.row, required this.entries, required this.global});

  final RankingRow row;
  final List<RankingEntry> entries;
  final bool global;

  @override
  Widget build(BuildContext context) {
    final acc = RankingAcc(row.playerId, row.nickname);
    final steps = <(RankingEntry, double, double?)>[];
    for (final e in entries) {
      acc.addEntry(e);
      final r = acc.toRow();
      steps.add((
        e,
        RankingScore.adjustedWinrate(r.wins, r.draws, r.played),
        r.tcTournaments == 0 ? null : RankingScore.conversion(r.topCuts, r.tcTournaments),
      ));
    }
    // Lo que no sale de torneos de la app (temporadas importadas, en el global).
    final importedPoints = row.points - acc.points;
    final importedTournaments = row.tournaments - acc.tournaments;
    String d(DateTime t) => '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}/${t.year % 100}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (steps.length >= 2) ...[
          const SectionLabel('Evolución'),
          SizedBox(height: 150, child: _EvolutionChart(steps: [for (final s in steps) (s.$2, s.$3)])),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Legend(color: AppColors.neon, label: 'Winrate ajustado'),
                const SizedBox(width: 16),
                _Legend(color: AppColors.draw, label: 'Conversión a Top Cut'),
              ],
            ),
          ),
        ],
        SectionLabel(steps.isEmpty ? 'Torneos' : 'Torneos (${steps.length})'),
        if (steps.isEmpty)
          Text('Sin torneos de la app.', style: TextStyle(color: AppColors.textSecondary))
        else
          NeonTable(
            // Las columnas fijas, del color de la hoja.
            background: Theme.of(context).bottomSheetTheme.backgroundColor ?? AppColors.surface,
            columns: const [
              NeonColumn('Fecha', width: 70, align: TextAlign.start),
              NeonColumn('Torneo', width: 130, align: TextAlign.start, flex: true),
              NeonColumn('Puesto', width: 62),
              NeonColumn('Pts', width: 46),
              NeonColumn('V-D-E', width: 62),
              NeonColumn('WR aj.', width: 60),
              NeonColumn('Conv.', width: 60),
            ],
            rows: [
              for (final (e, wr, tc) in steps.reversed)
                NeonTableRow(
                  accent: e.position == 1 && e.madeTopCut ? AppColors.neon : null,
                  cells: [
                    Text(d(e.date), style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    Text(e.tournamentName, overflow: TextOverflow.ellipsis),
                    Text(
                      '${e.position}º${e.madeTopCut ? ' · Top' : ''}',
                      style: TextStyle(
                          fontWeight: e.madeTopCut ? FontWeight.w900 : FontWeight.w500,
                          color: e.madeTopCut ? AppColors.neon : null),
                    ),
                    Text('${e.points}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('${e.wins}-${e.losses}-${e.draws}'),
                    Text(pct(wr, decimals: 1)),
                    Text(tc == null ? '—' : pct(tc, decimals: 1)),
                  ],
                ),
            ],
          ),
        if (global && importedPoints + importedTournaments > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Además, de las temporadas importadas (T1–T3 2026, sin torneos): $importedPoints pts en '
              '$importedTournaments torneos. Cuentan para los puntos, el winrate, los torneos y la mejor '
              'posición (y 1 Top si su mejor puesto fue un Top), no para la conversión a Top Cut.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'WR aj. y Conv.: cómo quedaban después de cada torneo. Los torneos sin Top Cut (menos de 6 '
            'jugadores) no cuentan para la conversión.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 14, height: 3, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      );
}

/// Dos líneas de 0 a 100 %: winrate ajustado y conversión tras cada torneo.
class _EvolutionChart extends StatelessWidget {
  const _EvolutionChart({required this.steps});

  final List<(double, double?)> steps;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _EvolutionPainter(steps, AppColors.neon, AppColors.draw, AppColors.outlineVariant,
            AppColors.textSecondary),
        size: Size.infinite,
      );
}

class _EvolutionPainter extends CustomPainter {
  _EvolutionPainter(this.steps, this.wrColor, this.tcColor, this.grid, this.text);

  final List<(double, double?)> steps;
  final Color wrColor, tcColor, grid, text;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 30.0, bottom = 6.0, top = 6.0;
    final w = size.width - left - 6, h = size.height - top - bottom;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final v in [0, 50, 100]) {
      final y = top + h * (1 - v / 100);
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(text: '$v%', style: TextStyle(fontSize: 10, color: text)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    Offset at(int i, double v) => Offset(
          left + (steps.length == 1 ? w / 2 : w * i / (steps.length - 1)),
          top + h * (1 - v.clamp(0, 100) / 100),
        );
    void line(double? Function((double, double?)) pick, Color color) {
      final path = Path();
      var started = false;
      final dot = Paint()..color = color;
      for (var i = 0; i < steps.length; i++) {
        final v = pick(steps[i]);
        if (v == null) continue;
        final p = at(i, v);
        started ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        started = true;
        canvas.drawCircle(p, 3, dot);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    line((s) => s.$2, tcColor);
    line((s) => s.$1, wrColor);
  }

  @override
  bool shouldRepaint(_EvolutionPainter old) => old.steps != steps;
}
