import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/app_tab_bar.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../core/auth/auth_providers.dart';
import '../../../core/db/app_database.dart';
import '../data/official_repository.dart';
import '../domain/official.dart';
import 'official_widgets.dart';

/// Aviso común: estas partidas van aparte.
const _apart = 'Partidas oficiales fuera de torneo. No cuentan para los torneos, '
    'el ranking ni las estadísticas de jugadores y mazos.';

/// Partidas oficiales fuera de torneo: sesiones, tabla propia y cara a cara.
/// Las ve todo el mundo; las crea y anota el organizador o el administrador.
class OfficialPage extends ConsumerWidget {
  const OfficialPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(permissionsProvider);
    final data = ref.watch(officialDataProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Partidas oficiales'),
          bottom: const AppTabBar(tabs: [
            AppTab(Icons.event_note_outlined, 'Sesiones'),
            AppTab(Icons.leaderboard_outlined, 'Tabla'),
            AppTab(Icons.compare_arrows, 'Cara a cara'),
          ]),
        ),
        body: AsyncView(
          value: data,
          builder: (d) => TabBarView(
            children: [
              _SessionsTab(data: d),
              _StandingsTab(data: d),
              _HeadToHeadTab(data: d),
            ],
          ),
        ),
        floatingActionButton: perms.canManageOfficial
            ? FloatingActionButton.extended(
                onPressed: () => _newSession(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Nueva sesión'),
              )
            : null,
      ),
    );
  }

  Future<void> _newSession(BuildContext context, WidgetRef ref) async {
    final f = await showOfficialSessionForm(context);
    if (f == null || !context.mounted) return;
    String? id;
    final ok = await runGuarded(context, () async {
      id = await ref.read(officialRepositoryProvider).createSession(name: f.name, day: f.day, notes: f.notes);
    });
    if (ok && id != null && context.mounted) context.push('/torneos/oficiales/$id');
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Expanded(child: Text(_apart, style: TextStyle(fontSize: 12, color: AppColors.textSecondary))),
          ],
        ),
      );
}

class _SessionsTab extends StatelessWidget {
  const _SessionsTab({required this.data});

  final OfficialData data;

