import '../../official/presentation/official_page.dart';
import '../../decklists/presentation/my_decks_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../app/widgets/neon_table.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../../core/utils/season_utils.dart';
import '../data/player_profile_repository.dart';
import '../domain/player_profile.dart';
import '../../account/locked.dart';
import '../../../core/auth/auth_providers.dart';
import '../../decks/presentation/decks_page.dart' show decksProvider;
import '../../ranking/presentation/season_picker.dart';
import 'players_page.dart' show showPlayerForm;
import '../../../app/widgets/app_tab_bar.dart';
import '../../../app/widgets/home_actions.dart';

/// Perfil del jugador en tres pestañas: Resumen (datos, estadísticas, mazos
/// usados y penalizaciones), Rivales (cara a cara con cada jugador) e
/// Historial (partidas agrupadas por torneo). Arriba de cada pestaña se
/// elige la temporada (o todas).
class PlayerProfilePage extends ConsumerStatefulWidget {
  const PlayerProfilePage({super.key, required this.playerId, this.home = false});

  final String playerId;

  /// Mostrada como la pestaña "Mi perfil" (con la barra fija de arriba).
  final bool home;

  @override
  ConsumerState<PlayerProfilePage> createState() => _PlayerProfilePageState();
}

class _PlayerProfilePageState extends ConsumerState<PlayerProfilePage> {
  /// Temporada elegida (año, trimestre). Por defecto, la actual.
  (int, int)? _picked;

  /// "Todas las temporadas" elegido a mano.
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final playerId = widget.playerId;
    final perms = ref.watch(permissionsProvider);
    if (!perms.canSeePlayerProfile(playerId)) {
      return Scaffold(
        appBar: AppBar(),
        body: const LockedFeature(
          title: 'Ficha privada',
          subtitle: 'Cada jugador ve solo su propia ficha. Las de todos son '
              'exclusivas del administrador.',
        ),
      );
    }
    final player = ref.watch(playerByIdProvider(playerId));
    final profile = ref.watch(playerProfileProvider(playerId));

