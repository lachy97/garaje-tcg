import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme.dart';

/// Temas de color de la app (Ajustes → Apariencia), cada uno con su modo
/// oscuro y claro. Por defecto, Acero. Neón es el verde de siempre.
///
/// Los colores de resultado (victoria, empate, derrota) son los mismos en
/// todos los temas sobrios, para que se sigan distinguiendo.
enum AppColorTheme {
  acero('Acero', 'Grafito y azul acero'),
  oro('Oro imperial', 'Negro azulado y dorado'),
  burdeos('Burdeos', 'Carbón y rojo vino'),
  pizarra('Pizarra', 'Pizarra y cian'),
  plata('Plata', 'Negro, grises y plata'),
  marino('Marino y naranja', 'Azul marino y naranja'),
  indigo('Índigo', 'Grafito e índigo'),
  cobre('Cobre', 'Café y cobre'),
  artico('Ártico', 'Blanco y azul marino'),
  duelista('Duelista', 'Negro, rojo y dorado'),
  neon('Neón (clásico)', 'El verde de siempre');

  const AppColorTheme(this.label, this.description);

  final String label;
  final String description;

  AppPalette get dark => _palettes[this]!.$1;
  AppPalette get light => _palettes[this]!.$2;

  static const fallback = AppColorTheme.acero;
}

// Resultados en los temas sobrios: verde, ámbar y rojo apagados.
const _winDark = Color(0xFF4CAF7A), _drawDark = Color(0xFFD9B44A), _lossDark = Color(0xFFE06666);
const _winLight = Color(0xFF2E8B57), _drawLight = Color(0xFFA8800F), _lossLight = Color(0xFFC0392B);

/// Paleta completa a partir de unos pocos colores (el resto se deriva).
AppPalette _palette({
  required bool dark,
  required Color background,
  required Color surface,
  required Color accent,
  required Color text,
  required Color text2,
  required Color outline,
  required Color onAccent,
  Color? secondary,
}) {
  Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  return AppPalette(
    isDark: dark,
    background: background,
    surface: surface,
    surfaceHigh: mix(surface, text, dark ? 0.05 : 0.03),
    surfaceHighest: mix(surface, text, dark ? 0.10 : 0.07),
    neon: accent,
    neonBright: dark ? mix(accent, Colors.white, 0.45) : mix(accent, Colors.black, 0.30),
    leaf: secondary ?? mix(accent, text2, 0.35),
    moss: mix(outline, accent, 0.35),
    forest: dark ? mix(surface, accent, 0.22) : mix(Colors.white, accent, 0.14),
    outline: outline,
    outlineVariant: mix(outline, background, 0.45),
    textPrimary: text,
    textSecondary: text2,
    textDisabled: mix(text2, background, 0.5),
    draw: dark ? _drawDark : _drawLight,
    loss: dark ? _lossDark : _lossLight,
    logo: dark ? Colors.white : const Color(0xFF111111),
    winColor: dark ? _winDark : _winLight,
    onAccentColor: onAccent,
    glows: false,
  );
}

const _white = Colors.white;

