import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/common.dart';
import '../../../app/widgets/home_actions.dart';
import '../../../app/widgets/sync_widgets.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../../core/utils/season_utils.dart';
import '../../ranking/presentation/ranking_export.dart';
import '../../ranking/presentation/ranking_page.dart';
import '../../ranking/presentation/season_picker.dart';
import '../domain/deck_stats.dart';
import 'deck_picker.dart' show sortDecks;
import '../domain/tier_style.dart';
import 'deck_matrix.dart';
import '../../../core/auth/auth_providers.dart';
import 'deck_tier_table.dart';
import 'tier_board.dart';
import '../../../app/widgets/app_tab_bar.dart';

/// Todos los mazos registrados (inscripción, rondas, gestión).
/// Ordenados como en edisonformat.net (competitivos, rogue, casual) y luego
/// los añadidos a mano.
final decksProvider = StreamProvider.autoDispose<List<Deck>>((ref) {
  return ref.watch(decksDaoProvider).watchAll().map(sortDecks);
});

final seasonDecksProvider =
    StreamProvider.autoDispose.family<List<DeckSeasonStats>, String>((ref, seasonId) {
  return ref.watch(rankingDaoProvider).watchSeasonDecks(seasonId);
});

/// Datos: Ranking, Tier list (imágenes), Mazos (tabla) y Enfrentamientos en
/// una sola pestaña, con un único selector de temporada arriba.
/// Compartir, gestionar mazos y cerrar la temporada: botón de ajustes.
class DecksPage extends ConsumerStatefulWidget {
  const DecksPage({super.key});

  @override
  ConsumerState<DecksPage> createState() => _DecksPageState();
}

