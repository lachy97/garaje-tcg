import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/db/database_provider.dart';
import '../../../app/widgets/common.dart';
import '../../../core/db/app_database.dart';
import '../../../core/auth/account.dart';
import '../../../core/auth/auth_providers.dart';
import '../../../core/play/play.dart';
import '../../../core/sync/control.dart';
import '../../decklists/presentation/top_cut_lists_page.dart';
import 'judge_floor_page.dart';
import 'my_entry_card.dart';
import 'projection_page.dart';
import 'start_time.dart';
import 'providers.dart';
import 'tabs/control_banner.dart';
import 'tabs/online_registration.dart' show RequestsSheet;
import 'tabs/registration_tab.dart';
import 'tabs/rounds_tab.dart';
import 'tabs/standings_tab.dart';
import 'tabs/summary_tab.dart';
import '../../../app/widgets/app_tab_bar.dart';

/// Detalle de un torneo.
/// - En juego: pestañas Jugadores, Rondas y Clasificación.
/// - Terminado: solo el Resumen (participantes, deck breakdown y listas). Para
///   corregir algo, el botón "Editar torneo" de la barra muestra de nuevo las
///   pestañas de Jugadores, Rondas y Clasificación.
class TournamentDetailPage extends ConsumerStatefulWidget {
  const TournamentDetailPage({super.key, required this.tournamentId, this.openRequests = false});

  final String tournamentId;

  /// Abrir las solicitudes de inscripción nada más entrar (aviso tocado).
  final bool openRequests;

  @override
  ConsumerState<TournamentDetailPage> createState() => _TournamentDetailPageState();
}

class _TournamentDetailPageState extends ConsumerState<TournamentDetailPage> {
  /// Torneo terminado: mostrar las pestañas de edición en vez del resumen.
  bool _editing = false;

  /// Las solicitudes ya se abrieron (desde el aviso).
  bool _requestsShown = false;