    return AsyncView(
      value: player,
      builder: (p) {
        if (p == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.person_off, title: 'Jugador no encontrado'),
          );
        }
        // "Mis listas": solo el propio jugador (y el administrador, por soporte).
        final mine = perms.playerId == playerId;
        final showLists = mine || (perms.isAdmin && !perms.visitor);
        return DefaultTabController(
          length: showLists ? 4 : 3,
          child: Scaffold(
            appBar: () {
              // Datos de la ficha (no resultados): la propia, y los
              // organizadores y el administrador cualquiera.
              final edit = [
                if (perms.canEditPlayerData(playerId))
                  IconButton(
                    tooltip: 'Editar datos',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => showPlayerForm(context, ref, player: p),
                  ),
              ];
              final tabs = AppTabBar(tabs: [
                const AppTab(Icons.person_outline, 'Resumen'),
                const AppTab(Icons.people_alt_outlined, 'Rivales'),
                const AppTab(Icons.history, 'Historial'),
                if (showLists) AppTab(Icons.style_outlined, mine ? 'Mis listas' : 'Listas guardadas'),
              ]);
              // Como pestaña "Mi perfil": editar a la izquierda y la barra
              // fija a la derecha (el nombre queda centrado).
              return widget.home
                  ? homeAppBar(ref, title: NameTitle(p.nickname), left: edit, bottom: tabs)
                  : AppBar(title: NameTitle(p.nickname), actions: edit, bottom: tabs);
            }(),
            body: AsyncView(
              value: profile,
              builder: (all) {
                final now = DateTime.now();
                final current = (now.year, quarterOf(now));
                // La temporada actual siempre se puede elegir (aunque aún no
                // haya jugado en ella).
                final seasons = [
                  if (!all.seasons.contains(current)) current,
                  ...all.seasons,
                ];
                final season = _all ? null : (_picked ?? current);
                final data = season == null ? all : all.forSeason(season.$1, season.$2);
                final picker = _SeasonFilter(
                  seasons: seasons,
                  selected: season,
                  onChanged: (v) => setState(() {
                    _all = v == null;
                    _picked = v;
                  }),
                );
                // Ficha del mazo (en la misma temporada) al tocar su nombre.
                final deckIds = {
                  for (final d in ref.watch(decksProvider).value ?? const <Deck>[]) d.name.toLowerCase(): d.id,
                };
                final seasonId = season == null
                    ? kAllSeasons
                    : (ref.watch(seasonListProvider).value ?? const <Season>[])
                            .where((x) => x.year == season.$1 && x.quarter == season.$2)
                            .firstOrNull
                            ?.id ??
                        kAllSeasons;
                void openDeck(String name) {
                  final id = deckIds[name.toLowerCase()];
                  if (id != null) context.push('/mazos/ficha/$id?t=$seasonId');
                }
                return TabBarView(
                  children: [
                    // 1) Datos, estadísticas, mazos usados y penalizaciones.
                    ListView(
                      padding: const EdgeInsets.only(bottom: 40),
                      children: [
                        _Header(player: p, showPrivate: perms.canSeePersonalData(playerId)),
                        picker,
                        _StatsGrid(totals: data.totals),
                        _ProfileHighlights(decks: data.decks, rivals: data.rivals, onDeck: openDeck),
                        const SectionLabel('Mazos usados'),
                        if (data.decks.isEmpty)
                          const _Empty('Todavía no ha jugado con ningún mazo.')
                        else
                          _DecksTable(decks: data.decks, onDeck: openDeck),
                        if (perms.canSeePersonalData(playerId)) _PlayerPenalties(playerId: playerId),
                      ],
                    ),
                    // 2) Enfrentamientos por rival.
                    ListView(
                      padding: const EdgeInsets.only(bottom: 40),
                      children: [
                        picker,
                        SectionLabel('Enfrentamientos por rival (${data.rivals.length})'),
                        if (data.rivals.isEmpty)
                          const _Empty('Todavía no ha jugado contra nadie.')
                        else
                          _RivalsTable(rivals: data.rivals),
                      ],
                    ),
                    // 3) Historial de partidas por torneo.
                    ListView(
                      padding: const EdgeInsets.only(bottom: 40),
                      children: [
                        picker,
                        SectionLabel('Historial de partidas (${data.tournaments.length} torneos)'),
                        if (data.tournaments.isEmpty)
                          const _Empty('Aún no ha participado en torneos.')
                        else
                          for (final t in data.tournaments)
                            _TournamentHistory(
                              tournament: t,
                              matches: data.historyByTournament[t.tournamentId] ?? const [],
                            ),
                        // Aparte: partidas oficiales fuera de torneo (todas
                        // las temporadas).
                        OfficialPlayerSection(playerId: playerId),
                      ],
                    ),
                    // 4) Listas de mazo guardadas.
                    if (showLists) MyDecksTab(playerId: playerId, playerName: p.nickname, editable: mine),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// "Todas las temporadas ▾" / "Temporada T4 2026 ▾": filtra el perfil.
class _SeasonFilter extends StatelessWidget {
  const _SeasonFilter({required this.seasons, required this.selected, required this.onChanged});

  final List<(int, int)> seasons;
  final (int, int)? selected;
  final ValueChanged<(int, int)?> onChanged;

  static String _label((int, int)? s) =>
      s == null ? 'Todas las temporadas' : 'Temporada ${seasonLabel(s.$1, s.$2)}';

  @override
  Widget build(BuildContext context) {
    return Center(
      // (0, 0) = todas (un valor null en el menú no llama a onSelected).
      child: PopupMenuButton<(int, int)>(
        tooltip: 'Elegir temporada',
        onSelected: (v) => onChanged(v == (0, 0) ? null : v),
        itemBuilder: (_) => [
          const PopupMenuItem(value: (0, 0), child: Text('Todas las temporadas')),
          for (final s in seasons) PopupMenuItem(value: s, child: Text(_label(s))),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_month, size: 18, color: AppColors.neon),
              const SizedBox(width: 6),
              Text(_label(selected),
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.neon)),
              Icon(Icons.arrow_drop_down, color: AppColors.neon),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Cabecera ─────────────────────────

class _Header extends StatelessWidget {
  const _Header({required this.player, this.showPrivate = true});

  final Player player;

  /// Nombre, Konami ID, teléfono y notas: solo la propia ficha, el
  /// administrador y los organizadores (la ficha pública no los muestra).
  final bool showPrivate;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final since = DateFormat.yMMMd('es').format(p.createdAt);
    return NeonCard(
      glow: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: AppColors.forest,
                foregroundColor: AppColors.neon,
                child: Text(p.nickname.characters.first.toUpperCase(),
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.nickname,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AppColors.neon,
                          shadows: AppColors.textGlow(blur: 8),
                        )),
                    // El apodo es público (el nombre es lo que se muestra).
                    if (p.fullName != null)
                      Text('"${p.fullName!}"', style: const TextStyle(fontSize: 14)),
                    Text('Registrado desde $since',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
          if (showPrivate && (p.konamiId != null || p.phone != null || p.notes != null)) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 8),
          ],
          if (showPrivate && p.konamiId != null) _InfoLine(icon: Icons.badge_outlined, text: 'Konami ID: ${p.konamiId}'),
          if (showPrivate && p.phone != null) _InfoLine(icon: Icons.phone_outlined, text: p.phone!),
          if (showPrivate && p.notes != null) _InfoLine(icon: Icons.notes, text: p.notes!),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.leaf),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

// ───────────────────────── Resumen ─────────────────────────

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({required this.totals});

  final ProfileTotals totals;

  @override
  Widget build(BuildContext context) {
    final t = totals;
    final tiles = [
      ('Torneos', '${t.tournaments}'),
      ('Partidas', '${t.played}'),
      ('V-D-E', '${t.wins}-${t.losses}-${t.draws}'),
      ('Winrate', t.played == 0 ? '—' : '${(t.winrate * 100).toStringAsFixed(0)}%'),
      ('Títulos', '${t.titles}'),
      ('Mejor puesto', t.bestPosition == null ? '—' : '${t.bestPosition}º'),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      // Alto fijo: en pantallas anchas las casillas no crecen.
      child: GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          mainAxisExtent: 84,
        ),
        children: [
          for (final (label, value) in tiles)
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.outline, width: 0.8),
              ),
              alignment: Alignment.center,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(value,
                      style: TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900, color: AppColors.neon)),
                  const SizedBox(height: 2),
                  Text(label.toUpperCase(),
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: AppColors.textSecondary)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── Mazos ─────────────────────────

class _DecksTable extends StatelessWidget {
  const _DecksTable({required this.decks, required this.onDeck});

  final List<DeckUsage> decks;

  /// Abrir la ficha del mazo.
  final ValueChanged<String> onDeck;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('dd/MM/yy', 'es');
    return NeonTable(
      columns: const [
        NeonColumn('Mazo', width: 120, align: TextAlign.start, flex: true),
        NeonColumn('Usado', width: 50),
        NeonColumn('PJ', width: 36),
        NeonColumn('V', width: 30),
        NeonColumn('D', width: 30),
        NeonColumn('E', width: 30),
        NeonColumn('WR%', width: 50),
        NeonColumn('Último', width: 70),
      ],
      rows: [
        for (final d in decks)
          NeonTableRow(onTap: () => onDeck(d.deck), cells: [
            Text(d.deck,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.neon,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.neon.withValues(alpha: 0.5))),
            Text('${d.tournaments}×', style: TextStyle(color: AppColors.neon)),
            Text('${d.played}'),
            Text('${d.wins}', style: TextStyle(color: AppColors.win)),
            Text('${d.losses}', style: TextStyle(color: AppColors.loss)),
            Text('${d.draws}', style: TextStyle(color: AppColors.draw)),
            Text(d.played == 0 ? '—' : '${(d.winrate * 100).toStringAsFixed(0)}%'),
            Text(d.lastUsed == null ? '—' : fmt.format(d.lastUsed!),
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ]),
      ],
    );
  }
}

// ───────────────────────── Cara a cara ─────────────────────────

/// Récord contra cada rival (todas las partidas, Swiss y Top Cut). Muestra
/// los 10 con más partidas; "Ver todos" despliega el resto. Tocar un rival
/// abre su ficha.
class _RivalsTable extends StatefulWidget {
  const _RivalsTable({required this.rivals});

  final List<HeadToHead> rivals;

  @override
  State<_RivalsTable> createState() => _RivalsTableState();
}

class _RivalsTableState extends State<_RivalsTable> {
  static const _initial = 10;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final list = _all ? widget.rivals : widget.rivals.take(_initial).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeonTable(
          columns: const [
            NeonColumn('Rival', width: 120, align: TextAlign.start, flex: true),
            NeonColumn('PJ', width: 36),
            NeonColumn('V', width: 30),
            NeonColumn('D', width: 30),
            NeonColumn('E', width: 30),
            NeonColumn('WR%', width: 50),
          ],
          rows: [
            for (final r in list)
              NeonTableRow(
                onTap: () => context.push('/jugadores/${r.opponentId}'),
                accent: r.wins > r.losses
                    ? AppColors.win
                    : r.losses > r.wins
                        ? AppColors.loss
                        : null,
                cells: [
                  Text(r.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('${r.played}'),
                  Text('${r.wins}', style: TextStyle(color: AppColors.win)),
                  Text('${r.losses}', style: TextStyle(color: AppColors.loss)),
                  Text('${r.draws}', style: TextStyle(color: AppColors.draw)),
                  Text('${(r.winrate * 100).toStringAsFixed(0)}%'),
                ],
              ),
          ],
        ),
        if (widget.rivals.length > _initial)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Ver menos' : 'Ver todos (${widget.rivals.length})'),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
          child: Text(
            'Todas las partidas contra cada jugador (Swiss y Top Cut). Franja verde: '
            'le gana más veces; roja: pierde más. Toca un rival para ver su ficha.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Historial ─────────────────────────

class _TournamentHistory extends StatelessWidget {
  const _TournamentHistory({required this.tournament, required this.matches});

  final TournamentEntry tournament;
  final List<HistoryEntry> matches;

  @override
  Widget build(BuildContext context) {
    final t = tournament;
    final date = DateFormat.yMMMd('es').format(t.date);
    final String place;
    if (t.finished && t.finalPosition != null) {
      place = t.finalPosition == 1 ? 'Campeón' : '${t.finalPosition}º puesto';
    } else if (t.dropped) {
      place = 'Drop';
    } else {
      place = t.finished ? '—' : 'En juego';
    }

    return NeonCard(
      glow: t.finished && t.finalPosition == 1,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    Text('$date · ${t.deck ?? 'Sin mazo'}',
                        style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              Text(place,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: t.finished && (t.finalPosition ?? 99) <= 4
                        ? AppColors.neon
                        : AppColors.textSecondary,
                  )),
            ],
          ),
          const SizedBox(height: 6),
          if (matches.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Sin partidas registradas',
                  style: TextStyle(color: AppColors.textSecondary)),
            )
          else
            for (final m in matches) _MatchLine(entry: m),
        ],
      ),
    );
  }
}

class _MatchLine extends StatelessWidget {
  const _MatchLine({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (label, color) = switch (e.outcome) {
      Outcome.win => ('V', AppColors.win),
      Outcome.loss => ('D', AppColors.loss),
      Outcome.draw => ('E', AppColors.draw),
      Outcome.bye => ('BYE', AppColors.leaf),
      Outcome.pending => ('…', AppColors.textDisabled),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.outlineVariant, width: 0.6)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(e.phaseLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: e.phase == RoundPhase.topCut ? AppColors.neon : AppColors.textSecondary,
                )),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.opponentName == null ? 'BYE (sin rival)' : 'vs ${e.opponentName}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                if (e.opponentDeck != null)
                  Text(e.opponentDeck!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),
          if (e.score != null && e.outcome != Outcome.bye)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(e.score.toString(),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          Container(
            constraints: const BoxConstraints(minWidth: 34),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color),
            ),
            alignment: Alignment.center,
            child: Text(label,
                style: TextStyle(fontWeight: FontWeight.w900, color: color, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(text, style: TextStyle(color: AppColors.textSecondary)),
    );
  }
}

// ───────────────────────── Penalizaciones ─────────────────────────

final _playerPenaltiesProvider =
    StreamProvider.autoDispose.family<List<(Penalty, Tournament)>, String>((ref, id) {
  return ref.watch(tournamentsDaoProvider).watchPlayerPenalties(id);
});

/// Penalizaciones del jugador en todos los torneos (solo si tiene alguna).
class _PlayerPenalties extends ConsumerWidget {
  const _PlayerPenalties({required this.playerId});

  final String playerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_playerPenaltiesProvider(playerId)).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final day = DateFormat('dd/MM/yyyy');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel('Penalizaciones (${list.length})'),
        for (final (p, t) in list)
          ListTile(
            dense: true,
            leading: Icon(Icons.gavel,
                color: p.kind == PenaltyKind.warning ? AppColors.draw : AppColors.loss),
            title: Text('${p.kind.label} · ${t.name}'),
            subtitle: Text([
              day.format(t.date),
              p.round == 0 ? 'antes de empezar' : 'ronda ${p.round}',
              if (p.reason != null) p.reason!,
            ].join(' · ')),
          ),
      ],
    );
  }
}

// ───────────────────────── Destacados ─────────────────────────

/// Mazo favorito, mejor mazo, rival más difícil y "víctima" favorita. Mejor
/// y peor por el winrate ajustado a las partidas jugadas
/// (`RankingScore.adjustedWinrate`): un 70 % en 10 partidas no supera a un
/// 60 % en 100.
class _ProfileHighlights extends StatelessWidget {
  const _ProfileHighlights({required this.decks, required this.rivals, required this.onDeck});

  final List<DeckUsage> decks;
  final List<HeadToHead> rivals;
  final ValueChanged<String> onDeck;

  @override
  Widget build(BuildContext context) {
    String pct(double v) => '${(v * 100).round()} %';
    final played = decks.where((d) => d.played > 0).toList();
    final favorite = played.isEmpty
        ? null
        : (played.toList()..sort((a, b) => b.played.compareTo(a.played))).first;
    // Mayor winrate ajustado primero; a igualdad, más partidas.
    int best(double a, int ga, double b, int gb) {
      final c = b.compareTo(a);
      return c != 0 ? c : gb.compareTo(ga);
    }

    final bestDeck = played.isEmpty
        ? null
        : (played.toList()..sort((a, b) => best(a.adjustedWinrate, a.played, b.adjustedWinrate, b.played)))
            .first;
    final faced = rivals.where((r) => r.played > 0).toList();
    final toughest = faced.isEmpty
        ? null
        : (faced.toList()..sort((a, b) => best(-a.adjustedWinrate, a.played, -b.adjustedWinrate, b.played)))
            .first;
    final victim = faced.isEmpty
        ? null
        : (faced.toList()..sort((a, b) => best(a.adjustedWinrate, a.played, b.adjustedWinrate, b.played)))
            .first;

    Widget tile(IconData icon, Color color, String title, String name, String detail,
            {VoidCallback? onTap}) =>
        ListTile(
          dense: true,
          onTap: onTap,
          leading: Icon(icon, color: color),
          title: Text(title, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          subtitle: Text(name,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          trailing: Text(detail, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
        );

    final items = [
      if (favorite != null)
        tile(Icons.favorite_border, AppColors.neon, 'Mazo más jugado', favorite.deck,
            '${favorite.played} PJ', onTap: () => onDeck(favorite.deck)),
      if (bestDeck != null)
        tile(Icons.emoji_events_outlined, AppColors.win, 'Mejor mazo', bestDeck.deck,
            '${bestDeck.wins}-${bestDeck.losses}-${bestDeck.draws} · ${pct(bestDeck.winrate)}',
            onTap: () => onDeck(bestDeck.deck)),
      if (toughest != null && toughest.wins < toughest.losses)
        tile(Icons.shield_outlined, AppColors.loss, 'Rival más difícil', toughest.name,
            '${toughest.wins}-${toughest.losses}-${toughest.draws}',
            onTap: () => context.push('/jugadores/${toughest.opponentId}')),
      if (victim != null && victim.wins > victim.losses && victim.opponentId != toughest?.opponentId)
        tile(Icons.local_fire_department_outlined, AppColors.win, 'Le gana más a',
            victim.name, '${victim.wins}-${victim.losses}-${victim.draws}',
            onTap: () => context.push('/jugadores/${victim.opponentId}')),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Destacados'),
        NeonCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: items),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(
            'Mejor mazo, rival más difícil y a quién le gana más: por el winrate ajustado a las partidas '
            'jugadas (se suman 20 partidas al 50 %), así un 70 % en 10 partidas no supera a un 60 % en 100.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
