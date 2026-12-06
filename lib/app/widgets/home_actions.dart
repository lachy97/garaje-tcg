import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/sync/sync_service.dart';
import '../../features/duel/presentation/duel_page.dart';
import 'sync_widgets.dart';

/// Botones fijos de la barra de arriba en todas las secciones principales
/// (Torneos, Datos, Jugadores / Mi perfil): calculadora de vida, estado de
/// la sincronización y Ajustes, en ese orden.
class HomeActions extends StatelessWidget {
  const HomeActions({super.key});

  /// Ancho que ocupan (con o sin la nube de sincronización). [HomeLeading]
  /// usa el mismo a la izquierda para que el título quede centrado.
  /// Botones compactos (40 en vez de 48) para que quede sitio al título.
  static double widthOf(WidgetRef ref) => _button * 2 + (ref.watch(syncControllerProvider).enabled ? _button : 0) + 4;

  static const _button = 40.0;

  @override
  Widget build(BuildContext context) {
    return _compact(context, Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Calculadora de vida',
          onPressed: () => Navigator.of(context, rootNavigator: true)
              .push(MaterialPageRoute<void>(builder: (_) => const DuelPage())),
          icon: const Icon(Icons.calculate_outlined),
        ),
        const SyncStatusIcon(),
        IconButton(
          tooltip: 'Ajustes',
          onPressed: () => context.push('/ajustes'),
          icon: const Icon(Icons.settings_outlined),
        ),
        const SizedBox(width: 4),
      ],
    ));
  }
}

/// Botones de icono compactos (40×40).
Widget _compact(BuildContext context, Widget child) => Theme(
      data: Theme.of(context).copyWith(visualDensity: VisualDensity.compact),
      child: child,
    );

/// Lado izquierdo de la barra, del mismo ancho que [HomeActions]: el título
/// queda en el centro de verdad. [children] son los botones de la izquierda
/// (p. ej. compartir en Datos o Mi perfil en Jugadores).
class HomeLeading extends ConsumerWidget {
  const HomeLeading({super.key, this.children = const []});

  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      width: HomeActions.widthOf(ref),
      child: _compact(context, Row(children: [const SizedBox(width: 4), ...children])),
    );
  }
}

/// Barra de arriba de las secciones principales: [left] a la izquierda,
/// título centrado y [HomeActions] a la derecha.
AppBar homeAppBar(
  WidgetRef ref, {
  required Widget title,
  List<Widget> left = const [],
  List<Widget> extraActions = const [],
  PreferredSizeWidget? bottom,
}) {
  return AppBar(
    automaticallyImplyLeading: false,
    centerTitle: true,
    titleSpacing: 0,
    leadingWidth: HomeActions.widthOf(ref),
    leading: HomeLeading(children: left),
    title: title,
    actions: [...extraActions, const HomeActions()],
    bottom: bottom,
  );
}
