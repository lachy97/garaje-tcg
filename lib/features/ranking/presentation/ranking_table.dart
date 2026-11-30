import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/neon_table.dart';
import '../../../app/widgets/table_export.dart';
import '../domain/ranking_row.dart';

/// Colores por puesto: degradado del acento del tema, del más intenso (1º)
/// al más apagado; del 5º al 8º un mismo tono. Del 9º en adelante, sin color
/// propio. (En Neón, los verdes de siempre.)
Color? rankingColor(int rank) {
  if (rank < 1 || rank > 8) return null;
  if (AppColors.current.glows) {
    return AppColors.isDark
        ? switch (rank) {
            1 => const Color(0xFFD1FFAD),
            2 => const Color(0xFFA8F56E),
            3 => const Color(0xFF7FD957),
            4 => const Color(0xFF4FC08D),
            _ => const Color(0xFF3E9A63),
          }
        : switch (rank) {
            1 => const Color(0xFF1B5410),
            2 => const Color(0xFF2E7D1F),
            3 => const Color(0xFF3B8A47),
            4 => const Color(0xFF2F7D5B),
            _ => const Color(0xFF4C8E66),
          };
  }
  // Del acento hacia el texto secundario.
  final t = switch (rank) { 1 => 0.0, 2 => 0.15, 3 => 0.3, 4 => 0.45, _ => 0.6 };
  final top = AppColors.isDark ? Color.lerp(AppColors.neon, Colors.white, 0.25)! : AppColors.neon;
  return Color.lerp(top, AppColors.textSecondary, t);
}

