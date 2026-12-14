import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/brand.dart';
import '../../app/widgets/common.dart';
import '../../core/auth/account.dart';
import '../../core/auth/auth_providers.dart';
import '../../core/auth/auth_rules.dart';
import '../../core/auth/http_auth_api.dart';
import '../../core/sync/sync_service.dart';
import 'accounts_admin_page.dart';
import 'auth_pages.dart';

/// Ajustes → Cuenta: sin cuenta (modo local, como hasta ahora) o la cuenta
/// con su rol, la ficha vinculada y, para el administrador, las cuentas y
/// "Ver la app como".
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final simulated = ref.watch(authApiProvider).isSimulated;
    return NeonCard(
      child: AsyncView(
        value: session,
        builder: (s) => s == null ? _LoggedOut(simulated: simulated) : _LoggedIn(account: s.account),
      ),
    );
  }
}

class _LoggedOut extends StatelessWidget {
  const _LoggedOut({required this.simulated});

  final bool simulated;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Visitante (sin cuenta)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          'Solo consulta: ranking, tier list, mazos y torneos terminados o con la '
          'inscripción abierta. Con una cuenta puedes inscribirte, jugar y recibir avisos.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        if (simulated) ...[
          const SizedBox(height: 8),
          Text(
            'Prueba: las cuentas se guardan solo en este teléfono hasta que '
            'exista el servidor.',
            style: TextStyle(color: AppColors.draw, fontSize: 12),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => openAuthPage<bool>(context, const LoginPage()),
          icon: const Icon(Icons.login),
          label: const Text('Iniciar sesión'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => openAuthPage<bool>(context, const RegisterPage()),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Crear cuenta'),
        ),
      ],
    );
  }
}

class _LoggedIn extends ConsumerWidget {
  const _LoggedIn({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = account.role == AppRole.admin;
    final preview = ref.watch(rolePreviewProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(account.nickname,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  if (account.alias != null && account.alias!.trim().isNotEmpty)
                    Text('"${account.alias}"', style: const TextStyle(fontSize: 13)),
                  Text('@${account.username} · ${account.email}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
                ],
              ),
            ),
            RoleChip(account.role),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          account.playerId == null
              ? (account.playedBefore == true
                  ? 'Ficha de jugador: pendiente. Un organizador vinculará tu cuenta a tu ficha, con tus torneos anteriores.'
                  : 'Ficha de jugador: sin vincular (la vincula un organizador o el administrador).')
              : 'Ficha de jugador vinculada.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        // Cuentas: el administrador todas; el organizador, las de su comunidad.
        if (ref.watch(permissionsProvider).canManageAccounts) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => openAuthPage<void>(context, const AccountsAdminPage()),
            icon: const Icon(Icons.manage_accounts),
            label: Text(ref.watch(permissionsProvider).canChangeRoles ? 'Cuentas y roles' : 'Cuentas de jugadores'),
          ),
        ],
        if (isAdmin) ...[
          const SizedBox(height: 8),
          Text('Ver la app como (para probar qué ve cada rol):',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                label: const Text('Yo (Administrador)'),
                selected: preview == null,
                onSelected: (_) => ref.read(rolePreviewProvider.notifier).set(null),
              ),
              for (final r in AppRole.values.where((r) => r != AppRole.admin))
                ChoiceChip(
                  label: Text(r.label),
                  selected: preview == r,
                  onSelected: (_) => ref.read(rolePreviewProvider.notifier).set(r),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        // Nombre (obligatorio), apodo y teléfono: de la cuenta y de su ficha.
        OutlinedButton.icon(
          onPressed: () => showDialog<void>(context: context, builder: (_) => EditMyNameDialog(account: account)),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Editar nombre y apodo'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => openAuthPage<bool>(
            context,
            ResetPasswordPage(initialIdentifier: account.username, lockedIdentifier: true),
          ),
          icon: const Icon(Icons.password),
          label: const Text('Cambiar contraseña'),
        ),
        TextButton.icon(
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Cerrar sesión',
              message: 'Para volver a usar la app tendrás que iniciar sesión (con conexión). '
                  'Los datos de torneos de este teléfono no se borran.',
              confirm: 'Cerrar sesión',
            );
            // Sin sesión no se usa la app: vuelve a la pantalla de inicio.
            if (ok && context.mounted) await ref.read(sessionProvider.notifier).logout();
          },
          icon: Icon(Icons.logout, color: AppColors.loss),
          label: Text('Cerrar sesión', style: TextStyle(color: AppColors.loss)),
        ),
        // Si perdiste un teléfono o alguien vio tu contraseña.
        TextButton(
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Cerrar sesión en todos los teléfonos',
              message: 'Se cierra tu cuenta en todos los teléfonos y navegadores donde '
                  'esté abierta, también en este. Úsalo si perdiste un teléfono o crees que '
                  'alguien sabe tu contraseña (y cámbiala después).',
              confirm: 'Cerrar en todos',
              danger: true,
            );
            if (!ok || !context.mounted) return;
            await runGuarded(context, () => ref.read(sessionProvider.notifier).logoutAll());
          },
          child: Text('Cerrar sesión en todos los teléfonos',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ),
      ],
    );
  }
}

/// Editar el nombre (obligatorio, se muestra en toda la app), el apodo y el
/// teléfono de la cuenta. Si tiene ficha vinculada, la ficha cambia igual
/// (lo hace el servidor: `POST /v1/me/profile`).
class EditMyNameDialog extends ConsumerStatefulWidget {
  const EditMyNameDialog({super.key, required this.account});

  final Account account;

  @override
  ConsumerState<EditMyNameDialog> createState() => _EditMyNameDialogState();
}

class _EditMyNameDialogState extends ConsumerState<EditMyNameDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account.nickname);
  late final _alias = TextEditingController(text: widget.account.alias ?? '');
  late final _phone = TextEditingController(text: widget.account.phone ?? '');
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _alias.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    final api = ref.read(authApiProvider);
    final session = ref.read(sessionProvider).value;
    if (api is! HttpAuthApi || session == null) {
      showMessage(context, 'Necesitas conexión con el servidor para guardar.', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await api.request('POST', 'v1/me/profile', token: session.token, body: {
        'nickname': _name.text.trim(),
        'alias': _alias.text.trim(),
        'phone': _phone.text.trim(),
      });
      await ref.read(sessionProvider.notifier).refreshAccount();
      // Baja la ficha con el nombre nuevo.
      ref.read(syncControllerProvider.notifier).sync().catchError((_) {});
      if (mounted) {
        Navigator.pop(context);
        showMessage(context, 'Datos guardados');
      }
    } on AuthException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } catch (e) {
      if (mounted) showMessage(context, 'No se pudo guardar: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nombre y apodo'),
      content: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                maxLength: 30,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nombre *', helperText: 'Sale en el ranking y en los torneos'),
                validator: (v) => AuthRules.validateNickname(v ?? ''),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _alias,
                maxLength: 30,
                decoration: const InputDecoration(labelText: 'Apodo (opcional)'),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Teléfono (opcional)'),
                validator: (v) => AuthRules.validatePhone(v ?? ''),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Guardar')),
      ],
    );
  }
}