  void _maybeOpenRequests(Tournament t) {
    if (!widget.openRequests || _requestsShown) return;
    _requestsShown = true;
    if (t.status != TournamentStatus.draft) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: RequestsSheet(tournament: t)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tournament = ref.watch(tournamentProvider(widget.tournamentId));
    return AsyncView(
      value: tournament,
      builder: (t) {
        if (t == null || t.deletedAt != null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.search_off, title: 'Torneo no encontrado'),
          );
        }
        _maybeOpenRequests(t);
        final finished = t.status == TournamentStatus.finished;
        final title = NameTitle(t.name);
        // Los torneos de este teléfono los creó su organizador (hasta que
        // haya sincronización no hay torneos de otros).
        final mayManage = ref.watch(permissionsProvider).canManageTournament(isOwner: true);
        // Lo lleva otro teléfono (o es de otro organizador): solo consulta.
        final control = ref.watch(tournamentControlProvider(t.id));
        final locked = mayManage && !finished && control != null && control.locked;
        final canManage = mayManage && !locked;
        // Lo lleva otro teléfono y esta cuenta puede tomarlo (el administrador
        // o su organizador desde otro teléfono): ve las mismas pantallas que
        // quien lo lleva, solo para consultar, hasta que tome el control.
        final watching = locked && control.canTake;

        // En juego y sin permiso para llevarlo (jugadores): cruces y
        // clasificación en vivo, solo para consultar (llegan del servidor).
        if (!finished && !canManage && !watching) {
          return DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: AppBar(
                title: title,
                actions: [
                  // Juez de este torneo: vista de sala.
                  if (t.status != TournamentStatus.draft &&
                      (ref.watch(judgingProvider).value?.contains(t.id) ?? false))
                    IconButton(
                      tooltip: 'Vista de sala (árbitro)',
                      icon: const Icon(Icons.gavel),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => JudgeFloorPage(tournamentId: t.id))),
                    ),
                ],
                bottom: const AppTabBar(tabs: [
                  AppTab(Icons.view_list_outlined, 'Rondas'),
                  AppTab(Icons.leaderboard_outlined, 'Clasificación'),
                ]),
              ),
              body: Column(
                children: [
                  // Estado, fecha y formato: debajo de las pestañas (la barra
                  // de pestañas queda igual que en el resto de la app).
                  _Header(t: t),
                  if (locked) ControlBanner(control: control),
                  // Inscrito y sin empezar: puede cambiar su mazo.
                  if (t.status == TournamentStatus.draft) MyEntryCard(tournament: t),
                  Expanded(
                    child: TabBarView(
                      children: [
                        RoundsTab(
                          tournament: t,
                          readOnly: true,
                          // Organizador (desde otro teléfono o la web), admin o
                          // juez: ve los reportes y puede confirmarlos.
                          // (Solo le llegan los torneos que lleva o arbitra.)
                          staff: ref.watch(permissionsProvider).isAdmin ||
                              ref.watch(permissionsProvider).role == AppRole.organizer ||
                              (ref.watch(judgingProvider).value?.contains(t.id) ?? false),
                        ),
                        StandingsTab(tournament: t),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        // Terminado: solo el resumen.
        if (finished && (!_editing || !canManage)) {
          return Scaffold(
            appBar: AppBar(
              title: title,
              actions: [
                if (canManage)
                  IconButton(
                    tooltip: 'Editar torneo (jugadores, rondas, clasificación)',
                    icon: const Icon(Icons.tune),
                    onPressed: () => setState(() => _editing = true),
                  ),
                if (canManage) _TournamentMenu(t: t),
              ],
            ),
            body: Column(
              children: [
                _Header(t: t),
                Expanded(child: SummaryTab(tournament: t)),
              ],
            ),
          );
        }

        // Pestaña inicial según la fase: inscripción → rondas → clasificación
        final initial = switch (t.status) {
          TournamentStatus.draft => 0,
          TournamentStatus.swiss || TournamentStatus.topCut => 1,
          TournamentStatus.finished => 1,
        };
        return DefaultTabController(
          key: ValueKey(finished),
          length: 3,
          initialIndex: initial,
          child: Scaffold(
            appBar: AppBar(
              title: title,
              actions: [
                // Árbitro de este torneo (también el organizador o el
                // administrador elegidos como árbitro): vista de sala.
                if (!finished &&
                    t.status != TournamentStatus.draft &&
                    (ref.watch(judgingProvider).value?.contains(t.id) ?? false))
                  IconButton(
                    tooltip: 'Vista de sala (árbitro)',
                    icon: const Icon(Icons.gavel),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => JudgeFloorPage(tournamentId: t.id))),
                  ),
                // Listas del Top Cut mientras se juega.
                if (canManage && !watching && t.status == TournamentStatus.topCut)
                  IconButton(
                    tooltip: 'Listas del Top Cut',
                    icon: const Icon(Icons.style_outlined),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => TopCutListsPage(tournament: t))),
                  ),
                // Pantalla para proyectar (TV o portátil) mientras se juega
                // (también al consultarlo: solo muestra).
                if ((canManage || watching) && !finished && t.status != TournamentStatus.draft)
                  IconButton(
                    tooltip: 'Pantalla para proyectar (cruces y clasificación en grande)',
                    icon: const Icon(Icons.dashboard_outlined),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => ProjectionPage(tournamentId: t.id))),
                  ),
                if (finished)
                  TextButton.icon(
                    onPressed: () => setState(() => _editing = false),
                    icon: const Icon(Icons.check),
                    label: const Text('Listo'),
                  ),
                // Eliminar: dentro del torneo y en un menú (antes estaba en
                // la lista de Torneos, demasiado a mano).
                if (canManage && !watching) _TournamentMenu(t: t),
              ],
              bottom: const AppTabBar(tabs: [
                AppTab(Icons.groups_outlined, 'Jugadores'),
                AppTab(Icons.view_list_outlined, 'Rondas'),
                AppTab(Icons.leaderboard_outlined, 'Clasificación'),
              ]),
            ),
            body: Column(
              children: [
                _Header(t: t),
                if (watching) ControlBanner(control: control),
                Expanded(
                  child: TabBarView(
                    children: [
                      RegistrationTab(tournament: t, readOnly: watching),
                      // Al consultarlo: los reportes de los jugadores se ven y
                      // se pueden confirmar (van al servidor como resultado de
                      // juez y los aplica el teléfono que lo lleva).
                      RoundsTab(tournament: t, readOnly: watching, staff: watching),
                      StandingsTab(tournament: t),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Menú ⋮ del torneo: eliminarlo (con confirmación y Deshacer).
class _TournamentMenu extends ConsumerWidget {
  const _TournamentMenu({required this.t});

  final Tournament t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Más opciones',
      onSelected: (_) => runGuarded(context, () async {
        final ok = await confirmDialog(
          context,
          title: 'Eliminar torneo',
          message: '¿Eliminar "${t.name}"? Sus puntos se quitarán del ranking.',
          confirm: 'Eliminar',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        final dao = ref.read(tournamentsDaoProvider);
        await dao.softDelete(t.id);
        if (!context.mounted) return;
        showMessage(
          context,
          '"${t.name}" eliminado',
          actionLabel: 'Deshacer',
          onAction: () => dao.restore(t.id),
        );
        Navigator.of(context).maybePop();
      }),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'delete',
          child: ListTile(
            leading: Icon(Icons.delete_outline, color: AppColors.loss),
            title: Text('Eliminar torneo', style: TextStyle(color: AppColors.loss)),
          ),
        ),
      ],
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.t});

  final Tournament t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(tournamentLockedProvider(t.id)).value ?? false;
    final parts = [
      formatStart(t.date),
      '${t.swissRounds} rondas',
      t.topCutSize == 0 ? 'Sin Top' : 'Top ${t.topCutSize}',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.forest,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.neon, width: 0.8),
            ),
            child: Text(statusLabel(t.status),
                style: TextStyle(
                    color: AppColors.neon, fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          if (locked) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: 'Temporada cerrada: solo lectura',
              child: Icon(Icons.lock_outline, size: 18, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(width: 10),
          Expanded(
            child: Text(parts.join(' · '),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textSecondary)),
          ),
        ],
      ),
    );
  }
}
