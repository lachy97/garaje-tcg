import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/neon_table.dart';
import '../../../app/widgets/table_export.dart';
import '../domain/deck_stats.dart';
import '../domain/tier_style.dart';
import '../../ranking/presentation/ranking_table.dart' show pct;
import 'deck_image.dart';

Color tierColor(DeckTier t) => switch (t) {
      DeckTier.s => AppColors.neon,
      DeckTier.a => AppColors.leaf,
      DeckTier.b => AppColors.draw,
      DeckTier.c => AppColors.textSecondary,
      DeckTier.d => AppColors.textSecondary,
      DeckTier.rogue => AppColors.textDisabled,
      DeckTier.few => AppColors.textDisabled,
    };

/// Cuadrado con la etiqueta del tier (texto y color editables; si el texto
/// es largo se muestra la letra).
class TierBadge extends ConsumerWidget {
  const TierBadge(this.tier, {super.key, this.size = 26});

  final DeckTier tier;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = tierStyleOf(ref.watch(tierStylesProvider), tier);
    final text = style.label.trim().isNotEmpty && style.label.trim().length <= 3
        ? style.label.trim()
        : tier.label;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: style.color,
        borderRadius: BorderRadius.circular(size * 0.22),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            text,
            style: TextStyle(
              fontSize: size * 0.62,
              fontWeight: FontWeight.w900,
              color: style.textColor,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

/// Tabla de mazos de la temporada (pantalla e imágenes exportadas).
class DeckTierTable extends StatelessWidget {
  const DeckTierTable({
    super.key,
    required this.decks,
    this.fixedWidth,
    this.forExport = false,
    this.onTapDeck,
  });

  final List<DeckSeasonStats> decks;

  /// Al tocar un mazo (abre su ficha). Solo en pantalla.
  final void Function(DeckSeasonStats deck)? onTapDeck;
  final double? fixedWidth;
  final bool forExport;

  static const columns = [
    NeonColumn('#', width: 32, align: TextAlign.start),
    NeonColumn('Tier', width: 44),
    NeonColumn('Mazo', width: 140, align: TextAlign.start, flex: true),
    NeonColumn('Poder', width: 58),
    NeonColumn('Conv.', width: 52),
    NeonColumn('WR aj.', width: 56),
    NeonColumn('Rend.', width: 52),
    NeonColumn('Imp.', width: 52),
    NeonColumn('Tops', width: 44),
    NeonColumn('Uso', width: 42),
    NeonColumn('Pres.', width: 52),
    NeonColumn('Jug.', width: 42),
    NeonColumn('PJ', width: 38),
    NeonColumn('V', width: 34),
    NeonColumn('D', width: 34),
    NeonColumn('E', width: 34),
    NeonColumn('WR%', width: 52),
    NeonColumn('Tít.', width: 40),
    NeonColumn('Mejor', width: 50),
    NeonColumn('Pts', width: 48),
  ];

  /// Columnas para imagen (≤ 720).
  static const exportColumns = [
    NeonColumn('#', width: 30, align: TextAlign.start),
    NeonColumn('Tier', width: 44),
    NeonColumn('Mazo', width: 110, align: TextAlign.start, flex: true),
    NeonColumn('Poder', width: 58),
    NeonColumn('Conv', width: 50),
    NeonColumn('WRaj', width: 52),
    NeonColumn('Rend', width: 50),
    NeonColumn('Imp', width: 50),
    NeonColumn('Tops', width: 46),
    NeonColumn('Uso', width: 42),
    NeonColumn('PJ', width: 40),
    NeonColumn('WR%', width: 54),
    NeonColumn('Tít', width: 36),
    NeonColumn('Mejor', width: 52),
  ];

  @override
  Widget build(BuildContext context) {
    final secondary = forExport ? AppColors.textPrimary : AppColors.textSecondary;
    return NeonTable(
      fixedWidth: fixedWidth,
      columns: forExport ? exportColumns : columns,
      fontSize: forExport ? kExportFontSize : 14,
      rowPadding: forExport ? kExportRowPadding : 8,
      headerColor: forExport ? AppColors.neon : AppColors.textSecondary,
      rows: [
        for (final d in decks)
          NeonTableRow(
            highlight: d.tier == DeckTier.s,
            onTap: onTapDeck == null ? null : () => onTapDeck!(d),
            cells: [
              Text('${d.rank}',
                  style: TextStyle(fontWeight: FontWeight.w900, color: secondary)),
              TierBadge(d.tier, size: forExport ? 28 : 24),
              Row(
                children: [
                  DeckImage(path: d.imagePath, name: d.name, width: forExport ? 28 : 24),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(d.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: d.tier == DeckTier.s ? AppColors.neon : null,
                        )),
                  ),
                ],
              ),
              Text(d.breakdown == null ? '—' : f1(d.breakdown!.power),
                  style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
              Text(d.breakdown == null ? '—' : f1(d.breakdown!.conversion)),
              Text(d.breakdown == null ? '—' : f1(d.breakdown!.winrate)),
              Text(d.breakdown == null ? '—' : f1(d.breakdown!.performance)),
              Text(d.breakdown == null ? '—' : pct(d.breakdown!.impactPct, decimals: 1)),
              Text('${d.topCuts}'),
              Text('${d.entries}'),
              if (!forExport) Text(_pct(d.presence)),
              if (!forExport) Text('${d.pilots.length}'),
              Text('${d.played}'),
              if (!forExport) ...[
                Text('${d.wins}', style: TextStyle(color: AppColors.win)),
                Text('${d.losses}', style: TextStyle(color: AppColors.loss)),
                Text('${d.draws}', style: TextStyle(color: AppColors.draw)),
              ],
              Text(d.played == 0 ? '—' : '${(d.winrate * 100).toStringAsFixed(0)}%'),
              Text('${d.titles}',
                  style: TextStyle(
                      fontWeight: d.titles > 0 ? FontWeight.w900 : null,
                      color: d.titles > 0 ? AppColors.neon : null)),
              Text(d.bestPosition == null ? '—' : '${d.bestPosition}º'),
              if (!forExport) Text('${d.points}'),
            ],
          ),
      ],
    );
  }
}

String _pct(double v) => '${(v * 100).round()}%';

/// "63,7".
String f1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');

const deckLegend = 'Poder = Conversión 35 % + Winrate 30 % + Rendimiento 20 % + Impacto 15 %, cada uno comparado '
    'con el mazo promedio de la temporada (50 = promedio; cada 10 = un escalón) · Conv. = Top Cuts frente a lo '
    'esperado (esperado = 50, el doble = 100) · WR aj. = winrate sin espejos ajustado a las partidas · Rend. = '
    'puntos frente a los del campeón de cada torneo (media = 50) · Imp. = % de todos los Top Cut de la temporada · '
    'Uso = inscripciones · Pres. = % de inscripciones · Jug. = jugadores distintos · PJ/V/D/E sin espejos · '
    'Tít. = torneos ganados · Pts = puntos de ranking ganados con el mazo';
