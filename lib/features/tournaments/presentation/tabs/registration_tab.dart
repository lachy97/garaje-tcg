import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/theme.dart';
import '../../../../app/widgets/brand.dart';
import '../../../../app/widgets/common.dart';
import '../../../../core/db/app_database.dart';
import '../../../../core/db/daos/tournaments_dao.dart';
import '../../../../core/db/database_provider.dart';
import '../../../decks/presentation/deck_image.dart';
import '../../../decks/presentation/deck_picker.dart';
import '../../../players/presentation/players_page.dart';
import '../../application/tournament_service.dart';
import '../../../../core/play/play.dart';
import '../../../../core/registrations/registrations.dart';
import '../../../../core/sync/sync_service.dart';
import '../providers.dart';
import '../start_time.dart';
import 'online_registration.dart';
import 'staff_cards.dart';
import 'penalties.dart';
import '../../../../core/utils/search.dart';

/// Último mazo de cada jugador (para proponerlo al inscribirlo).
final _lastDecksProvider = FutureProvider.autoDispose.family<Map<String, Deck>, String>(
  (ref, tournamentId) => ref.read(tournamentsDaoProvider).lastDecks(excludeTournamentId: tournamentId),
);

/// Inscripción: jugadores + mazo + cover pagado. Antes de la ronda 1 se
/// inscribe normal (con el último mazo de cada jugador, cambiable); durante el
/// Swiss se puede inscribir tarde (las rondas perdidas cuentan como derrotas)
/// y retirar (drop) jugadores. Penalizaciones: menú de cada jugador.
class RegistrationTab extends ConsumerStatefulWidget {
  const RegistrationTab({super.key, required this.tournament, this.readOnly = false});

  final Tournament tournament;

  /// Lo lleva otro teléfono: se ve igual, pero sin cambiar nada (hasta tomar
  /// el control).
  final bool readOnly;

  @override
  ConsumerState<RegistrationTab> createState() => _RegistrationTabState();
}

class _RegistrationTabState extends ConsumerState<RegistrationTab> {
  /// Filtro de la lista (con muchos inscritos cuesta encontrar a alguien).
  String _query = '';

  /// Opciones del torneo (inscripción desde la app, check-in, jueces,
  /// fecha y hora) desplegadas: al abrir, desplegadas.
  bool _options = true;

  Tournament get tournament => widget.tournament;

  bool get _readOnly => widget.readOnly;

  bool get _open => tournament.status == TournamentStatus.draft;

  /// Inscripción tardía: durante el Swiss, si aún quedan rondas por generar.
  bool get _lateOpen => tournament.status == TournamentStatus.swiss && tournament.currentRound < tournament.swissRounds;