  @override
  Widget build(BuildContext context) {
    if (data.sessions.isEmpty) {
      return const EmptyState(
        icon: Icons.event_note_outlined,
        title: 'Aún no hay partidas oficiales',
        subtitle: _apart,
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        const _Note(),
        for (final s in data.sessions) _SessionTile(session: s, matches: data.ofSession(s.id)),
      ],
    );
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.matches});

  final OfficialSession session;
  final List<OfficialMatch> matches;

  @override
  Widget build(BuildContext context) {
    final pending = matches.where((m) => outcomeOf(m) == OfficialOutcome.pending).length;
    final detail = [
      officialDay(session.day),
      '${matches.length} ${matches.length == 1 ? 'partida' : 'partidas'}',
      if (pending > 0) '$pending pendiente${pending == 1 ? '' : 's'}',
    ].join(' · ');
    return NeonCard(
      glow: pending > 0 && matches.isNotEmpty,
      onTap: () => context.push('/torneos/oficiales/${session.id}'),
      child: Row(
        children: [
          Icon(Icons.sports_kabaddi_outlined, color: pending > 0 ? AppColors.neon : AppColors.leaf),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.name, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(detail, style: TextStyle(color: AppColors.textSecondary)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

class _StandingsTab extends ConsumerWidget {
  const _StandingsTab({required this.data});

  final OfficialData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(officialPlayerNamesProvider).value ?? const {};
    final table = officialStandings(data.matches);
    if (table.isEmpty) {
      return const EmptyState(
        icon: Icons.leaderboard_outlined,
        title: 'Sin resultados todavía',
        subtitle: 'La tabla se llena al anotar las partidas oficiales.',
      );
    }
    final head = TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.textSecondary);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        const _Note(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(
            children: [
              SizedBox(width: 28, child: Text('#', style: head)),
              Expanded(child: Text('Jugador', style: head)),
              SizedBox(width: 40, child: Text('PJ', textAlign: TextAlign.center, style: head)),
              SizedBox(width: 64, child: Text('V-D-E', textAlign: TextAlign.center, style: head)),
              SizedBox(width: 48, child: Text('%', textAlign: TextAlign.right, style: head)),
            ],
          ),
        ),
        for (final (i, s) in table.indexed)
          InkWell(
            onTap: () => context.push('/jugadores/${s.playerId}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text('${i + 1}',
                        style: TextStyle(fontWeight: FontWeight.w900, color: i < 3 ? AppColors.neon : null)),
                  ),
                  Expanded(
                    child: Text(names[s.playerId] ?? '—',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  SizedBox(width: 40, child: Text('${s.record.played}', textAlign: TextAlign.center)),
                  SizedBox(
                    width: 64,
                    child: Text('${s.record.wins}-${s.record.losses}-${s.record.draws}',
                        textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  SizedBox(
                    width: 48,
                    child: Text('${(s.record.winRate * 100).round()}%',
                        textAlign: TextAlign.right, style: TextStyle(color: AppColors.neon, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _HeadToHeadTab extends ConsumerStatefulWidget {
  const _HeadToHeadTab({required this.data});

  final OfficialData data;

  @override
  ConsumerState<_HeadToHeadTab> createState() => _HeadToHeadTabState();
}

class _HeadToHeadTabState extends ConsumerState<_HeadToHeadTab> {
  String? _a;
  String? _b;

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(officialPlayerNamesProvider).value ?? const {};
    Widget pick(String? id, String label, ValueChanged<String> set, String? other) => Expanded(
          child: OutlinedButton(
            onPressed: () async {
              final p = await pickOfficialPlayer(context, exclude: other);
              if (p != null) setState(() => set(p.id));
            },
            child: Text(id == null ? label : names[id] ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        );
    final a = _a, b = _b;
    final both = a != null && b != null;
    final matches = both ? headToHead(a, b, widget.data.matches) : const <OfficialMatch>[];
    final ra = both ? recordOf(a, matches) : null;
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: Row(
            children: [
              pick(a, 'Jugador 1', (v) => _a = v, b),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text('vs', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.textSecondary)),
              ),
              pick(b, 'Jugador 2', (v) => _b = v, a),
            ],
          ),
        ),
        if (!both)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: EmptyState(
              icon: Icons.compare_arrows,
              title: 'Elige dos jugadores',
              subtitle: 'Verás cuántas partidas oficiales ganó cada uno contra el otro.',
            ),
          )
        else ...[
          NeonCard(
            child: Row(
              children: [
                Expanded(child: _Big(names[a] ?? '—', ra!.wins, AppColors.neon)),
                Column(
                  children: [
                    Text('${ra.draws}', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: AppColors.draw)),
                    Text('empates', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
                Expanded(child: _Big(names[b] ?? '—', ra.losses, AppColors.neon)),
              ],
            ),
          ),
          SectionLabel('Partidas (${matches.length})'),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Todavía no se han enfrentado en partidas oficiales.'),
            )
          else
            for (final m in matches)
              OfficialMatchTile(
                match: m,
                subtitle: _sessionLabel(widget.data.sessionById[m.sessionId]),
                onTap: () => context.push('/torneos/oficiales/${m.sessionId}'),
              ),
        ],
      ],
    );
  }
}

String? _sessionLabel(OfficialSession? s) => s == null ? null : '${s.name} · ${officialDay(s.day)}';

class _Big extends StatelessWidget {
  const _Big(this.name, this.wins, this.color);

  final String name;
  final int wins;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('$wins', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, color: color)),
          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      );
}

// ───────────────────────────── Una sesión ─────────────────────────────

class OfficialSessionPage extends ConsumerWidget {
  const OfficialSessionPage({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(permissionsProvider);
    final manage = perms.canManageOfficial;
    final data = ref.watch(officialDataProvider);
    return AsyncView(
      value: data,
      builder: (d) {
        final s = d.sessionById[sessionId];
        if (s == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.event_busy, title: 'Sesión no encontrada'),
          );
        }
        final matches = d.ofSession(sessionId);
        return Scaffold(
          appBar: AppBar(
            title: NameTitle(s.name),
            actions: [
              if (manage)
                IconButton(
                  tooltip: 'Editar sesión',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () async {
                    final f = await showOfficialSessionForm(context, session: s);
                    if (f == null || !context.mounted) return;
                    await runGuarded(
                      context,
                      () => ref
                          .read(officialRepositoryProvider)
                          .updateSession(s.id, name: f.name, day: f.day, notes: f.notes),
                    );
                  },
                ),
              if (manage)
                IconButton(
                  tooltip: 'Borrar sesión',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await confirmDialog(
                      context,
                      title: 'Borrar sesión',
                      message: 'Se borran "${s.name}" y sus ${matches.length} partidas para todos.',
                      confirm: 'Borrar',
                      danger: true,
                    );
                    if (!ok || !context.mounted) return;
                    await ref.read(officialRepositoryProvider).deleteSession(s.id);
                    if (context.mounted) context.pop();
                  },
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Text(officialDay(s.day), style: Theme.of(context).textTheme.titleSmall),
              ),
              if (s.notes != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(s.notes!),
                ),
              const _Note(),
              SectionLabel('Partidas (${matches.length})'),
              if (matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(manage
                      ? 'Añade las partidas con "Añadir partida": elige los dos jugadores y sus mazos.'
                      : 'El organizador aún no ha emparejado a nadie.'),
                )
              else
                for (final m in matches)
                  OfficialMatchTile(
                    match: m,
                    onTap: manage ? () => _matchActions(context, ref, m) : null,
                  ),
            ],
          ),
          floatingActionButton: manage
              ? FloatingActionButton.extended(
                  onPressed: () async {
                    final f = await showOfficialMatchForm(context);
                    if (f == null || !context.mounted) return;
                    await runGuarded(
                      context,
                      () => ref.read(officialRepositoryProvider).addMatch(
                            sessionId: sessionId,
                            player1Id: f.player1Id,
                            player2Id: f.player2Id,
                            deck1Id: f.deck1Id,
                            deck2Id: f.deck2Id,
                            note: f.note,
                          ),
                    );
                  },
                  icon: const Icon(Icons.add),
                  label: const Text('Añadir partida'),
                )
              : null,
        );
      },
    );
  }

  /// Opciones de una partida: anotar, cambiar, quitar el resultado o borrar.
  Future<void> _matchActions(BuildContext context, WidgetRef ref, OfficialMatch m) async {
    final names = ref.read(officialPlayerNamesProvider).value ?? const {};
    final n1 = names[m.player1Id] ?? 'Jugador 1';
    final n2 = names[m.player2Id] ?? 'Jugador 2';
    final pending = outcomeOf(m) == OfficialOutcome.pending;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('$n1 vs $n2', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            ListTile(
              leading: const Icon(Icons.scoreboard_outlined),
              title: Text(pending ? 'Anotar resultado' : 'Corregir resultado'),
              onTap: () => Navigator.pop(ctx, 'score'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Cambiar jugadores, mazos o nota'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            if (!pending)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Quitar el resultado (pendiente)'),
                onTap: () => Navigator.pop(ctx, 'clear'),
              ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: AppColors.loss),
              title: Text('Borrar partida', style: TextStyle(color: AppColors.loss)),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final repo = ref.read(officialRepositoryProvider);
    switch (action) {
      case 'score':
        final s = await showOfficialScoreDialog(context, name1: n1, name2: n2, match: m);
        if (s != null && context.mounted) await runGuarded(context, () => repo.setScore(m.id, s));
      case 'edit':
        final f = await showOfficialMatchForm(context, match: m);
        if (f == null || !context.mounted) return;
        await runGuarded(
          context,
          () => repo.updateMatch(m.id,
              player1Id: f.player1Id, player2Id: f.player2Id, deck1Id: f.deck1Id, deck2Id: f.deck2Id, note: f.note),
        );
      case 'clear':
        await repo.setScore(m.id, null);
      case 'delete':
        final ok = await confirmDialog(
          context,
          title: 'Borrar partida',
          message: '$n1 vs $n2 se borra para todos.',
          confirm: 'Borrar',
          danger: true,
        );
        if (ok) await repo.deleteMatch(m.id);
    }
  }
}

// ─────────────────────── En otras pantallas ───────────────────────

/// Acceso desde Torneos: solo si hay sesiones o quien mira puede crearlas.
class OfficialEntryCard extends ConsumerWidget {
  const OfficialEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manage = ref.watch(permissionsProvider).canManageOfficial;
    final d = ref.watch(officialDataProvider).value;
    if (d == null || (d.sessions.isEmpty && !manage)) return const SizedBox.shrink();
    final last = d.sessions.firstOrNull;
    final pending = d.matches.where((m) => outcomeOf(m) == OfficialOutcome.pending).length;
    return NeonCard(
      onTap: () => context.push('/torneos/oficiales'),
      child: Row(
        children: [
          Icon(Icons.sports_kabaddi_outlined, color: AppColors.neon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Partidas oficiales', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(
                  last == null
                      ? 'Fuera de torneo · crea la primera sesión'
                      : [
                          'Fuera de torneo',
                          'última: ${last.name}',
                          if (pending > 0) '$pending pendiente${pending == 1 ? '' : 's'}',
                        ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

/// En el perfil (pestaña Historial): récord y partidas oficiales del jugador,
/// aparte de los torneos. Nada si no ha jugado ninguna.
class OfficialPlayerSection extends ConsumerWidget {
  const OfficialPlayerSection({super.key, required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(officialDataProvider).value;
    if (d == null) return const SizedBox.shrink();
    final mine = matchesOf(playerId, d.matches);
    if (mine.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel('Partidas oficiales fuera de torneo (${mine.length})'),
        OfficialRecordLine(record: recordOf(playerId, mine)),
        for (final m in mine)
          OfficialMatchTile(
            match: m,
            subtitle: _sessionLabel(d.sessionById[m.sessionId]),
            onTap: () => context.push('/torneos/oficiales/${m.sessionId}'),
          ),
        Align(
          child: TextButton.icon(
            onPressed: () => context.push('/torneos/oficiales'),
            icon: const Icon(Icons.leaderboard_outlined),
            label: const Text('Tabla y cara a cara'),
          ),
        ),
      ],
    );
  }
}
