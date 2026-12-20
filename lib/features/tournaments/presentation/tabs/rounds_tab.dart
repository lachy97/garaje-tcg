import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../app/widgets/brand.dart';
import '../../../../app/widgets/common.dart';
import '../../../../core/auth/auth_providers.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/daos/tournaments_dao.dart';
import '../../../../core/db/database_provider.dart';
import '../../../../core/sync/sync_service.dart';
import '../../../decks/presentation/decks_page.dart';
import '../../application/tournament_service.dart';
import '../../domain/tournament_rules.dart';
import '../providers.dart';
import '../share_tournament.dart';
import 'first_round_pairing_page.dart';
import 'match_score_card.dart';
import 'pairing_editor.dart';
import 'play_alerts.dart';
import 'round_timer.dart';
import 'standings_tab.dart' show tournamentDecksVisible;
import 'sync_freshness.dart';
import '../top_cut_bracket_page.dart';

/// Rondas: configuración (rondas Swiss / Top Cut), pairings, reporte de
/// resultados y botón para avanzar el torneo.
class RoundsTab extends ConsumerStatefulWidget {
  const RoundsTab({super.key, required this.tournament, this.readOnly = false, this.staff = false});

  final Tournament tournament;

  /// Solo consulta (jugadores): sin configurar, reportar ni avanzar.
  final bool readOnly;

  /// Solo consulta, pero es el organizador (desde otro teléfono o la web),
  /// el administrador o un juez: ve los reportes de los jugadores y los puede
  /// confirmar (los pone el teléfono que lleva el torneo).
  final bool staff;

  @override
  ConsumerState<RoundsTab> createState() => _RoundsTabState();
}

class _RoundsTabState extends ConsumerState<RoundsTab> {
  String? _selectedRoundId; // null = la última

  /// Fila de rondas (Ronda 1…, Top): con barra para ver que hay más.
  final _chips = ScrollController();

  @override
  void dispose() {
    _chips.dispose();
    super.dispose();
  }
  bool _busy = false;

  /// Ver solo las mesas sin resultado.
  bool _onlyPending = false;

  Tournament get t => widget.tournament;