class _DecksPageState extends ConsumerState<DecksPage> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 4, vsync: this)..addListener(() => setState(() {}));
  String? _seasonId;

  /// Histórico: todas las temporadas juntas.
  bool _all = false;
  bool _exporting = false;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _openDeck(String scopeId, DeckSeasonStats d) =>
      context.push('/mazos/ficha/${d.deckId}?t=$scopeId');

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _exporting = true);
    try {
      await action();
    } catch (e) {
      if (mounted) showMessage(context, 'No se pudo compartir: $e', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _shareTier(Season season, List<DeckSeasonStats> decks) => _run(() => exportDeckTierImages(
        context,
        label: _all ? 'Global' : 'Temporada ${seasonLabel(season.year, season.quarter)}',
        fileTag: _all ? 'global' : '${season.year}_T${season.quarter}',
        decks: decks,
        styles: ref.read(tierStylesProvider),
      ));

  @override
  Widget build(BuildContext context) {
    final seasons = ref.watch(seasonListProvider);
    final list = seasons.value;
    final current = list == null || list.isEmpty ? null : pickSeason(list, _seasonId);
    final scopeId = _all ? kAllSeasons : current?.id;
    final decks = scopeId == null ? null : ref.watch(seasonDecksProvider(scopeId)).value;
    final rows = current == null
        ? null
        : _all
            ? ref.watch(globalRankingProvider).value
            : ref.watch(seasonRankingProvider(current.id)).value;
    final perms = ref.watch(permissionsProvider);
    final tab = _tabs.index;

    // Compartir: solo en Ranking y Tier list. Gestionar mazos y cerrar la
    // temporada están en Ajustes (organización).
    final canShareRanking = tab == 0 && current != null && rows != null && rows.isNotEmpty;
    final canShareTier = tab == 1 && current != null && decks != null && decks.isNotEmpty;

    return Scaffold(
      // Compartir a la izquierda y los botones fijos a la derecha, con el
      // mismo ancho: "DATOS" queda centrado.
      appBar: homeAppBar(
        ref,
        title: const Text('DATOS'),
        left: [
            if (_exporting)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (canShareRanking || canShareTier)
              IconButton(
                tooltip: tab == 0 ? 'Compartir ranking' : 'Compartir tier list',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => tab == 0
                    ? _run(() => exportRankingImage(context, season: _all ? null : current, rows: rows!))
                    : _shareTier(current, decks!),
              ),
        ],
        bottom: AppTabBar(controller: _tabs, tabs: const [
          AppTab(Icons.leaderboard_outlined, 'Ranking'),
          AppTab(Icons.grid_view_outlined, 'Tier list'),
          AppTab(Icons.table_chart_outlined, 'Mazos'),
          AppTab(Icons.compare_arrows, 'Enfrentamientos'),
        ]),
      ),
      body: AsyncView(
        value: seasons,
        builder: (all) {
          final season = pickSeason(all, _seasonId);
          final scope = _all ? kAllSeasons : season.id;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Un solo selector de temporada para las tres pestañas.
              SeasonPicker(
                seasons: all,
                selected: season,
                allowAll: true,
                allSelected: _all,
                onChanged: (v) => setState(() {
                  _all = v == null;
                  if (v != null) _seasonId = v.id;
                }),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    // 1) Ranking de la temporada o global (histórico).
                    _all
                        ? const RankingView(key: ValueKey('global'), season: null)
                        : RankingView(key: ValueKey(season.id), season: season),
                    // 2) Tier list (imágenes de los mazos).
                    _TierTab(
                      scope: scope,
                      closed: !_all && season.status == SeasonStatus.closed,
                      canEditTiers: perms.canCreateTournaments,
                      onTapDeck: (d) => _openDeck(scope, d),
                    ),
                    // 3) Tabla de mazos.
                    _TierTab(
                      scope: scope,
                      closed: !_all && season.status == SeasonStatus.closed,
                      canEditTiers: perms.canCreateTournaments,
                      onTapDeck: (d) => _openDeck(scope, d),
                      table: true,
                    ),
                    // 4) Matriz de enfrentamientos.
                    _MatrixTab(scope: scope, onTapDeck: (d) => _openDeck(scope, d)),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

const _noDecks = EmptyState(
  icon: Icons.style_outlined,
  title: 'Sin datos de mazos',
  subtitle: 'La tabla se llena al finalizar torneos en los que los jugadores tengan mazo asignado.',
);

class _TierTab extends ConsumerWidget {
  const _TierTab({
    required this.scope,
    required this.closed,
    required this.canEditTiers,
    required this.onTapDeck,
    this.table = false,
  });

  /// true: la tabla de mazos; false: la tier list con las imágenes.
  final bool table;
  final String scope;
  final bool closed;
  final bool canEditTiers;
  final ValueChanged<DeckSeasonStats> onTapDeck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(seasonDecksProvider(scope)),
      builder: (decks) => SyncRefresh(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (closed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline, size: 16, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('Temporada cerrada · tier list definitiva',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ),
                  ],
                ),
              ),
            if (decks.isEmpty)
              const Padding(padding: EdgeInsets.only(top: 48), child: _noDecks)
            else if (!table) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TierBoardView(decks: decks, onTapDeck: onTapDeck),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  canEditTiers
                      ? 'Toca un mazo para ver sus estadísticas, o el cuadro de color de un tier para cambiar su texto o su color.'
                      : 'Toca un mazo para ver sus estadísticas.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: Text(
                  'Tiers por el Poder: S ≥ 58 · A ≥ 54 · B ≥ 50 · C ≥ 45 · D el resto · F: 3 o más inscripciones sin Top Cut · '
                  'Pocos datos: menos de 3 inscripciones. El detalle de cada mazo, en la pestaña Mazos.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ] else ...[
              DeckTierTable(decks: decks, onTapDeck: onTapDeck),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(
                  '$deckLegend.\n\n'
                  'Los torneos sin Top Cut (menos de 6 jugadores) no cuentan para la conversión.\n'
                  'Tiers por el Poder: S ≥ 58 · A ≥ 54 · B ≥ 50 · C ≥ 45 · D el resto. F = 3 o más '
                  'inscripciones y ningún Top Cut. Pocos datos = menos de 3 inscripciones.\n'
                  'Solo cuentan torneos terminados. Desliza la tabla para ver todas las columnas; '
                  'toca un mazo (en la tabla o en la tier list) para ver sus estadísticas y el desglose de su Poder.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MatrixTab extends ConsumerWidget {
  const _MatrixTab({required this.scope, required this.onTapDeck});

  final String scope;
  final ValueChanged<DeckSeasonStats> onTapDeck;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncView(
      value: ref.watch(seasonDecksProvider(scope)),
      // La matriz ocupa toda la pestaña para fijar su fila y columna de cabecera.
      builder: (decks) => decks.isEmpty
          ? _noDecks
          : DeckMatrixView(seasonId: scope, decks: decks, onTapDeck: onTapDeck),
    );
  }
}