final Map<AppColorTheme, (AppPalette, AppPalette)> _palettes = {
  AppColorTheme.acero: (
    _palette(dark: true, background: const Color(0xFF0E1116), surface: const Color(0xFF171C24),
        accent: const Color(0xFF5B8DEF), text: const Color(0xFFE6EAF2), text2: const Color(0xFF8B95A7),
        outline: const Color(0xFF2A3240), onAccent: const Color(0xFF0B1220)),
    _palette(dark: false, background: const Color(0xFFF4F6FA), surface: _white,
        accent: const Color(0xFF2F5FC4), text: const Color(0xFF141A24), text2: const Color(0xFF5A6577),
        outline: const Color(0xFFD5DBE5), onAccent: _white),
  ),
  AppColorTheme.oro: (
    _palette(dark: true, background: const Color(0xFF0B0F1A), surface: const Color(0xFF141A28),
        accent: const Color(0xFFC9A227), text: const Color(0xFFEDE8DA), text2: const Color(0xFF9A9381),
        outline: const Color(0xFF2A3142), onAccent: const Color(0xFF1A1400)),
    _palette(dark: false, background: const Color(0xFFF7F5EF), surface: _white,
        accent: const Color(0xFF9A7A12), text: const Color(0xFF1C1A14), text2: const Color(0xFF6B6556),
        outline: const Color(0xFFE2DCCB), onAccent: _white),
  ),
  AppColorTheme.burdeos: (
    _palette(dark: true, background: const Color(0xFF121011), surface: const Color(0xFF1C1819),
        accent: const Color(0xFFB23A48), text: const Color(0xFFEEE6E7), text2: const Color(0xFFA0918F),
        outline: const Color(0xFF33292B), onAccent: _white, secondary: const Color(0xFFC98A92)),
    _palette(dark: false, background: const Color(0xFFF7F3F3), surface: _white,
        accent: const Color(0xFF8E2A37), text: const Color(0xFF1E1617), text2: const Color(0xFF6E5E60),
        outline: const Color(0xFFE6D9DA), onAccent: _white),
  ),
  AppColorTheme.pizarra: (
    _palette(dark: true, background: const Color(0xFF0F172A), surface: const Color(0xFF1A2336),
        accent: const Color(0xFF38BDF8), text: const Color(0xFFE2E8F0), text2: const Color(0xFF94A3B8),
        outline: const Color(0xFF2B3650), onAccent: const Color(0xFF05202E)),
    _palette(dark: false, background: const Color(0xFFF1F5F9), surface: _white,
        accent: const Color(0xFF0284C7), text: const Color(0xFF0F172A), text2: const Color(0xFF5B6B80),
        outline: const Color(0xFFD7DEE8), onAccent: _white),
  ),
  AppColorTheme.plata: (
    _palette(dark: true, background: const Color(0xFF0A0A0B), surface: const Color(0xFF161618),
        accent: const Color(0xFFD4D4D8), text: const Color(0xFFF2F2F3), text2: const Color(0xFF8E8E96),
        outline: const Color(0xFF2A2A2E), onAccent: const Color(0xFF111113)),
    _palette(dark: false, background: const Color(0xFFF5F5F6), surface: _white,
        accent: const Color(0xFF3F3F46), text: const Color(0xFF111113), text2: const Color(0xFF6B6B73),
        outline: const Color(0xFFDEDEE2), onAccent: _white),
  ),
  AppColorTheme.marino: (
    _palette(dark: true, background: const Color(0xFF0B1526), surface: const Color(0xFF13213A),
        accent: const Color(0xFFF08A24), text: const Color(0xFFE6ECF5), text2: const Color(0xFF8FA0B8),
        outline: const Color(0xFF24344F), onAccent: const Color(0xFF1F1000), secondary: const Color(0xFF7FA6D6)),
    _palette(dark: false, background: const Color(0xFFF3F6FA), surface: _white,
        accent: const Color(0xFFD0700F), text: const Color(0xFF0E1A2E), text2: const Color(0xFF5A6A82),
        outline: const Color(0xFFD6DEEA), onAccent: _white, secondary: const Color(0xFF2F5A8C)),
  ),
  AppColorTheme.indigo: (
    _palette(dark: true, background: const Color(0xFF0F1016), surface: const Color(0xFF181A24),
        accent: const Color(0xFF7C83F0), text: const Color(0xFFE7E8F2), text2: const Color(0xFF9294A8),
        outline: const Color(0xFF2A2D3E), onAccent: const Color(0xFF0C0D1A)),
    _palette(dark: false, background: const Color(0xFFF4F4F9), surface: _white,
        accent: const Color(0xFF4F46E5), text: const Color(0xFF15162A), text2: const Color(0xFF5F6178),
        outline: const Color(0xFFDCDCEA), onAccent: _white),
  ),
  AppColorTheme.cobre: (
    _palette(dark: true, background: const Color(0xFF14110F), surface: const Color(0xFF1E1A17),
        accent: const Color(0xFFC8743B), text: const Color(0xFFEFE7E0), text2: const Color(0xFFA3968A),
        outline: const Color(0xFF352D27), onAccent: const Color(0xFF1C0E04)),
    _palette(dark: false, background: const Color(0xFFF8F4F0), surface: _white,
        accent: const Color(0xFFA65A24), text: const Color(0xFF1F1813), text2: const Color(0xFF6E6156),
        outline: const Color(0xFFE6DBD0), onAccent: _white),
  ),
  AppColorTheme.artico: (
    _palette(dark: true, background: const Color(0xFF0D1521), surface: const Color(0xFF16202F),
        accent: const Color(0xFF7FA7D9), text: const Color(0xFFE4EAF2), text2: const Color(0xFF8C9AAE),
        outline: const Color(0xFF26344A), onAccent: const Color(0xFF0A1422)),
    _palette(dark: false, background: const Color(0xFFF5F7FA), surface: _white,
        accent: const Color(0xFF1F4E79), text: const Color(0xFF0F1B2A), text2: const Color(0xFF5B6878),
        outline: const Color(0xFFD9E0E8), onAccent: _white),
  ),
  AppColorTheme.duelista: (
    _palette(dark: true, background: const Color(0xFF0D0D0F), surface: const Color(0xFF18181B),
        accent: const Color(0xFFD72631), text: const Color(0xFFF1EDED), text2: const Color(0xFFA3999A),
        outline: const Color(0xFF2E2A2B), onAccent: _white, secondary: const Color(0xFFC9A227)),
    _palette(dark: false, background: const Color(0xFFF7F5F5), surface: _white,
        accent: const Color(0xFFB81E28), text: const Color(0xFF1A1414), text2: const Color(0xFF6E6262),
        outline: const Color(0xFFE5DCDC), onAccent: _white, secondary: const Color(0xFF9A7A12)),
  ),
  AppColorTheme.neon: (AppPalette.dark, AppPalette.light),
};

/// Tema elegido (se recuerda en el teléfono). Por defecto, Acero.
class ColorThemeController extends Notifier<AppColorTheme> {
  static const _key = 'ui.colorTheme';

  @override
  AppColorTheme build() {
    SharedPreferences.getInstance().then((prefs) {
      final saved = AppColorTheme.values.where((t) => t.name == prefs.getString(_key)).firstOrNull;
      if (saved != null && ref.mounted && saved != state) state = saved;
    }).catchError((_) {});
    return AppColorTheme.fallback;
  }

  Future<void> set(AppColorTheme theme) async {
    state = theme;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, theme.name);
    } catch (_) {}
  }
}

final colorThemeProvider = NotifierProvider<ColorThemeController, AppColorTheme>(ColorThemeController.new);