  @override
  Widget build(BuildContext context) {
    final rounds = ref.watch(roundsProvider(t.id));
    final registered = ref.watch(registeredProvider(t.id));
    final decks = ref.watch(decksProvider).value ?? const <Deck>[];

    return AsyncView(
      value: rounds,
      builder: (roundList) => AsyncView(
        value: registered,
        builder: (players) {
          final names = {for (final r in players) r.player.id: r.player.nickname};
          final deckNames = {for (final d in decks) d.id: d.name};
          // Mientras se juega, un jugador solo ve su propio mazo.
          final me = ref.watch(permissionsProvider).playerId;
          final deckOwners = tournamentDecksVisible(ref, t, players.map((r) => r.player.id))
              ? null
              : {?me};
          final selected = roundList.isEmpty
              ? null
              : roundList.firstWhere((r) => r.id == _selectedRoundId,
                  orElse: () => roundList.last);
          final current = roundList.isEmpty ? null : roundList.last;
          // El tiempo de la ronda en juego queda fijo arriba (fuera del scroll).
          final timerRound =
              current != null && t.status != TournamentStatus.finished ? current : null;

          return Stack(
            children: [
              Positioned.fill(
                child: Column(
                  children: [
                    if (timerRound != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: RoundTimer(
                            key: ValueKey(timerRound.id),
                            round: timerRound,
                            minutes: t.roundMinutes,
                            readOnly: widget.readOnly),
                      ),
                    Expanded(
                      child: CustomScrollView(
                  slivers: [
                    // Configuración: solo mientras se puede cambiar (inscripción);
                    // después ya se ve debajo del nombre del torneo.
                    if (t.status == TournamentStatus.draft && !widget.readOnly)
                      SliverToBoxAdapter(
                        child: _ConfigCard(tournament: t, players: players),
                      ),
                    if (roundList.isNotEmpty)
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 60,
                          // Barra visible: se nota que hay más rondas a la
                          // derecha (también se arrastra con el ratón).
                          child: Scrollbar(
                            controller: _chips,
                            thumbVisibility: true,
                            child: ListView(
                            controller: _chips,
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            children: [
                              // Cuadro del Top Cut (brackets), en cuanto empieza.
                              if (roundList.any((r) => r.phase == RoundPhase.topCut))
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ActionChip(
                                    avatar: Icon(Icons.account_tree_outlined, size: 18, color: AppColors.neon),
                                    label: const Text('Cuadro'),
                                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                                      builder: (_) => TopCutBracketPage(tournament: t),
                                    )),
                                  ),
                                ),
                              for (final r in roundList)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(roundLabel(r)),
                                    selected: r.id == selected?.id,
                                    onSelected: (_) =>
                                        setState(() => _selectedRoundId = r.id),
                                  ),
                                ),
                            ],
                          ),
                          ),
                        ),
                      ),
                    if (selected == null)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: Icons.grid_view,
                          title: 'Aún no hay rondas',
                          subtitle: 'Inscribe a los jugadores, revisa la configuración '
                              'y genera la ronda 1.',
                        ),
                      )
                    else
                      _MatchesSliver(
                        tournament: t,
                        round: selected,
                        isCurrent: selected.id == current?.id &&
                            t.status != TournamentStatus.finished,
                        names: names,
                        deckNames: deckNames,
                        deckOwners: deckOwners,
                        readOnly: widget.readOnly,
                        staff: widget.staff,
                        onlyPending: _onlyPending,
                        onOnlyPending: (v) => setState(() => _onlyPending = v),
                      ),
                    // espacio para que el botón flotante no tape la última tarjeta
                    const SliverToBoxAdapter(child: SizedBox(height: 104)),
                  ],
                ),
                    ),
                  ],
                ),
              ),
              if (!widget.readOnly)
              Positioned(
                right: 20,
                bottom: 20,
                child: SafeArea(
                  child: _AdvanceFab(
                    tournament: t,
                    currentRound: current,
                    activePlayers: players.where((p) => !p.entry.dropped).length,
                    busy: _busy,
                    onRun: _run,
                    // "Faltan 3": muestra solo las mesas pendientes de la ronda actual.
                    onShowPending: () => setState(() {
                      _selectedRoundId = null;
                      _onlyPending = true;
                    }),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    final ok = await runGuarded(context, action, success: success);
    if (mounted) {
      setState(() {
        _busy = false;
        if (ok) {
          _selectedRoundId = null; // saltar a la ronda nueva
          _onlyPending = false;
        }
      });
    }
  }
}

// ───────────────────────── Configuración ─────────────────────────

/// Rondas Swiss y Top Cut. Editables solo durante la inscripción; al generar la
/// ronda 1 quedan bloqueadas. La sugerencia de la app es solo informativa.
class _ConfigCard extends ConsumerWidget {
  const _ConfigCard({required this.tournament, required this.players});

  final Tournament tournament;
  final List<RegisteredPlayer> players;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = tournament;
    final locked = t.status != TournamentStatus.draft;
    final service = ref.read(tournamentServiceProvider);
    final active = players.where((p) => !p.entry.dropped).length;
    final topLabel = t.topCutSize == 0 ? 'Sin Top Cut' : 'Top ${t.topCutSize}';

    if (locked) {
      return NeonCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.lock_outline, size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text('${t.swissRounds} rondas Swiss · $topLabel · ${t.roundMinutes} min/ronda',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            Text('Fijado',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      );
    }

    final sugRounds = TournamentRules.suggestedSwissRounds(active);
    final sugTop = TournamentRules.suggestedTopCut(active);
    final topTooBig = t.topCutSize > 0 && active > 0 && active < t.topCutSize;

    return NeonCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Configuración del torneo',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          Text('Se puede cambiar hasta generar la ronda 1.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text('Rondas Swiss',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              NumberStepper(
                value: t.swissRounds,
                min: TournamentRules.minSwissRounds,
                max: TournamentRules.maxSwissRounds,
                onChanged: (v) =>
                    runGuarded(context, () => service.setSwissRounds(t.id, v)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text('Tiempo por ronda',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              NumberStepper(
                value: t.roundMinutes,
                min: TournamentRules.minRoundMinutes,
                max: TournamentRules.maxRoundMinutes,
                step: 5,
                suffix: 'min',
                onChanged: (v) =>
                    runGuarded(context, () => service.setRoundMinutes(t.id, v)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text('Top Cut', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 6),
          TopCutSelector(
            value: t.topCutSize,
            onChanged: (size) =>
                runGuarded(context, () => service.setTopCutSize(t.id, size)),
          ),
          if (topTooBig) ...[
            const SizedBox(height: 6),
            Text('Hay $active jugadores: no alcanzan para un Top ${t.topCutSize}.',
                style: TextStyle(color: AppColors.loss, fontSize: 12)),
          ],
          if (active > 0) ...[
            const SizedBox(height: 10),
            Text(
              'Sugerencia para $active jugadores: $sugRounds rondas · '
              '${sugTop == 0 ? 'sin Top' : 'Top $sugTop'} (solo orientativa)',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

/// Selector de Top Cut: Sin Top / Top 4 / 8 / 16 / 32.
class TopCutSelector extends StatelessWidget {
  const TopCutSelector({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final size in [0, ...TournamentRules.topCutSizes])
          ChoiceChip(
            label: Text(size == 0 ? 'Sin Top' : 'Top $size'),
            selected: value == size,
            onSelected: (_) => onChanged(size),
          ),
      ],
    );
  }
}

// ───────────────────────── Matches ─────────────────────────

class _MatchesSliver extends ConsumerStatefulWidget {
  const _MatchesSliver({
    required this.tournament,
    required this.round,
    required this.isCurrent,
    required this.names,
    required this.deckNames,
    required this.onlyPending,
    required this.onOnlyPending,
    this.readOnly = false,
    this.staff = false,
    this.deckOwners,
  });

  final Tournament tournament;
  final Round round;

  /// Ver [MatchScoreCard.deckOwners].
  final Set<String>? deckOwners;
  final bool readOnly;
  final bool staff;

  /// Ronda en juego y se puede llevar el torneo desde este teléfono.
  final bool isCurrent;
  final Map<String, String> names;
  final Map<String, String> deckNames;
  final bool onlyPending;
  final ValueChanged<bool> onOnlyPending;

  @override
  ConsumerState<_MatchesSliver> createState() => _MatchesSliverState();
}

class _MatchesSliverState extends ConsumerState<_MatchesSliver> {
  /// Mesas con resultado abiertas a mano para corregirlas.
  final Set<String> _open = {};

  Tournament get tournament => widget.tournament;
  Round get round => widget.round;
  bool get readOnly => widget.readOnly;
  bool get isCurrent => widget.isCurrent;
  Map<String, String> get names => widget.names;
  Map<String, String> get deckNames => widget.deckNames;

  @override
  void didUpdateWidget(covariant _MatchesSliver old) {
    super.didUpdateWidget(old);
    if (old.round.id != round.id) _open.clear();
  }

  @override
  Widget build(BuildContext context) {
    final matches = ref.watch(roundMatchesProvider(round.id));
    final me = ref.watch(permissionsProvider).playerId;
    final title = round.phase == RoundPhase.swiss
        ? 'Ronda ${round.number}'
        : roundLabel(round);
    final editable = !readOnly &&
        TournamentService.canEditResults(tournament, round, isCurrent: isCurrent);
    return matches.when(
      loading: () => const SliverToBoxAdapter(
          child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()))),
      error: (e, _) => SliverToBoxAdapter(child: Text('$e')),
      data: (list) {
        final pending = list.where((m) => !m.isBye && !m.result.isReported).length;
        final canPair = isCurrent &&
            !readOnly &&
            round.phase == RoundPhase.swiss &&
            tournament.status == TournamentStatus.swiss;
        final canImport = canPair &&
            round.number == 1 &&
            list.every((m) => m.isBye || !m.result.isReported);
        final showPending = widget.onlyPending && pending > 0;
        final shown = showPending
            ? [for (final m in list) if (!m.isBye && !m.result.isReported) m]
            : list;
        return SliverList.list(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 4, 0),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.neon,
                          shadows: AppColors.textGlow(blur: 10),
                        ),
                      ),
                      Text(
                        pending == 0 ? 'Todos los resultados reportados' : 'Faltan $pending resultado(s)',
                        style: TextStyle(
                          fontSize: 12,
                          color: pending == 0 ? AppColors.leaf : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Compartir ronda',
                  icon: const Icon(Icons.share),
                  onPressed: () => shareRound(
                    context,
                    tournament: tournament,
                    roundTitle: title,
                    isTopCut: round.phase == RoundPhase.topCut,
                    matches: list,
                    names: names,
                  ),
                ),
                if (isCurrent && !readOnly)
                  PopupMenuButton<String>(
                    tooltip: 'Más',
                    onSelected: (v) => switch (v) {
                      'pair' => openPairingEditor(context, round: round, names: names),
                      'import' => _importFirstRound(context),
                      _ => _undoRound(context),
                    },
                    itemBuilder: (_) => [
                      if (canPair)
                        const PopupMenuItem(
                          value: 'pair',
                          child: ListTile(leading: Icon(Icons.swap_horiz), title: Text('Cambiar cruces')),
                        ),
                      if (canImport)
                        const PopupMenuItem(
                          value: 'import',
                          child: ListTile(
                              leading: Icon(Icons.content_paste_go), title: Text('Importar cruces desde texto')),
                        ),
                      PopupMenuItem(
                        value: 'undo',
                        child: ListTile(
                          leading: Icon(Icons.undo, color: AppColors.loss),
                          title: Text('Deshacer ${title.toLowerCase()}', style: TextStyle(color: AppColors.loss)),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          // Filtro: todas las mesas o solo las que faltan.
          if (pending > 0 && pending < list.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text('Todas (${list.length})'),
                    selected: !showPending,
                    onSelected: (_) => widget.onOnlyPending(false),
                  ),
                  ChoiceChip(
                    label: Text('Pendientes ($pending)'),
                    selected: showPending,
                    onSelected: (_) => widget.onOnlyPending(true),
                  ),
                ],
              ),
            ),
          // ¿Llegan los reportes de los jugadores? Última sincronización.
          if (isCurrent && !readOnly) const SyncFreshness(),
          // Avisos desde los móviles: juez, resultados reportados, drops.
          if (isCurrent && !readOnly)
            PlayAlertsPanel(tournament: tournament, matches: list, names: names)
          else if (isCurrent && widget.staff)
            PlayAlertsPanel(tournament: tournament, matches: list, names: names, asJudge: true),
          const SizedBox(height: 8),
          if (!isCurrent && editable)
            Padding(
              padding: EdgeInsets.fromLTRB(24, 4, 24, 4),
              child: Text(
                'Ronda cerrada: puedes corregir resultados mientras dure el Swiss. '
                'La clasificación se recalcula; los cruces ya hechos no cambian.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
          for (final m in shown)
            MatchScoreCard(
              key: ValueKey(m.id),
              match: m,
              phase: round.phase,
              names: names,
              deckNames: deckNames,
              deckOwners: widget.deckOwners,
              editable: editable && !m.isBye,
              canClear: isCurrent,
              // Con resultado (o solo consulta): una línea; se abre al tocarla.
              compact: m.isBye || !editable || (m.result.isReported && !_open.contains(m.id)),
              onToggle: () => setState(() => _open.contains(m.id) ? _open.remove(m.id) : _open.add(m.id)),
              highlightPlayerId: me,
            ),
        ]);
      },
    );
  }

  /// Reemplaza los cruces de la ronda 1 (aún sin resultados) por los de un
  /// texto: se deshace la ronda y se vuelve a generar con esos cruces.
  Future<void> _importFirstRound(BuildContext context) async {
    final picked = await Navigator.of(context)
        .push<({List<(String, String?)> pairs, Map<String, int> tables})>(
      MaterialPageRoute(
        builder: (_) => FirstRoundPairingPage(
          tournament: tournament,
          startWithImport: true,
          actionLabel: 'REEMPLAZAR CRUCES',
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    await runGuarded(context, () async {
      final ok = await confirmDialog(
        context,
        title: 'Reemplazar cruces de la ronda 1',
        message: 'Los cruces actuales de la ronda 1 se cambian por los importados '
            '(los que falten se emparejan al azar). El tiempo de ronda se reinicia.',
        confirm: 'Reemplazar',
      );
      if (!ok) throw const ActionCancelled();
      await ref.read(tournamentServiceProvider).replaceFirstRound(tournament.id,
          fixedPairs: picked.pairs, fixedTables: picked.tables);
    }, success: 'Cruces de la ronda 1 importados');
  }

  Future<void> _undoRound(BuildContext context) async {
    final isFirstTop = round.phase == RoundPhase.topCut &&
        tournament.status == TournamentStatus.topCut &&
        round.bracketSize == tournament.topCutSize;
    final back = round.number == 1
        ? 'El torneo vuelve a la inscripción (se puede cambiar la configuración).'
        : isFirstTop
            ? 'El torneo vuelve al Swiss: la última ronda Swiss se reabre.'
            : 'Se reabre la ronda anterior para corregirla.';
    await runGuarded(context, () async {
      final ok = await confirmDialog(
        context,
        title: 'Deshacer ${roundLabel(round).toLowerCase()}',
        message: 'Se borran los cruces y todos los resultados de esta ronda.\n\n$back',
        confirm: 'Deshacer',
        danger: true,
      );
      if (!ok) throw const ActionCancelled();
      await ref.read(tournamentServiceProvider).undoLastRound(tournament.id);
    }, success: 'Ronda deshecha');
  }
}

// ───────────────────────── Botón de avanzar ─────────────────────────

/// Botón flotante con el texto de lo que hará ("Generar ronda 4", "Iniciar
/// Top 8", "Siguiente ronda del Top", "Finalizar torneo").
/// Siempre pide confirmación diciendo qué va a pasar.
class _AdvanceFab extends ConsumerWidget {
  const _AdvanceFab({
    required this.tournament,
    required this.currentRound,
    required this.activePlayers,
    required this.busy,
    required this.onRun,
    required this.onShowPending,
  });

  final Tournament tournament;
  final Round? currentRound;
  final int activePlayers;
  final bool busy;
  final Future<void> Function(Future<void> Function() action, {String? success}) onRun;
  final VoidCallback onShowPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = tournament;
    // Ronda en juego sin terminar: en vez de avanzar, "Faltan N" (lleva a
    // las mesas pendientes). Avanzar se ofrece al completar la ronda.
    final round = currentRound;
    if (round != null && t.status != TournamentStatus.finished && t.status != TournamentStatus.draft) {
      final ms = ref.watch(roundMatchesProvider(round.id)).value;
      final left = ms?.where((m) => !m.isBye && !m.result.isReported).length ?? 0;
      if (left > 0) {
        return FloatingActionButton.extended(
          heroTag: 'advance-${t.id}',
          backgroundColor: AppColors.surfaceHighest,
          foregroundColor: AppColors.textPrimary,
          onPressed: onShowPending,
          icon: const Icon(Icons.pending_actions),
          label: Text('Faltan $left',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        );
      }
    }
    final service = ref.read(tournamentServiceProvider);
    final registered = ref.watch(registeredProvider(t.id)).value ?? const <RegisteredPlayer>[];

    late final String title;
    late final String message;
    // [fixed]: enfrentamientos definidos a mano (solo ronda 1).
    late final Future<void> Function(
        List<(String, String?)> fixed, Map<String, int> tables) step;
    var firstRound = false;
    String? success;
    IconData icon = Icons.chevron_right;

    switch (t.status) {
      case TournamentStatus.draft:
      case TournamentStatus.swiss:
        if (t.currentRound < t.swissRounds) {
          final n = t.currentRound + 1;
          title = 'Generar ronda $n';
          // Avisos antes de cerrar inscripciones (no impiden empezar).
          final noDeck = registered.where((r) => r.deck == null).length;
          final unpaid = registered.where((r) => !r.entry.paid).length;
          final warnings = [
            if (noDeck > 0) '⚠ $noDeck jugador(es) sin mazo.',
            if (unpaid > 0) '⚠ $unpaid jugador(es) sin pagar el cover.',
          ];
          message = n == 1
              ? 'Se cierran las inscripciones y se generan los cruces de la ronda 1.\n\n'
                  'La configuración queda fija: ${t.swissRounds} rondas Swiss · '
                  '${t.topCutSize == 0 ? 'sin Top Cut' : 'Top ${t.topCutSize}'}.'
                  '${warnings.isEmpty ? '' : '\n\n${warnings.join('\n')}'}'
              : 'Se generan los cruces de la ronda $n de ${t.swissRounds}.';
          success = 'Ronda $n generada';
          firstRound = n == 1;
          step = (fixed, tables) async {
            final out = await service.generateNextSwissRound(t.id,
                fixedPairs: fixed, fixedTables: tables);
            if (out.rematches > 0 && context.mounted) {
              showMessage(context,
                  'Aviso: ${out.rematches} cruce(s) repetidos (no había otra opción).');
            }
          };
        } else {
          final size = TournamentRules.effectiveTopCut(t.topCutSize, activePlayers);
          final reduced = t.topCutSize != 0 && size != t.topCutSize;
          final why = reduced
              ? 'Por los drops solo quedan $activePlayers jugadores activos, '
                  'no alcanzan para el Top ${t.topCutSize}. '
              : '';
          if (size == 0) {
            title = 'Finalizar torneo';
            message = '${why}Se cierra el Swiss y se guardan las posiciones finales.';
            success = 'Torneo terminado.';
            icon = Icons.flag;
          } else {
            title = 'Iniciar Top $size';
            message = reduced
                ? '${why}Se juega un Top $size con los $size primeros. '
                    'Ya no se podrán jugar más rondas Swiss.'
                : 'Los $size primeros pasan al Top Cut. '
                    'Ya no se podrán jugar más rondas Swiss.';
            success = '¡Top $size generado!';
            icon = Icons.emoji_events;
          }
          step = (_, _) => service.startTopCut(t.id);
        }
      case TournamentStatus.topCut:
        final isFinal = currentRound?.bracketSize == 2;
        title = isFinal ? 'Finalizar torneo' : 'Siguiente ronda del Top';
        message = isFinal
            ? 'Se guardan las posiciones y se suman los puntos al ranking.'
            : 'Los ganadores pasan a la siguiente ronda.';
        success = isFinal ? '¡Torneo terminado! Puntos sumados al ranking.' : null;
        icon = isFinal ? Icons.flag : Icons.chevron_right;
        step = (_, _) => service.advanceTopCut(t.id);
      case TournamentStatus.finished:
        return const SizedBox.shrink();
    }

    return FloatingActionButton.extended(
      heroTag: 'advance-${t.id}',
      tooltip: title,
      onPressed: busy
          ? null
          : () => onRun(() async {
                var fixed = const <(String, String?)>[];
                var tables = const <String, int>{};
                var regs = registered;
                if (firstRound) {
                  // Antes de cerrar la inscripción: se aplican las últimas
                  // altas y bajas desde la app (un jugador que se borró a
                  // última hora no debe quedar en el torneo). Sin conexión,
                  // se sigue con lo que hay.
                  try {
                    await ref.read(syncControllerProvider.notifier).sync().timeout(const Duration(seconds: 12));
                  } catch (_) {}
                  regs = await ref.read(tournamentsDaoProvider).registeredPlayers(t.id);
                  if (!context.mounted) throw const ActionCancelled();
                }
                if (firstRound && t.checkIn) {
                  // Check-in: quitar a los que no lo hicieron (no llegaron).
                  final missing = [
                    for (final r in regs)
                      if (!r.entry.checkedIn && !r.entry.dropped) r,
                  ];
                  if (missing.isNotEmpty) {
                    final remove = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        actionsOverflowButtonSpacing: 10,
                        title: Text('${missing.length} sin check-in'),
                        content: SingleChildScrollView(
                          child: Text('${missing.map((r) => r.player.nickname).join(', ')}\n\n'
                              '¿Los quito del torneo antes de generar la ronda 1?'),
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
                          OutlinedButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Jugar con todos'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Quitarlos'),
                          ),
                        ],
                      ),
                    );
                    if (remove == null || !context.mounted) throw const ActionCancelled();
                    if (remove) {
                      final dao = ref.read(tournamentsDaoProvider);
                      for (final r in missing) {
                        await dao.unregisterPlayer(t.id, r.player.id);
                      }
                    }
                  }
                }
                if (firstRound) {
                  // Ronda 1: al azar, o definiendo los enfrentamientos a mano.
                  final mode = await _askFirstRound(context, title, message);
                  if (mode == null || !context.mounted) throw const ActionCancelled();
                  if (mode != _FirstRoundMode.random) {
                    final pairs = await Navigator.of(context)
                        .push<({List<(String, String?)> pairs, Map<String, int> tables})>(
                      MaterialPageRoute(
                        builder: (_) => FirstRoundPairingPage(
                          tournament: t,
                          startWithImport: mode == _FirstRoundMode.paste,
                        ),
                      ),
                    );
                    if (pairs == null) throw const ActionCancelled();
                    fixed = pairs.pairs;
                    tables = pairs.tables;
                  }
                } else {
                  final ok = await confirmDialog(context,
                      title: title, message: message, confirm: 'Continuar');
                  if (!ok) throw const ActionCancelled();
                }
                await step(fixed, tables);
              }, success: success),
      icon: busy
          ? SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 3, color: Theme.of(context).colorScheme.onPrimary))
          : Icon(icon, size: 28),
      label: Text(title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
    );
  }
}

/// Cómo hacer los cruces de la ronda 1.
enum _FirstRoundMode { random, define, paste }

/// Antes de la ronda 1: al azar, definir a mano o importar desde texto
/// (null = cancelar).
Future<_FirstRoundMode?> _askFirstRound(BuildContext context, String title, String message) {
  Widget option(_FirstRoundMode mode, IconData icon, String label, String hint,
      {bool primary = false}) {
    final button = primary
        ? FilledButton.icon(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(mode),
            icon: Icon(icon),
            label: Text(label),
          )
        : OutlinedButton.icon(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(mode),
            icon: Icon(icon),
            label: Text(label),
          );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          button,
          const SizedBox(height: 4),
          Text(hint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      ),
    );
  }

  return showDialog<_FirstRoundMode>(
    context: context,
    builder: (ctx) => AlertDialog(
      actionsOverflowButtonSpacing: 10,
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message),
            const SizedBox(height: 6),
            option(_FirstRoundMode.random, Icons.shuffle, 'Al azar',
                'Todos los cruces al azar.', primary: true),
            option(_FirstRoundMode.define, Icons.touch_app_outlined, 'Definir cruces',
                'Eliges algunos enfrentamientos; el resto, al azar.'),
            option(_FirstRoundMode.paste, Icons.content_paste_go, 'Importar texto',
                'Pegas los cruces (p. ej. de WhatsApp) y los revisas.'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
      ],
    ),
  );
}