/// "72,15" (dos decimales, coma decimal).
String fmt2(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

/// "60 %" / "60,3 %".
String pct(double? v, {int decimals = 0}) => v == null ? '—' : '${v.toStringAsFixed(decimals).replaceAll('.', ',')}%';

/// Tabla del ranking de jugadores. La usan la pantalla y las imágenes
/// exportadas.
///
/// Desde T4 2026: puntos y, a igualdad, el **Desemp.** (Tops, WR ajustado y
/// torneos), más datos informativos. Los rankings importados (T1–T3
/// 2026, sin torneos) siguen con las columnas de siempre.
class RankingTable extends StatelessWidget {
  const RankingTable({super.key, required this.rows, this.fixedWidth, this.forExport = false, this.meId, this.onTap});

  /// Jugador de este teléfono: su fila se marca en otro color.
  final String? meId;

  final List<RankingRow> rows;

  /// Ancho fijo (exportación). En pantalla es null y la tabla se adapta/desplaza.
  final double? fixedWidth;

  /// Letra más grande y colores más claros para la imagen.
  final bool forExport;

  /// Al tocar una fila (desglose del desempate). Por defecto, su ficha.
  final void Function(RankingRow row)? onTap;

  static const columns = [
    NeonColumn('#', width: 36, align: TextAlign.start),
    NeonColumn('Jugador', width: 130, align: TextAlign.start, flex: true),
    NeonColumn('Pts', width: 56),
    NeonColumn('Mazo', width: 130, align: TextAlign.start),
    NeonColumn('PJ', width: 38),
    NeonColumn('V', width: 34),
    NeonColumn('D', width: 34),
    NeonColumn('E', width: 34),
    NeonColumn('WR%', width: 56),
    NeonColumn('Torn.', width: 46),
    NeonColumn('Mejor', width: 50),
  ];

  /// Columnas de la imagen: más anchas para letra grande (720 + 24 + 4 ≤ 750).
  static const exportColumns = [
    NeonColumn('#', width: 40, align: TextAlign.start),
    NeonColumn('Jugador', width: 140, align: TextAlign.start, flex: true),
    NeonColumn('Pts', width: 62),
    NeonColumn('Mazo', width: 146, align: TextAlign.start),
    NeonColumn('PJ', width: 42),
    NeonColumn('V', width: 38),
    NeonColumn('D', width: 38),
    NeonColumn('E', width: 38),
    NeonColumn('WR%', width: 62),
    NeonColumn('Torn', width: 52),
    NeonColumn('Mejor', width: 62),
  ];

  /// Con desempate: en pantalla, todos los datos (se desliza). Primero los
  /// puntos, el desempate y sus tres datos (Tops, WR ajustado, torneos).
  static const scoredColumns = [
    NeonColumn('#', width: 36, align: TextAlign.start),
    NeonColumn('Jugador', width: 150, align: TextAlign.start, flex: true),
    NeonColumn('Pts', width: 52),
    NeonColumn('Desemp.', width: 70),
    NeonColumn('Tops', width: 44),
    NeonColumn('WR aj.', width: 60),
    NeonColumn('Torn.', width: 46),
    NeonColumn('Mejor', width: 50),
    NeonColumn('PJ', width: 38),
    NeonColumn('V', width: 34),
    NeonColumn('D', width: 34),
    NeonColumn('E', width: 34),
    NeonColumn('WR%', width: 52),
    NeonColumn('Conv.', width: 54),
    NeonColumn('Mazo', width: 130, align: TextAlign.start),
  ];

  /// Con desempate, en la imagen (≤ 720 de columnas).
  static const scoredExportColumns = [
    NeonColumn('#', width: 40, align: TextAlign.start),
    NeonColumn('Jugador', width: 136, align: TextAlign.start, flex: true),
    NeonColumn('Pts', width: 60),
    NeonColumn('Desemp.', width: 78),
    NeonColumn('Tops', width: 50),
    NeonColumn('WR aj.', width: 66),
    NeonColumn('Torn', width: 50),
    NeonColumn('Mejor', width: 60),
    NeonColumn('PJ', width: 42),
    NeonColumn('WR%', width: 56),
    NeonColumn('Conv.', width: 60),
  ];

  @override
  Widget build(BuildContext context) {
    final scored = rows.any((r) => r.score != null);
    final secondary = forExport ? AppColors.textPrimary : AppColors.textSecondary;
    return NeonTable(
      fixedWidth: fixedWidth,
      columns: scored
          ? (forExport ? scoredExportColumns : scoredColumns)
          : (forExport ? exportColumns : columns),
      fontSize: forExport ? kExportFontSize : 14,
      rowPadding: forExport ? kExportRowPadding : 8,
      headerColor: forExport ? AppColors.neon : AppColors.textSecondary,
      rows: [
        for (final r in rows)
          NeonTableRow(
            accent: !forExport && r.playerId == meId ? AppColors.draw : rankingColor(r.rank),
            // Desglose del desempate (no en la imagen exportada).
            onTap: forExport
                ? null
                : onTap == null
                    ? () => context.push('/jugadores/${r.playerId}')
                    : () => onTap!(r),
            cells: scored ? _scoredCells(r, secondary) : _cells(context, r, secondary),
          ),
      ],
    );
  }

  Widget _rank(RankingRow r, Color secondary) => Text(
        '${r.rank}',
        style: TextStyle(
          fontWeight: FontWeight.w900,
          color: rankingColor(r.rank) ?? secondary,
          shadows: r.rank == 1 ? AppColors.textGlow(color: rankingColor(1)!, blur: 8) : null,
        ),
      );

  Widget _name(RankingRow r, {bool avatar = false}) {
    final name = Text(!forExport && r.playerId == meId ? '${r.nickname} (tú)' : r.nickname,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: r.rank <= 4 ? FontWeight.w800 : FontWeight.w700,
          color: rankingColor(r.rank),
        ));
    if (!avatar) return name;
    // Avatar con la inicial (las fotos no viajan entre teléfonos).
    final size = forExport ? 26.0 : 22.0;
    return Row(
      children: [
        Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.forest,
            border: Border.all(color: rankingColor(r.rank) ?? AppColors.outline, width: 1),
          ),
          child: Text(
            r.nickname.isEmpty ? '?' : r.nickname.characters.first.toUpperCase(),
            style: TextStyle(fontSize: size * 0.5, fontWeight: FontWeight.w900, color: AppColors.neon),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: name),
      ],
    );
  }

  List<Widget> _scoredCells(RankingRow r, Color secondary) {
    final s = r.score;
    final small = TextStyle(fontSize: forExport ? kExportFontSize - 2 : 12, color: secondary);
    return [
      _rank(r, secondary),
      _name(r, avatar: true),
      Text('${r.points}', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
      Text(s == null ? '—' : fmt2(s.total), style: const TextStyle(fontWeight: FontWeight.w700)),
      Text('${r.tops}'),
      Text(s == null ? '—' : pct(s.adjustedWinrate, decimals: 1)),
      Text('${r.tournaments}'),
      Text(r.bestText),
      Text('${r.played}'),
      if (!forExport) ...[
        Text('${r.wins}', style: TextStyle(color: AppColors.win)),
        Text('${r.losses}', style: TextStyle(color: AppColors.loss)),
        Text('${r.draws}', style: TextStyle(color: AppColors.draw)),
      ],
      Text(pct(r.winratePct)),
      Text(r.tcTournaments == 0 ? '—' : pct(r.conversionPct)),
      if (!forExport) Text(r.lastDeck ?? '—', overflow: TextOverflow.ellipsis, style: small),
    ];
  }

  List<Widget> _cells(BuildContext context, RankingRow r, Color secondary) => [
        _rank(r, secondary),
        _name(r),
        Text('${r.points}', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.neon)),
        Text(r.lastDeck ?? '—',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: forExport ? kExportFontSize - 2 : 12, color: secondary)),
        Text('${r.played}'),
        Text('${r.wins}', style: TextStyle(color: AppColors.win)),
        Text('${r.losses}', style: TextStyle(color: AppColors.loss)),
        Text('${r.draws}', style: TextStyle(color: AppColors.draw)),
        Text(r.played == 0 ? '—' : '${(r.winrate * 100).toStringAsFixed(0)}%'),
        Text('${r.tournaments}'),
        Text(r.bestText),
      ];
}
