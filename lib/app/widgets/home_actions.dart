import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/duel/presentation/duel_page.dart';
import 'sync_widgets.dart';

/// Botones fijos de la barra de arriba en todas las secciones principales
/// (Torneos, Datos, Jugadores / Mi perfil): calculadora de vida, estado de
/// la sincronización y Ajustes, en ese orden. [leading] va delante (p. ej.
/// compartir en Datos).
class HomeActions extends StatelessWidget {
  const HomeActions({super.key, this.leading = const []});

  final List<Widget> leading;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...leading,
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
    );
  }
}