  @override
  Widget build(BuildContext context) {
    final registered = ref.watch(registeredProvider(tournament.id));
    return AsyncView(
      value: registered,
      builder: (list) {
        final q = _query.trim().toLowerCase();
        final shown = q.isEmpty
            ? list
            : [
                for (final r in list)
                  if (matchesSearch(q, [r.player.nickname, r.player.fullName])) r,
              ];
        final noDeck = list.where((r) => r.deck == null).length;
        final unpaid = list.where((r) => !r.entry.dropped && !r.entry.paid).length;
        // Barra fija arriba: buscador, Inscribir y opciones del torneo. El
        // resto (contadores, tarjetas e inscritos) se desplaza por debajo.
        // Los tres del mismo alto (44).
        const h = 44.0;
        final compact = ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, h)),
          maximumSize: const WidgetStatePropertyAll(Size(double.infinity, h)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
        );
        final bar = Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: h,
                  child: TextField(
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar inscrito',
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              ),
              if (!_readOnly && _open) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: compact,
                  onPressed: () => _openRegisterSheet(context, list),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Inscribir'),
                ),
              ] else if (!_readOnly && _lateOpen) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: compact,
                  onPressed: () => _openRegisterSheet(context, list, late: true),
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Tarde'),
                ),
              ],
              if (!_readOnly) ...[
                const SizedBox(width: 6),
                SizedBox.square(
                  dimension: h,
                  child: IconButton.outlined(
                    padding: EdgeInsets.zero,
                    tooltip: _options ? 'Ocultar opciones' : 'Opciones del torneo',
                    onPressed: () => setState(() => _options = !_options),
                    icon: Icon(_options ? Icons.expand_less : Icons.tune),
                  ),
                ),
              ],
            ],
          ),
        );
        return Column(
          children: [
            bar,
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 32),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${list.length} inscritos', style: Theme.of(context).textTheme.titleMedium),
                        if (noDeck > 0)
                          Text('$noDeck sin mazo asignado', style: TextStyle(color: AppColors.draw, fontSize: 12)),
                        if (unpaid > 0)
                          Text('$unpaid sin pagar el cover', style: TextStyle(color: AppColors.draw, fontSize: 12)),
                      ],
                    ),
                  ),
                  // Solicitudes pendientes: siempre a la vista (hay que atenderlas).
                  _PendingRequestsBanner(tournament: tournament, readOnly: _readOnly),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.topCenter,
                    child: !_options || _readOnly
                        ? const SizedBox(width: double.infinity)
                        : Column(
                            children: [
                              if (_open) _StartCard(tournament: tournament),
                              // Inscripción desde la app (solo en inscripción y con servidor).
                              OnlineRegistrationCard(tournament: tournament),
                              // Check-in el día del torneo y jueces del torneo.
                              CheckInCard(tournament: tournament, registered: list),
                              JudgesCard(tournament: tournament),
                            ],
                          ),
                  ),
                  PenaltiesSection(
                    tournament: tournament,
                    names: {for (final r in list) r.player.id: r.player.nickname},
                    readOnly: _readOnly,
                  ),
                  if (list.isEmpty)
                    SizedBox(
                      height: 260,
                      child: EmptyState(
                        icon: Icons.how_to_reg_outlined,
                        title: 'Nadie inscrito todavía',
                        subtitle: _readOnly ? null : 'Pulsa "Inscribir" y elige a los jugadores.',
                      ),
                    )
                  else if (shown.isEmpty)
                    const SizedBox(
                      height: 200,
                      child: EmptyState(icon: Icons.search_off, title: 'Nadie coincide'),
                    )
                  else
                    for (final r in shown)
                      _RegisteredTile(key: ValueKey(r.player.id), tournament: tournament, item: r, readOnly: _readOnly),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  void _openRegisterSheet(BuildContext context, List<RegisteredPlayer> current, {bool late = false}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _RegisterSheet(
        tournament: tournament,
        late: late,
        alreadyIn: current.where((r) => r.entry.deletedAt == null).map((r) => r.player.id).toSet(),
      ),
    );
  }
}

/// Día y hora de inicio (cambiables mientras dure la inscripción).
class _StartCard extends ConsumerWidget {
  const _StartCard({required this.tournament});

  final Tournament tournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = tournament;
    Future<void> save(DateTime? d) async {
      if (d == null || !context.mounted) return;
      await runGuarded(context, () async {
        await ref.read(tournamentsDaoProvider).updateSettings(t.id, date: d);
        // Se publica enseguida (los jugadores ven la hora al inscribirse).
        await ref.read(syncControllerProvider.notifier).sync();
      });
    }

    return NeonCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.schedule, color: AppColors.neon),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(formatStart(t.date, long: true), style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  hasStartTime(t.date)
                      ? 'Desde esa hora no se puede pedir plaza ni darse de baja desde la app.'
                      : 'Sin hora de inicio: ponla para cerrar la inscripción desde la app a esa hora.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cambiar día',
            onPressed: () async => save(await pickStartDay(context, t.date)),
            icon: const Icon(Icons.edit_calendar),
          ),
          IconButton(
            tooltip: 'Cambiar hora',
            onPressed: () async => save(await pickStartTime(context, t.date)),
            icon: const Icon(Icons.more_time),
          ),
        ],
      ),
    );
  }
}

