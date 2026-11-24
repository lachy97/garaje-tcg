import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/theme.dart';
import '../../../../app/widgets/brand.dart';
import '../../../../app/widgets/common.dart';
import '../../../../app/widgets/neon_table.dart';
import '../../../../core/auth/auth_providers.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/play/play.dart';
import '../../application/tournament_service.dart';
import '../../domain/tournament_rules.dart';
import '../providers.dart';
import '../share_tournament.dart';

/// Clasificación Swiss (el resultado final con puntos está en Resumen → Puntos).
class StandingsTab extends ConsumerWidget {
  const StandingsTab({super.key, required this.tournament});

  final Tournament tournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registered = ref.watch(registeredProvider(tournament.id));
    return AsyncView(
      value: registered,
      builder: (players) {
        final names = {for (final r in players) r.player.id: r.player.nickname};
        // Mientras se juega, los mazos de los demás solo los ven
        // organizadores, jueces y el administrador (cada uno ve el suyo).
        final seeAll = tournamentDecksVisible(ref, tournament, players.map((r) => r.player.id));
        final me = ref.watch(permissionsProvider).playerId;
        final decks = {
          for (final r in players) r.player.id: seeAll || r.player.id == me ? r.deck?.name : null,
        };
        return ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            _SwissStandings(tournament: tournament, names: names, decks: decks),
          ],
        );
      },
    );
  }
}

/// ¿Ve esta cuenta el mazo de todos en [t]? Terminado, todos. Mientras se
/// juega: el administrador, los organizadores y los jueces del torneo (el
/// ayudante que lo juega, no). [entrants]: fichas inscritas.
bool tournamentDecksVisible(WidgetRef ref, Tournament t, Iterable<String> entrants) {
  final perms = ref.watch(permissionsProvider);
  final judging = ref.watch(judgingProvider).value?.contains(t.id) ?? false;
  final me = perms.playerId;
  return perms.canSeeTournamentDecks(
    finished: t.status == TournamentStatus.finished,
    judging: judging,
    enrolled: me != null && entrants.contains(me),
  );
}

/// Resultado final con los puntos de ranking de cada jugador.
/// [onlyScoring]: solo los que suman puntos (pestaña Resumen).
class FinalResults extends ConsumerWidget {
  const FinalResults({
    super.key,
    required this.tournament,
    required this.names,
    required this.decks,
    this.onlyScoring = false,
    this.showTitle = true,
  });

