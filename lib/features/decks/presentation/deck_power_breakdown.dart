import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../domain/deck_stats.dart';
import 'deck_tier_table.dart' show f1;

/// Desglose del Poder de un mazo: cada dato frente al mazo promedio de la
/// temporada, su peso y lo que aporta.
class DeckPowerBreakdown extends StatelessWidget {
  const DeckPowerBreakdown({super.key, required this.deck});

  final DeckSeasonStats deck;

  @override
  Widget build(BuildContext context) {
    final s = deck.breakdown!;
    String sign(double v) => '${v >= 0 ? '+' : '−'}${f1(v.abs())}';
    final parts = [
      (
        'Conversión',
        DeckStats.wConversion,
        f1(s.conversion),
        f1(s.mean.conversion),
        s.z.conversion,
        '${deck.topCuts} ${deck.topCuts == 1 ? 'Top Cut' : 'Top Cuts'} en ${deck.tcEntries} '
            '${deck.tcEntries == 1 ? 'inscripción' : 'inscripciones'} con Top Cut, frente a lo esperado '
            '(lo esperado vale 50 y el doble, 100)',
      ),
      (
        'Winrate ajustado',
        DeckStats.wWinrate,
        '${f1(s.winrate)} %',
        '${f1(s.mean.winrate)} %',
        s.z.winrate,
        '${deck.wins}-${deck.losses}-${deck.draws} sin espejos; se suman 20 partidas al 50 %',
      ),
      (
        'Rendimiento',
        DeckStats.wPerformance,
        f1(s.performance),
        f1(s.mean.performance),
        s.z.performance,
        'Puntos de sus pilotos frente a los del campeón de cada torneo (la media vale 50)',
      ),
      (
        'Impacto',
        DeckStats.wImpact,
        '${f1(s.impactPct)} %',
        null,
        s.z.impact,
        'Parte de todos los Top Cut de la temporada que se llevó',
      ),
    ];
    final sum = parts.fold<double>(0, (a, p) => a + p.$2 * p.$5);
    final noPool = s.compared == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, w, value, mean, z, detail) in parts)
          NeonCard(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('$label · ${(w * 100).round()} %',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    Text(value, style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
                    if (mean != null && !noPool)
                      Text('  (promedio $mean)', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
                const SizedBox(height: 6),
                _ZBar(z: z),
                const SizedBox(height: 6),
                Text('$detail · ${sign(z)} frente al promedio · aporta ${sign(w * z)}',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            noPool
                ? 'Aún no hay mazos con ${DeckStats.minEntries} o más inscripciones para comparar: el Poder vale 50 '
                    'hasta que los haya.'
                : 'Suma con los pesos: ${sign(sum)} → Poder ${f1(s.power)} (50 = mazo promedio de la temporada; '
                    'cada 10 = un escalón). Tiers: S ≥ 58 · A ≥ 54 · B ≥ 50 · C ≥ 45 · D el resto.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Barra centrada en el promedio: a la derecha, mejor; a la izquierda, peor
/// (hasta ±2,5 desviaciones).
class _ZBar extends StatelessWidget {
  const _ZBar({required this.z});

  final double z;

  @override
  Widget build(BuildContext context) {
    final f = (z / 2.5).clamp(-1.0, 1.0);
    final color = z >= 0 ? AppColors.win : AppColors.loss;
    return SizedBox(
      height: 6,
      child: LayoutBuilder(
        builder: (context, c) {
          final half = c.maxWidth / 2;
          final w = half * f.abs();
          return Stack(
            children: [
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceHighest,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Positioned(
                left: f >= 0 ? half : half - w,
                width: w,
                top: 0,
                bottom: 0,
                child: Container(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                ),
              ),
              Positioned(left: half - 0.5, width: 1, top: -2, bottom: -2, child: Container(color: AppColors.textSecondary)),
            ],
          );
        },
      ),
    );
  }
}