/// "3 solicitudes por revisar" (inscripción desde la app).
class _PendingRequestsBanner extends ConsumerWidget {
  const _PendingRequestsBanner({required this.tournament, this.readOnly = false});

  final Tournament tournament;

  /// Solo se cuentan: las atiende el teléfono que lleva el torneo.
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = tournament;
    if (t.status != TournamentStatus.draft || !t.onlineRegistration) return const SizedBox.shrink();
    final list = ref.watch(tournamentRequestsProvider(t.id)).value ?? const <RegistrationRequest>[];
    final pending = list.where((r) => r.status == RegistrationStatus.pending).length;
    if (pending == 0) return const SizedBox.shrink();
    return NeonCard(
      glow: true,
      padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
      onTap: readOnly
          ? null
          : () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: RequestsSheet(tournament: t)),
            ),
      child: Row(
        children: [
          Icon(Icons.how_to_reg, color: AppColors.neon),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              [
                pending == 1 ? '1 solicitud por revisar' : '$pending solicitudes por revisar',
                if (readOnly) ' (las atiende quien lleva el torneo)',
              ].join(),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (!readOnly) const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

class _RegisteredTile extends ConsumerWidget {
  const _RegisteredTile({super.key, required this.tournament, required this.item, this.readOnly = false});

  final Tournament tournament;
  final RegisteredPlayer item;
  final bool readOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dao = ref.read(tournamentsDaoProvider);
    final draft = tournament.status == TournamentStatus.draft;
    final running = tournament.status == TournamentStatus.swiss;
    final dropped = item.entry.dropped;
    final late = item.entry.lateRounds;

    return NeonCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      // El mazo se puede cambiar en cualquier momento, también con el torneo
      // terminado (no con la temporada cerrada: lo impide el DAO).
      onTap: readOnly ? null : () => _pickDeck(context, ref),
      child: Row(
        children: [
          if (item.deck != null)
            Opacity(
              opacity: dropped ? 0.4 : 1,
              child: DeckImage(path: item.deck!.imagePath, name: item.deck!.name, width: 40),
            )
          else
            CircleAvatar(
              backgroundColor: dropped ? AppColors.surfaceHighest : AppColors.forest,
              foregroundColor: dropped ? AppColors.textDisabled : AppColors.neon,
              child: Text(item.player.nickname.characters.first.toUpperCase()),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.player.nickname,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: dropped ? AppColors.textDisabled : null,
                    decoration: dropped ? TextDecoration.lineThrough : null,
                  ),
                ),
                Text(
                  dropped
                      ? 'Retirado tras la ronda ${item.entry.dropRound ?? '-'}'
                      : item.deck?.name ?? 'Sin mazo · toca para asignar',
                  style: TextStyle(color: item.deck == null && !dropped ? AppColors.draw : AppColors.textSecondary),
                ),
                if (late > 0)
                  Text(
                    'Inscripción tardía · entró en la ronda ${late + 1}',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
              ],
            ),
          ),
          if (draft && tournament.checkIn)
            _PaidCheck(
              paid: item.entry.checkedIn,
              label: 'Check-in',
              on: 'Hizo check-in',
              off: 'Sin check-in',
              onChanged: readOnly
                  ? null
                  : (v) => runGuarded(context, () => dao.setCheckedIn(tournament.id, item.player.id, v)),
            ),
          _PaidCheck(
            paid: item.entry.paid,
            onChanged: readOnly
                ? null
                : (v) => runGuarded(context, () => dao.setPaid(tournament.id, item.player.id, v)),
          ),
          // Acciones menos frecuentes en el menú: la fila queda limpia
          // (al consultar un torneo que lleva otro teléfono, no hay).
          if (!readOnly)
            PopupMenuButton<String>(
              tooltip: 'Más',
              icon: Icon(Icons.more_vert, color: AppColors.textSecondary),
              onSelected: (v) => switch (v) {
                'deck' => _pickDeck(context, ref),
                'remove' => _remove(context, ref),
                'drop' => _drop(context, ref),
                _ => addPenaltyDialog(context, ref, tournament: tournament, player: item.player),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'deck',
                  child: ListTile(leading: Icon(Icons.style_outlined), title: Text('Cambiar mazo')),
                ),
                if (!draft)
                  const PopupMenuItem(
                    value: 'penalty',
                    child: ListTile(leading: Icon(Icons.gavel), title: Text('Penalización')),
                  ),
                if (running && !dropped)
                  PopupMenuItem(
                    value: 'drop',
                    child: ListTile(
                      leading: Icon(Icons.logout, color: AppColors.loss),
                      title: Text('Retirar (drop)', style: TextStyle(color: AppColors.loss)),
                    ),
                  ),
                if (draft)
                  PopupMenuItem(
                    value: 'remove',
                    child: ListTile(
                      leading: Icon(Icons.person_remove_outlined, color: AppColors.loss),
                      title: Text('Quitar del torneo', style: TextStyle(color: AppColors.loss)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(
      context,
      title: 'Quitar inscripción',
      message:
          '¿Quitar a ${item.player.nickname} de este torneo? '
          'El jugador no se borra de la app.',
      confirm: 'Quitar',
      danger: true,
    );
    if (ok && context.mounted) {
      await runGuarded(context, () => ref.read(tournamentsDaoProvider).unregisterPlayer(tournament.id, item.player.id));
    }
  }

  Future<void> _drop(BuildContext context, WidgetRef ref) => runGuarded(context, () async {
    final ok = await confirmDialog(
      context,
      title: 'Retirar jugador',
      message:
          '${item.player.nickname} no será emparejado en las '
          'próximas rondas. Sus resultados se mantienen.',
      confirm: 'Retirar',
      danger: true,
    );
    if (!ok) throw const ActionCancelled();
    await ref.read(tournamentsDaoProvider).dropPlayer(tournament.id, item.player.id, tournament.currentRound);
  });

  Future<void> _pickDeck(BuildContext context, WidgetRef ref) async {
    final name = await showDeckPicker(context, current: item.deck?.name);
    if (name == null || name.isEmpty || !context.mounted) return;
    await runGuarded(
      context,
      () => ref.read(tournamentsDaoProvider).setPlayerDeck(tournament.id, item.player.id, name),
    );
  }
}

/// Casilla "pagó el cover" de cada inscrito.
class _PaidCheck extends StatelessWidget {
  const _PaidCheck({
    required this.paid,
    required this.onChanged,
    this.label = 'Cover',
    this.on = 'Pagó el cover',
    this.off = 'No ha pagado el cover',
  });

  final bool paid;

  /// null: solo se ve (torneo que lleva otro teléfono).
  final ValueChanged<bool>? onChanged;
  final String label;
  final String on;
  final String off;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: paid ? on : off,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onChanged == null ? null : () => onChanged!(!paid),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: Checkbox(
                  value: paid,
                  onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
                  activeColor: AppColors.neon,
                  checkColor: Theme.of(context).colorScheme.onPrimary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
              ),
              Text(label, style: TextStyle(fontSize: 11, color: paid ? AppColors.neon : AppColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hoja para inscribir varios jugadores de una vez (o crear uno nuevo). Cada
/// jugador elegido entra con su último mazo; se puede cambiar antes.
class _RegisterSheet extends ConsumerStatefulWidget {
  const _RegisterSheet({required this.tournament, required this.alreadyIn, this.late = false});

  final Tournament tournament;
  final Set<String> alreadyIn;

  /// Inscripción tardía (Swiss empezado).
  final bool late;

  @override
  ConsumerState<_RegisterSheet> createState() => _RegisterSheetState();
}

class _RegisterSheetState extends ConsumerState<_RegisterSheet> {
  final _selected = <String>{};

  /// Mazo elegido a mano en esta hoja (manda sobre el último mazo).
  final _deckOverride = <String, String>{};
  String _query = '';
  bool _saving = false;

  Future<void> _confirm() async {
    final t = widget.tournament;
    if (widget.late) {
      final missed = t.currentRound;
      final ok = await confirmDialog(
        context,
        title: 'Inscripción tardía',
        message:
            'Entran en la ronda ${missed + 1}. Las $missed ronda(s) ya '
            'generadas cuentan como derrota 0-2 sin rival (0 puntos).',
        confirm: 'Inscribir',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    final ids = _selected.toList();
    final last = ref.read(_lastDecksProvider(t.id)).value ?? const <String, Deck>{};
    final deckNames = <String, String>{
      for (final id in ids)
        if (_deckFor(id, last) case final name?) id: name,
    };
    final ok = await runGuarded(context, () async {
      if (widget.late) {
        await ref.read(tournamentServiceProvider).registerLate(t.id, ids, deckNames: deckNames);
      } else {
        final dao = ref.read(tournamentsDaoProvider);
        for (final id in ids) {
          await dao.registerPlayer(t.id, id, deckName: deckNames[id]);
        }
      }
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showMessage(context, '${ids.length} jugador(es) inscrito(s)');
      Navigator.pop(context);
    }
  }

  String? _deckFor(String playerId, Map<String, Deck> last) => _deckOverride[playerId] ?? last[playerId]?.name;

  Future<void> _changeDeck(String playerId, String? current) async {
    final name = await showDeckPicker(context, current: current);
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() {
      _deckOverride[playerId] = name;
      _selected.add(playerId);
    });
  }

  Future<void> _newPlayer() async {
    final created = await showPlayerForm(context, ref);
    if (created != null) setState(() => _selected.add(created.id));
  }

  @override
  Widget build(BuildContext context) {
    final players = ref.watch(playersProvider(_query));
    final last = ref.watch(_lastDecksProvider(widget.tournament.id)).value ?? const <String, Deck>{};
    // Los jueces del torneo no pueden jugarlo.
    final judges = {
      for (final j in ref.watch(tournamentJudgesProvider(widget.tournament.id)).value ?? const <StaffAccount>[])
        if (j.playerId != null) j.playerId!,
    };
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.late ? 'Inscripción tardía' : 'Inscribir jugadores',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _newPlayer,
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Nuevo'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar'),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            Expanded(
              child: AsyncView(
                value: players,
                builder: (all) {
                  final list = all.where((p) => !widget.alreadyIn.contains(p.id) && !judges.contains(p.id)).toList();
                  if (list.isEmpty) {
                    return const EmptyState(
                      icon: Icons.people_outline,
                      title: 'No hay más jugadores para inscribir',
                      subtitle: 'Crea uno nuevo con el botón "Nuevo".',
                    );
                  }
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final p = list[i];
                      final deck = _deckFor(p.id, last);
                      final chosen = _deckOverride.containsKey(p.id);
                      return CheckboxListTile(
                        value: _selected.contains(p.id),
                        activeColor: AppColors.neon,
                        checkColor: Theme.of(context).colorScheme.onPrimary,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(p.nickname),
                        subtitle: Text(
                          [
                            if (p.fullName != null) p.fullName!,
                            deck == null
                                ? 'Sin mazo anterior'
                                : chosen
                                ? 'Mazo: $deck'
                                : 'Último mazo: $deck',
                          ].join('\n'),
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                        isThreeLine: p.fullName != null,
                        secondary: IconButton(
                          tooltip: deck == null ? 'Elegir mazo' : 'Cambiar mazo',
                          icon: Icon(
                            Icons.style_outlined,
                            color: deck == null ? AppColors.textSecondary : AppColors.neon,
                          ),
                          onPressed: () => _changeDeck(p.id, deck),
                        ),
                        onChanged: (v) => setState(() {
                          if (v ?? false) {
                            _selected.add(p.id);
                          } else {
                            _selected.remove(p.id);
                          }
                        }),
                      );
                    },
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _selected.isEmpty || _saving ? null : _confirm,
                    child: Text('INSCRIBIR (${_selected.length})'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