  final Tournament tournament;
  final Map<String, String> names;
  final Map<String, String?> decks;
  final bool onlyScoring;
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final results = ref.watch(tournamentResultsProvider(tournament.id));
    return results.when(
      loading: () => const SizedBox.shrink(),
      error: (e, _) => Text('$e'),
      data: (list) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showTitle) const SectionLabel('Resultado final'),
          for (final r in list)
            if (!onlyScoring || r.points > 0)
            NeonCard(
              glow: r.position == 1,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  _Position(r.position),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(names[r.playerId] ?? '?',
                            style: Theme.of(context).textTheme.titleMedium),
                        Text(decks[r.playerId] ?? 'Sin mazo',
                            style: TextStyle(color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  Text(
                    r.points > 0 ? '+${r.points}' : '0',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: r.points > 0 ? AppColors.neon : AppColors.textDisabled,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text('pts', style: TextStyle(color: AppColors.textSecondary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SwissStandings extends ConsumerWidget {
  const _SwissStandings({required this.tournament, required this.names, required this.decks});

  final Tournament tournament;
  final Map<String, String> names;
  final Map<String, String?> decks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final standings = ref.watch(standingsProvider(tournament.id));
    return standings.when(
      loading: () => const Padding(
          padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Text('$e'),
      data: (list) {
        if (tournament.currentRound == 0) {
          return const Padding(
            padding: EdgeInsets.only(top: 48),
            child: EmptyState(
              icon: Icons.leaderboard_outlined,
              title: 'La clasificación aparece al jugar la ronda 1',
            ),
          );
        }
        // Los drops no cuentan para el corte: pasan los primeros ACTIVOS, y si
        // no alcanzan para el Top elegido se muestra el Top reducido.
        final activeIds = [for (final s in list) if (!s.dropped) s.playerId];
        final cut = TournamentRules.effectiveTopCut(tournament.topCutSize, activeIds.length);
        final qualified = activeIds.take(cut).toSet();
        final lastQualified = qualified.isEmpty ? null : activeIds[qualified.length - 1];
        String pct(double v) => (v * 100).toStringAsFixed(1);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(child: SectionLabel('Clasificación Swiss')),
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 4),
                  child: ShareButton(
                    tooltip: 'Compartir clasificación',
                    onPressed: () => shareStandings(
                      context,
                      tournament: tournament,
                      standings: list,
                      names: names,
                      decks: decks,
                      cut: cut,
                    ),
                  ),
                ),
              ],
            ),
            NeonTable(
              columns: const [
                NeonColumn('#', width: 32, align: TextAlign.start),
                NeonColumn('Jugador', width: 120, align: TextAlign.start, flex: true),
                NeonColumn('V-D-E', width: 56),
                NeonColumn('Pts', width: 40),
                NeonColumn('OMW%', width: 54),
                NeonColumn('OOMW%', width: 60),
                NeonColumn('GW%', width: 50),
              ],
              rows: [
                for (final s in list)
                  NeonTableRow(
                    onTap: () => context.push('/jugadores/${s.playerId}'),
                    highlight: qualified.contains(s.playerId),
                    dim: s.dropped,
                    footer: s.playerId == lastQualified ? _CutLine(cut: cut) : null,
                    cells: [
                      Text('${s.rank}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      _NameCell(
                        name: s.dropped
                            ? '${names[s.playerId] ?? '?'} (drop)'
                            : names[s.playerId] ?? '?',
                        deck: decks[s.playerId],
                        accent: qualified.contains(s.playerId),
                      ),
                      Text('${s.wins}-${s.losses}-${s.draws}'),
                      Text('${s.points}',
                          style: TextStyle(
                              fontWeight: FontWeight.w900, color: AppColors.neon)),
                      Text(pct(s.omw)),
                      Text(pct(s.oomw)),
                      Text(s.gwp == 0 ? '-' : pct(s.gwp)),
                    ],
                  ),
              ],
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(
                'Desempates en orden: Puntos → OMW% (rivales) → OOMW% (rivales de los '
                'rivales) → GW% (juegos ganados propios).',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _NameCell extends StatelessWidget {
  const _NameCell({required this.name, this.deck, this.accent = false});

  final String name;
  final String? deck;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: FontWeight.w700, color: accent ? AppColors.neon : null)),
        if (deck != null)
          Text(deck!,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ],
    );
  }
}

class _CutLine extends StatelessWidget {
  const _CutLine({required this.cut});

  final int cut;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 1.5,
              decoration: BoxDecoration(color: AppColors.neon, boxShadow: AppColors.glow()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text('CORTE TOP $cut',
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.neon)),
          ),
          Expanded(
            child: Container(
              height: 1.5,
              decoration: BoxDecoration(color: AppColors.neon, boxShadow: AppColors.glow()),
            ),
          ),
        ],
      ),
    );
  }
}

class _Position extends StatelessWidget {
  const _Position(this.position);

  final int position;

  @override
  Widget build(BuildContext context) {
    final medal = switch (position) {
      1 => AppColors.neon,
      2 => AppColors.neonBright,
      3 || 4 => AppColors.leaf,
      _ => AppColors.moss,
    };
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: medal, width: 1.5),
        boxShadow: position == 1 ? AppColors.glow(strength: 0.6) : null,
      ),
      child: Text('$position',
          style: TextStyle(fontWeight: FontWeight.w900, color: medal)),
    );
  }
}
