import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/restartable_app.dart';
import '../../app/color_themes.dart';
import '../../app/theme.dart';
import '../../app/theme_mode.dart';
import '../../core/notify/app_notifier.dart';
import '../../app/widgets/brand.dart';
import '../../app/widgets/common.dart';
import '../../core/backup/backup_codec.dart';
import '../../core/backup/backup_service.dart';
import '../../core/auth/account.dart';
import '../../core/auth/auth_providers.dart';
import '../account/account_section.dart';
import '../account/server_section.dart';
import '../account/sync_section.dart';
import '../decklists/presentation/card_data_section.dart';
import '../../core/db/app_database.dart';
import '../../core/utils/season_utils.dart';
import '../ranking/presentation/ranking_page.dart' show closeSeason;
import '../ranking/presentation/season_picker.dart' show seasonListProvider;
import 'merge_preview_page.dart';

final _packageInfoProvider = FutureProvider<PackageInfo>((ref) => PackageInfo.fromPlatform());

/// Ajustes: cuenta, sincronización, avisos, apariencia, copia de seguridad
/// y, solo para el administrador, servidor y modo administrador. Ya no hay
/// licencias (la app se paga aparte).
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool _busy = false;

  Future<void> _guard(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on BackupException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } catch (e) {
      if (mounted) showMessage(context, 'Error: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ───────────────────── Copia de seguridad ─────────────────────

  Future<void> _export() async {
    final where = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.share, color: AppColors.neon),
              title: const Text('Compartir'),
              subtitle: const Text('WhatsApp, Telegram, Bluetooth, Drive…'),
              onTap: () => Navigator.pop(ctx, 'share'),
            ),
            ListTile(
              leading: Icon(Icons.save_alt, color: AppColors.neon),
              title: const Text('Guardar en el teléfono'),
              subtitle: const Text('Elige una carpeta (p. ej. Descargas)'),
              onTap: () => Navigator.pop(ctx, 'save'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (where == null) return;
    await _guard(() async {
      final service = ref.read(backupServiceProvider);
      if (where == 'share') {
        await service.share();
      } else if (await service.saveToDevice() && mounted) {
        showMessage(context, 'Copia guardada');
      }
    });
  }

  Future<void> _import() async {
    await _guard(() async {
      final service = ref.read(backupServiceProvider);
      final preview = await service.pickAndInspect();
      if (preview == null || !mounted) return;
      await _confirmAndMerge(preview);
    });
  }

  Future<void> _restoreAuto() async {
    final service = ref.read(backupServiceProvider);
    final autos = await service.autoBackups();
    if (!mounted) return;
    if (autos.isEmpty) {
      showMessage(context, 'No hay copias automáticas todavía.');
      return;
    }
    final chosen = await showDialog<AutoBackup>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Copias automáticas'),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Se guardan solas antes de cada importación (las 5 últimas).',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
          for (final a in autos)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, a),
              child: Text('Datos del ${DateFormat('dd/MM/yyyy HH:mm').format(a.date)}',
                  style: const TextStyle(fontSize: 16)),
            ),
        ],
      ),
    );
    if (chosen == null) return;
    await _guard(() async {
      final preview = await service.inspectAuto(chosen);
      if (mounted) await _confirmAndRestore(preview);
    });
  }

  /// Importar: muestra qué pasará con cada torneo de la copia y la integra
  /// con los datos del teléfono según lo elegido.
  Future<void> _confirmAndMerge(BackupPreview preview) async {
    final service = ref.read(backupServiceProvider);
    final plan = await service.planMerge(preview);
    if (!mounted) return;
    final ok = await showMergePreview(context, header: preview.header, plan: plan);
    if (!ok || !mounted) return;
    final report = await service.merge(preview, decisions: plan.decisions);
    if (mounted) showMessage(context, 'Datos importados: $report');
  }

  /// Deshacer una importación: vuelve EXACTAMENTE a una copia automática.
  Future<void> _confirmAndRestore(BackupPreview preview) async {
    final h = preview.header;
    final ok = await confirmDialog(
      context,
      title: 'Volver a esta copia',
      message: 'Copia del ${DateFormat('dd/MM/yyyy HH:mm').format(h.exportedAt)}\n'
          '${h.players} jugadores · ${h.tournaments} torneos · ${h.decks} mazos\n\n'
          'Se REEMPLAZARÁN todos los datos de este teléfono por los de la copia. '
          'Antes se guarda una copia automática de los datos actuales por si '
          'necesitas volver atrás.',
      confirm: 'Volver a esta copia',
      danger: true,
    );
    if (!ok || !mounted) return;
    final applied = await ref.read(backupServiceProvider).restore(preview);
    if (!mounted) return;
    if (applied) {
      // Se vuelven a crear la BD y todas las pantallas con los datos nuevos.
      RestartableApp.restart();
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        actionsOverflowButtonSpacing: 10,
        title: const Text('Falta un paso'),
        content: const Text(
            'La copia está lista. Cierra la app por completo y vuelve a abrirla '
            'para terminar la importación.'),
        actions: [
          FilledButton(
            onPressed: () => SystemNavigator.pop(),
            child: const Text('Cerrar la app'),
          ),
        ],
      ),
    );
  }

  /// Elige una temporada abierta y la cierra (pide confirmación).
  Future<void> _pickSeasonToClose(BuildContext context) async {
    final seasons = await ref.read(seasonListProvider.future);
    final open = [for (final s in seasons) if (s.status != SeasonStatus.closed) s];
    if (!context.mounted) return;
    if (open.isEmpty) {
      showMessage(context, 'No hay temporadas abiertas.');
      return;
    }
    final season = await showDialog<Season>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Cerrar temporada'),
        children: [
          for (final s in open)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s),
              child: Text('Temporada ${seasonLabel(s.year, s.quarter)}'),
            ),
        ],
      ),
    );
    if (season == null || !context.mounted) return;
    await closeSeason(context, ref, season);
  }

  // ───────────────────── Acerca de ─────────────────────

  @override
  Widget build(BuildContext context) {
    final info = ref.watch(_packageInfoProvider).value;
    final perms = ref.watch(permissionsProvider);
    // Servidor y modo administrador: solo la cuenta de administrador (no
    // otros roles, ni el administrador viendo la app como otro rol).
    final admin = !perms.visitor && perms.role == AppRole.admin;

    return Scaffold(
      appBar: AppBar(title: const Text('AJUSTES')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              const SectionLabel('Cuenta'),
              const AccountSection(),
              const SectionLabel('Sincronización'),
              const SyncSection(),
              // Avisos: en el teléfono y, en la web, los del navegador.
              const SectionLabel('Avisos'),
              NeonCard(
                padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: ref.watch(notifyEnabledProvider),
                  onChanged: (v) => ref.read(notifyEnabledProvider.notifier).set(v),
                  title: Text(kIsWeb ? 'Avisos del navegador' : 'Avisos en el teléfono'),
                  subtitle: Text(
                    kIsWeb
                        ? 'Ronda nueva y tu mesa, quedan 5 minutos, tu rival reportó, inscripciones, '
                            'llamadas al árbitro. Salen mientras la web está abierta (también en otra '
                            'pestaña). Al activarlo, el navegador pide permiso. En iPhone, solo con la '
                            'web añadida a la pantalla de inicio.'
                        : 'Ronda nueva y tu mesa, quedan 5 minutos, tu rival reportó, inscripciones, '
                            'llamadas al árbitro. Llegan mientras la app está abierta o recién cerrada '
                            '(sin servicios de Google).',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
              ),
              // El servicio "Torneo en curso" solo existe en Android.
              if (!kIsWeb) ...[
              NeonCard(
                padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: ref.watch(keepAliveProvider),
                  onChanged: ref.watch(notifyEnabledProvider)
                      ? (v) => ref.read(keepAliveProvider.notifier).set(v)
                      : null,
                  title: const Text('Avisar con la app minimizada durante el torneo'),
                  subtitle: Text(
                    'Mientras juegas, llevas o arbitras un torneo en juego, un aviso fijo '
                    '"Torneo en curso" mantiene la app activa. Se quita solo al terminar. '
                    'Gasta algo más de batería.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ),
              ),
              ],
              const SectionLabel('Apariencia'),
              NeonCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.brightness_auto),
                            label: Text('Sistema')),
                        ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined),
                            label: Text('Claro')),
                        ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined),
                            label: Text('Oscuro')),
                      ],
                      selected: {ref.watch(themeModeProvider)},
                      onSelectionChanged: (v) =>
                          ref.read(themeModeProvider.notifier).set(v.first),
                    ),
                    const SizedBox(height: 14),
                    Text('Colores', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.textSecondary)),
                    const SizedBox(height: 8),
                    const _ColorThemePicker(),
                    const SizedBox(height: 8),
                    Text(
                      'Sistema: sigue el modo del teléfono. Las imágenes que se comparten salen con '
                      'estos colores, siempre en oscuro.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (perms.canBackup) ...[
              const SectionLabel('Copia de seguridad'),
              NeonCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Guarda todos los datos (jugadores, mazos, torneos, ranking) en un '
                      'archivo .gtcg. Se puede cargar en cualquier teléfono con Garage TCG. '
                      'Al importar se integra con lo que ya hay: los torneos con el mismo '
                      'nombre se actualizan y los demás se añaden. '
                      'Solo se aceptan archivos exportados por esta app.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : _export,
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Exportar base de datos'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _import,
                      icon: const Icon(Icons.download),
                      label: const Text('Importar base de datos'),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _restoreAuto,
                      icon: const Icon(Icons.history),
                      label: const Text('Deshacer una importación (copias automáticas)'),
                    ),
                  ],
                ),
              ),
              ],
              // Mazos y temporadas: quien crea torneos (antes en el menú de Datos).
              if (perms.canCreateTournaments) ...[
                const SectionLabel('Organización'),
                NeonCard(
                  onTap: () => context.push('/mazos/gestionar'),
                  child: Row(
                    children: [
                      Icon(Icons.edit_note, color: AppColors.neon),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('Gestionar mazos')),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                NeonCard(
                  onTap: () => _pickSeasonToClose(context),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline, color: AppColors.loss),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('Cerrar temporada')),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ],
              if (!kIsWeb) ...[
                const SectionLabel('Cartas'),
                const CardDataSection(),
              ],
              // Conexión con el servidor y diagnóstico: solo administración.
              if (admin) ...[
                const SectionLabel('Servidor'),
                const ServerSection(),
              ],
              if (admin) ...[
                const SectionLabel('Administrador'),
                NeonCard(
                  onTap: () => context.push('/ajustes/admin'),
                  child: Row(
                    children: [
                      Icon(Icons.admin_panel_settings, color: AppColors.neon),
                      SizedBox(width: 12),
                      Expanded(child: Text('Modo administrador (temporadas cerradas)')),
                      Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ],
              const SectionLabel('Acerca de'),
              NeonCard(
                child: Row(
                  children: [
                    const GlowLogo(size: 48),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Garage TCG',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                          Text(
                            info == null
                                ? 'Versión…'
                                : 'Versión ${info.version} (${info.buildNumber})',
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_busy)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x88000000),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }
}

/// Temas de color: una muestra de cada uno (fondo, superficie y acento de su
/// modo oscuro); tocarla lo aplica.
class _ColorThemePicker extends ConsumerWidget {
  const _ColorThemePicker();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(colorThemeProvider);
    return LayoutBuilder(builder: (context, c) {
      final w = (c.maxWidth - 16) / 3;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in AppColorTheme.values)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => ref.read(colorThemeProvider.notifier).set(t),
              child: Container(
                width: w,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                decoration: BoxDecoration(
                  color: t.dark.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: t == current ? AppColors.neon : t.dark.outline,
                    width: t == current ? 2.5 : 1,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        for (final col in [t.dark.surfaceHighest, t.dark.neon, t.light.neon])
                          Container(
                            width: 14,
                            height: 14,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                          ),
                        const Spacer(),
                        if (t == current) Icon(Icons.check_circle, size: 16, color: t.dark.neon),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(t.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: t.dark.textPrimary)),
                    Text(t.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: t.dark.textSecondary)),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}
