import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/neon_table.dart';
import '../../../app/widgets/table_export.dart';
import '../domain/deck_stats.dart';
import '../domain/tier_style.dart';
import '../../ranking/presentation/ranking_table.dart' show fmt2, pct;
import 'deck_image.dart';

Color tierColor(DeckTier t) => switch (t) {
      DeckTier.s => AppColors.neon,
      DeckTier.a => AppColors.leaf,
      DeckTier.b => AppColors.draw,
      DeckTier.c => AppColors.textSecondary,
      DeckTier.rogue => AppColors.textDisabled,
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
    NeonColumn('Pts', width: 52),
    NeonColumn('Desemp.', width: 70),
    NeonColumn('Tops', width: 44),
    NeonColumn('WR aj.', width: 60),
    NeonColumn('Uso', width: 42),
    NeonColumn('Pres.', width: 52),
    NeonColumn('Jug.', width: 42),
    NeonColumn('PJ', width: 38),
    NeonColumn('V', width: 34),
    NeonColumn('D', width: 34),
    NeonColumn('E', width: 34),
    NeonColumn('WR%', width: 52),
    NeonColumn('Conv.', width: 54),
    NeonColumn('Tít.', width: 40),
    NeonColumn('Mejor', width: 50),
  ];

  /// Columnas para imagen (la tier list ya no exporta la tabla, se mantiene
  /// por si se vuelve a usar).
  static const exportColumns = [
    NeonColumn('#', width: 30, align: TextAlign.start),
    NeonColumn('Tier', width: 44),
    NeonColumn('Mazo', width: 110, align: TextAlign.start, flex: true),
    NeonColumn('Pts', width: 48),
    NeonColumn('Desemp', width: 62),
    NeonColumn('Tops', width: 46),
    NeonColumn('WRaj', width: 52),
    NeonColumn('Uso', width: 42),
    NeonColumn('Pres', width: 50),
    NeonColumn('PJ', width: 40),
    NeonColumn('WR%', width: 54),
    NeonColumn('Conv', width: 52),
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
              Text('${d.points}', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
              Text(d.breakdown == null ? '—' : fmt2(d.breakdown!.total),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${d.topCuts}'),
              Text(pct(d.adjustedWinrate, decimals: 1)),
              Text('${d.entries}'),
              Text(_pct(d.presence)),
              if (!forExport) Text('${d.pilots.length}'),
              Text('${d.played}'),
              if (!forExport) ...[
                Text('${d.wins}', style: TextStyle(color: AppColors.win)),
                Text('${d.losses}', style: TextStyle(color: AppColors.loss)),
                Text('${d.draws}', style: TextStyle(color: AppColors.draw)),
              ],
              Text(d.played == 0 ? '—' : '${(d.winrate * 100).toStringAsFixed(0)}%'),
              Text(d.tcEntries == 0 ? '—' : _pct(d.conversion)),
              Text('${d.titles}',
                  style: TextStyle(
                      fontWeight: d.titles > 0 ? FontWeight.w900 : null,
                      color: d.titles > 0 ? AppColors.neon : null)),
              Text(d.bestPosition == null ? '—' : '${d.bestPosition}º'),
            ],
          ),
      ],
    );
  }
}

String _pct(double v) => '${(v * 100).round()}%';

const deckLegend = 'Orden: Pts = puntos de ranking ganados con el mazo y, a igualdad, Desemp. = Tops 40 % + '
    'winrate ajustado 35 % + inscripciones 25 % (cada uno respecto al mejor mazo), como el ranking de jugadores · '
    'Tier por puntos respecto al mejor mazo · Tops = entradas al Top Cut · WR aj. = winrate sin espejos ajustado '
    'a las partidas jugadas · Uso = inscripciones · Pres = % de inscripciones con el mazo · Jug = jugadores '
    'distintos · PJ/V/D/E partidas sin espejos · Conv = Tops ÷ inscripciones en torneos con Top Cut · '
    'Tít = torneos ganados';
