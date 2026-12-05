import 'package:flutter/material.dart';

import '../theme.dart';

/// Una pestaña: su icono y su nombre (se ve al mantener pulsado y lo lee el
/// lector de pantalla).
class AppTab {
  const AppTab(this.icon, this.label);

  final IconData icon;
  final String label;
}

/// Barra de pestañas de la app: solo iconos, repartidos a lo ancho y
/// centrados, con el mismo estilo en todas las pantallas (Datos, perfil,
/// ficha del mazo, torneo y su resumen).
class AppTabBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTabBar({super.key, required this.tabs, this.controller, this.divider = false});

  final List<AppTab> tabs;
  final TabController? controller;

  /// Línea fina debajo (cuando la barra no está en la AppBar).
  final bool divider;

  @override
  Size get preferredSize => const Size.fromHeight(48);

  @override
  Widget build(BuildContext context) {
    return TabBar(
      controller: controller,
      labelColor: AppColors.neon,
      unselectedLabelColor: AppColors.textSecondary,
      indicatorColor: AppColors.neon,
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: divider ? AppColors.outlineVariant : Colors.transparent,
      tabs: [
        for (final t in tabs)
          Tooltip(
            message: t.label,
            child: Tab(icon: Icon(t.icon, semanticLabel: t.label), height: 48),
          ),
      ],
    );
  }
}
