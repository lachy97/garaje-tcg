import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/theme.dart';
import '../../app/widgets/brand.dart';
import '../../app/widgets/common.dart';
import '../../core/auth/account.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';
import '../../core/sync/sync_service.dart';
import '../players/presentation/players_page.dart' show playersProvider;
import 'auth_pages.dart';
import 'link_warning.dart';
import '../../core/utils/search.dart';

/// Cuentas de la comunidad: rol, ficha de jugador vinculada y verificación
/// manual si el código no llegó. El administrador, todas (y los roles); el
/// organizador ve las de su comunidad y solo cambia las de rol jugador.
final _accountsProvider = FutureProvider.autoDispose<List<Account>>((ref) async {
  final session = ref.watch(sessionProvider).value;
  if (session == null) return const [];
  return ref.read(authApiProvider).listAccounts(session);
});

class AccountsAdminPage extends ConsumerStatefulWidget {
  const AccountsAdminPage({super.key});

  @override
  ConsumerState<AccountsAdminPage> createState() => _AccountsAdminPageState();
}

class _AccountsAdminPageState extends ConsumerState<AccountsAdminPage> {
  /// Buscar por apodo, usuario, Gmail o la ficha vinculada (apodo o nombre).
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(_accountsProvider);
    final players = ref.watch(playersProvider('')).value ?? const <Player>[];
    final byId = {for (final p in players) p.id: p};
    final names = {for (final p in players) p.id: p.nickname};
    final perms = ref.watch(permissionsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(perms.canChangeRoles ? 'CUENTAS Y ROLES' : 'CUENTAS')),
      body: AsyncView(
        value: accounts,
        builder: (all) {
          if (all.isEmpty) return const EmptyState(icon: Icons.group_off, title: 'Todavía no hay cuentas');
          final q = _query.trim().toLowerCase();
          bool match(Account a) {
            if (q.isEmpty) return true;
            final p = a.playerId == null ? null : byId[a.playerId];
            return [a.nickname, a.alias ?? '', a.username, a.email, p?.nickname ?? '', p?.fullName ?? '']
                .any((s) => matchesSearch(q, [s]));
          }

          final list = [for (final a in all) if (match(a)) a];
          final toLink = [
            for (final a in list)
              if (a.verified && a.playerId == null && a.playedBefore == true) a,
          ];
          Widget card(Account a) =>
                NeonCard(
                  onTap: () => perms.canManageAccount(a.role)
                      ? _edit(context, ref, a, players)
                      : showMessage(context, 'Solo el administrador cambia las cuentas de ${a.role == AppRole.admin ? 'administrador' : 'organizador'}.'),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${a.nickname} · @${a.username}',
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                            Text(a.email, style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                            Text(
                              [
                                if (!a.verified) 'Sin confirmar',
                                a.playerId == null
                                    ? (a.playedBefore == true ? 'Sin ficha · dice que ya jugó' : 'Sin ficha')
                                    : 'Ficha: ${names[a.playerId] ?? '(borrada)'}',
                              ].join(' · '),
                              style: TextStyle(
                                  fontSize: 12,
                                  color: a.verified ? AppColors.textSecondary : AppColors.draw),
                            ),
                          ],
                        ),
                      ),
                      RoleChip(a.role),
                    ],
                  ),
                );
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: TextField(
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Buscar por nombre o apodo',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              SectionLabel(q.isEmpty ? '${all.length} cuenta(s)' : '${list.length} de ${all.length} cuenta(s)'),
              if (list.isEmpty)
                const SizedBox(height: 200, child: EmptyState(icon: Icons.search_off, title: 'Ninguna cuenta coincide')),
              // Dijeron que ya jugaron: hay que vincularles su ficha.
              if (toLink.isNotEmpty) ...[
                SectionLabel('Por vincular su ficha (${toLink.length})'),
                for (final a in toLink) card(a),
                const SectionLabel('Todas'),
              ],
              for (final a in list) card(a),
            ],
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Account a, List<Player> players) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('@${a.username}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
            if (ref.read(permissionsProvider).rolesToGive.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Cambiar rol'),
                subtitle: Text(a.role.label),
                onTap: () => Navigator.pop(ctx, 'role'),
              ),
            ListTile(
              leading: const Icon(Icons.link),
              title: Text(a.playerId == null ? 'Vincular ficha de jugador' : 'Cambiar ficha vinculada'),
              subtitle: const Text('La ficha toma el nombre, el apodo y el teléfono de la cuenta'),
              onTap: () => Navigator.pop(ctx, 'link'),
            ),
            if (a.playerId == null)
              ListTile(
                leading: const Icon(Icons.person_add_alt),
                title: const Text('Crear ficha nueva'),
                subtitle: Text(a.playedBefore == true
                    ? 'Si no encuentras su ficha: una nueva, sin torneos'
                    : 'Una ficha nueva, sin torneos, con el nombre de la cuenta'),
                onTap: () => Navigator.pop(ctx, 'newplayer'),
              ),
            if (a.playerId != null)
              ListTile(
                leading: const Icon(Icons.link_off),
                title: const Text('Quitar ficha vinculada'),
                onTap: () => Navigator.pop(ctx, 'unlink'),
              ),
            if (!a.verified)
              ListTile(
                leading: const Icon(Icons.verified_outlined),
                title: const Text('Confirmar Gmail a mano'),
                subtitle: const Text('Si el código no le llega'),
                onTap: () => Navigator.pop(ctx, 'verify'),
              ),
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Código para cambiar la contraseña'),
              subtitle: const Text('Para mandárselo por WhatsApp si olvidó la contraseña'),
              onTap: () => Navigator.pop(ctx, 'resetcode'),
            ),
            if (a.id != ref.read(sessionProvider).value?.account.id)
              ListTile(
                leading: Icon(Icons.delete_outline, color: AppColors.loss),
                title: Text('Borrar cuenta', style: TextStyle(color: AppColors.loss)),
                subtitle: const Text('La ficha de jugador se queda'),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final session = ref.read(sessionProvider).value;
    if (session == null) return;
    final api = ref.read(authApiProvider);

    Future<Account?> run(Future<Account> Function() f) async {
      try {
        return await f();
      } on AuthException catch (e) {
        if (context.mounted) showMessage(context, e.message, error: true);
      } catch (e) {
        if (context.mounted) showMessage(context, 'No se pudo conectar: $e', error: true);
      }
      return null;
    }

    if (action == 'delete') {
      final ficha = a.playerId == null ? null : players.where((p) => p.id == a.playerId).firstOrNull;
      final ok = await confirmDialog(
        context,
        title: 'Borrar la cuenta @${a.username}',
        message: 'Se borra la cuenta de ${a.nickname} (${a.email}): ya no podrá iniciar sesión y se '
            'cierran sus sesiones. '
            '${ficha == null ? 'No tiene ficha de jugador vinculada.' : 'Su ficha "${ficha.nickname}" NO se borra: se queda con sus torneos y resultados, sin cuenta vinculada.'}'
            '\n\nNo se puede deshacer (con el mismo Gmail se puede crear una cuenta nueva).',
        confirm: 'Borrar cuenta',
        danger: true,
      );
      if (!ok || !context.mounted) return;
      try {
        await api.deleteAccount(session, accountId: a.id);
        ref.invalidate(_accountsProvider);
        if (context.mounted) showMessage(context, 'Cuenta @${a.username} borrada');
      } on AuthException catch (e) {
        if (context.mounted) showMessage(context, e.message, error: true);
      } catch (e) {
        if (context.mounted) showMessage(context, 'No se pudo conectar: $e', error: true);
      }
      return;
    }

    if (action == 'resetcode') {
      String? code;
      try {
        code = await api.adminResetCode(session, accountId: a.id);
      } on AuthException catch (e) {
        if (context.mounted) showMessage(context, e.message, error: true);
      } catch (e) {
        if (context.mounted) showMessage(context, 'No se pudo conectar: $e', error: true);
      }
      if (code == null || !context.mounted) return;
      final text = 'Garage TCG · @${a.username}: tu código para poner una contraseña nueva es '
          '$code (vale 15 minutos). En la app: Iniciar sesión → Olvidé mi contraseña → '
          'Ya tengo un código.';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          actionsOverflowButtonSpacing: 10,
          title: Text('Código para @${a.username}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(code!,
                  style: TextStyle(
                      fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 6,
                      color: AppColors.neon)),
              const SizedBox(height: 8),
              Text('Vale 15 minutos. Mándaselo al jugador por WhatsApp.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: text));
                showMessage(ctx, 'Mensaje copiado');
              },
              child: const Text('Copiar mensaje'),
            ),
            FilledButton.icon(
              onPressed: () => SharePlus.instance.share(ShareParams(text: text)),
              icon: const Icon(Icons.share),
              label: const Text('Compartir'),
            ),
          ],
        ),
      );
      return;
    }

    Account? updated;
    switch (action) {
      case 'role':
        final role = await showDialog<AppRole>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('Rol'),
            children: [
              for (final r in ref.read(permissionsProvider).rolesToGive)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, r),
                  child: Row(
                    children: [
                      Icon(r == a.role ? Icons.radio_button_checked : Icons.radio_button_off,
                          size: 18, color: AppColors.neon),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.label),
                            if (r == AppRole.helper || r == AppRole.judge)
                              Text(
                                  r == AppRole.helper
                                      ? 'Confirma resultados en los torneos en juego y puede jugarlos'
                                      : 'Se elige uno por torneo, antes de empezar; no juega ese torneo',
                                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
        if (role == null || role == a.role) return;
        updated = await run(() => api.setRole(session, accountId: a.id, role: role));
      case 'link':
        if (!context.mounted) return;
        final player = await _pickPlayer(context, players, a);
        if (player == null || !context.mounted) return;
        // Ficha con torneos: solo si es la misma persona.
        if (!await confirmLinkHistory(context, ref.read(databaseProvider),
            playerId: player.id, playerName: player.nickname, accountLabel: '@${a.username}')) {
          return;
        }
        if (!context.mounted) return;
        // Cuenta y ficha comparten apodo: la ficha toma el de la cuenta.
        if (player.nickname.trim() != a.nickname.trim()) {
          final ok = await confirmDialog(
            context,
            title: 'Vincular «${player.nickname}»',
            message: 'La ficha pasará a llamarse «${a.nickname}», como la cuenta @${a.username} '
                '(en torneos y rankings). Sus resultados no cambian.'
                '${a.phone == null ? '' : '\n\nTambién toma el teléfono de la cuenta.'}',
            confirm: 'Vincular',
          );
          if (!ok) return;
        }
        updated = await run(() => api.linkPlayer(session, accountId: a.id, playerId: player.id));
        // Para ver enseguida el apodo nuevo de la ficha en este teléfono.
        if (updated != null) ref.read(syncControllerProvider.notifier).sync().ignore();
      case 'newplayer':
        updated = await run(() => api.newPlayer(session, accountId: a.id));
        // Para ver enseguida la ficha nueva en este teléfono.
        if (updated != null) ref.read(syncControllerProvider.notifier).sync().ignore();
      case 'unlink':
        updated = await run(() => api.linkPlayer(session, accountId: a.id));
      case 'verify':
        updated = await run(() => api.verifyManually(session, accountId: a.id));
    }
    if (updated == null) return;
    await ref.read(sessionProvider.notifier).updateAccount(updated);
    ref.invalidate(_accountsProvider);
    if (context.mounted) showMessage(context, 'Cuenta actualizada');
  }

  /// Elige la ficha de jugador (búsqueda por apodo o nombre).
  Future<Player?> _pickPlayer(BuildContext context, List<Player> players, Account a) {
    return showModalBottomSheet<Player>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _PlayerPicker(players: players, hint: a.nickname),
    );
  }
}

class _PlayerPicker extends ConsumerStatefulWidget {
  const _PlayerPicker({required this.players, required this.hint});

  final List<Player> players;
  final String hint;

  @override
  ConsumerState<_PlayerPicker> createState() => _PlayerPickerState();
}

class _PlayerPickerState extends ConsumerState<_PlayerPicker> {
  late final _q = TextEditingController(text: widget.hint);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final history = ref.watch(playerHistoryProvider).value ?? const {};
    final list = [
      for (final p in widget.players)
        if (q.isEmpty ||
            matchesSearch(q, [p.nickname, p.fullName]))
          p,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _q,
              decoration: const InputDecoration(
                labelText: 'Buscar ficha',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Ninguna ficha coincide'))
                : ListView(
                    children: [
                      for (final p in list)
                        ListTile(
                          title: Text(p.nickname),
                          subtitle: Text([
                            if (p.fullName != null) '«${p.fullName}»',
                            historyLabel(history[p.id]),
                          ].join(' · ')),
                          onTap: () => Navigator.pop(context, p),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
