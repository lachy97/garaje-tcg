import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../app/color_themes.dart';
import '../../../app/theme_mode.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/common.dart';
import '../application/duel_controller.dart';
import '../domain/duel.dart';
import '../domain/duel_visuals.dart';
import '../../tournaments/presentation/my_table.dart' show myTablesProvider, RoundCountdown;
import 'coin_dice.dart';

/// Colores del tema elegido para la calculadora (se fija al dibujar la
/// página; todos sus widgets lo usan).
AppPalette _pal = AppPalette.dark;

List<Shadow> _glow(Color c, double blur) =>
    _pal.isDark && _pal.glows ? [Shadow(color: c.withValues(alpha: 0.7), blurRadius: blur)] : const [];

/// Calculadora de vida con un solo teléfono en el centro de la mesa: la
/// mitad de abajo es de un jugador y la de arriba (girada) del otro. Cada
/// lado tiene sus LP, su teclado (con moneda y dado), sus relojes (turno y
/// total) y, en la esquina, deshacer, girar ese lado (de 90 en 90°) y las
/// opciones (tema, reiniciar, registro y salir). No se guarda nada de las
/// partidas.
class DuelPage extends ConsumerStatefulWidget {
  const DuelPage({super.key, this.setup});

  /// Partida de un torneo (desde Mi mesa); null = duelo libre.
  final DuelSetup? setup;

  @override
  ConsumerState<DuelPage> createState() => _DuelPageState();
}

class _DuelPageState extends ConsumerState<DuelPage> {
  Timer? _tick;


  @override
  void initState() {
    super.initState();
    // Después del primer dibujo (no se puede cambiar un provider durante
    // initState).
    Future.microtask(() {
      if (mounted) ref.read(duelProvider.notifier).open(widget.setup);
    });
    // La pantalla no se apaga mientras se juega, y queda en vertical (cada
    // lado se gira con su botón).
    WakelockPlus.enable().catchError((_) {});
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]).catchError((_) {});
    // Relojes.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _voice.dispose();
    WakelockPlus.disable().catchError((_) {});
    // El resto de la app gira con el teléfono, como siempre.
    SystemChrome.setPreferredOrientations(const []).catchError((_) {});
    super.dispose();
  }

  DuelController get _c => ref.read(duelProvider.notifier);

  void _act(void Function(DuelMatch m) change) {
    HapticFeedback.lightImpact();
    _c.act((m) {
      change(m);
      // Alguien llegó a 0: los relojes se paran.
      if (m.loserAtZero != null) m.pauseClock();
    });
  }

  /// Cuartos de vuelta con los que se ve el lado [p]: el de arriba, girado
  /// para el rival, más lo que haya girado cada uno con su botón.
  int _quarterTurns(int p) => (p == 1 ? 2 : 0) + ref.read(duelTurnsProvider)[p];

  /// Diálogo orientado hacia el jugador [p] (como se ve su lado).
  Future<T?> _dialog<T>(int p, WidgetBuilder builder) => showDialog<T>(
    context: context,
    builder: (ctx) => Theme(
      data: AppTheme.build(_pal),
      child: RotatedBox(
        quarterTurns: _quarterTurns(p) % 4,
        child: Builder(builder: builder),
      ),
    ),
  );

  // ───────────── Moneda y dado ─────────────

  Future<void> _coin(int p) async {
    final heads = Random().nextBool();
    await _rollDialog(
      p,
      title: 'Cara o cruz',
      result: heads ? 'Cara' : 'Cruz',
      icon: Icons.monetization_on_outlined,
      builder: (onDone) => CoinFlip(heads: heads, accent: _pal.neon, onDone: onDone),
      log: 'Moneda: ${heads ? 'cara' : 'cruz'}',
      kind: 'coin',
    );
  }

  Future<void> _dice(int p) async {
    final v = Random().nextInt(6) + 1;
    await _rollDialog(
      p,
      title: 'Dado',
      result: '$v',
      icon: Icons.casino_outlined,
      builder: (onDone) => DiceRoll(value: v, onDone: onDone),
      log: 'Dado: $v',
      kind: 'dice',
    );
  }

  /// La moneda o el dado ruedan 2 s; al parar se ve el resultado y queda en
  /// el registro.
  Future<void> _rollDialog(
    int p, {
    required String title,
    required String result,
    required IconData icon,
    required Widget Function(VoidCallback onDone) builder,
    required String log,
    required String kind,
  }) {
    var logged = false;
    // Con el lado girado de lado (90° o 270°) el diálogo queda apaisado: la
    // moneda o el dado a la izquierda y el resultado a la derecha.
    final wide = _quarterTurns(p).isOdd;
    return _dialog<void>(
      p,
      (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          // La animación se encoge para caber en el diálogo y nunca se sale
          // de su recuadro.
          final stage = Flexible(
            child: ClipRect(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: builder(() {
                  if (logged) return;
                  logged = true;
                  _act((m) => m.note(log, kind: kind));
                  setLocal(() {});
                }),
              ),
            ),
          );
          final shown = AnimatedOpacity(
            opacity: logged ? 1 : 0,
            duration: const Duration(milliseconds: 250),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                result,
                style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _pal.neon),
              ),
            ),
          );
          final done = TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo'));
          final head = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: _pal.neon),
              const SizedBox(width: 8),
              Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            ],
          );
          return Dialog(
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: wide
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        stage,
                        const SizedBox(width: 12),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [head, const SizedBox(height: 12), shown, const SizedBox(height: 8), done],
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Align(alignment: Alignment.centerLeft, child: head),
                        const SizedBox(height: 8),
                        stage,
                        const SizedBox(height: 8),
                        shown,
                        Align(alignment: Alignment.centerRight, child: done),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  /// Reiniciar (con confirmación, orientada hacia el lado [p]).
  Future<void> _reset(int p) async {
    final ok = await _dialog<bool>(
      p,
      (ctx) => AlertDialog(
        title: const Text('Reiniciar'),
        content: Text('Todo vuelve al inicio: LP a $kStartLp y relojes a 0.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _pal.loss),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reiniciar'),
          ),
        ],
      ),
    );
    if (ok == true) _c.restart(widget.setup);
  }

  /// Botón redondo sobre la línea central (salir, voz).
  Widget _centerButton({required String tooltip, required IconData icon, required VoidCallback onPressed}) {
    return Material(
      color: _pal.surfaceHigh,
      shape: CircleBorder(side: BorderSide(color: _pal.outline)),
      child: IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        icon: Icon(icon, color: _pal.textSecondary, size: 20),
        onPressed: onPressed,
      ),
    );
  }

  /// Tiempo que queda de la ronda de esta mesa (solo desde Mi mesa, con el
  /// reloj de la ronda en marcha y sin resultado).
  Widget? _roundClock() {
    final setup = widget.setup;
    final me = setup?.playerId;
    if (setup == null || me == null) return null;
    final tables = ref.watch(myTablesProvider(me)).value ?? const [];
    final i = tables.where((t) => t.matchId == setup.matchId).firstOrNull;
    if (i == null || i.timerStartedAt == null || i.score != null) return null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _pal.surfaceHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _pal.outline),
      ),
      child: RoundCountdown(start: i.timerStartedAt!, minutes: i.roundMinutes, pausedAt: i.timerPausedAt),
    );
  }

  /// Reproductor del botón de voz (uno para toda la pantalla).
  final _voice = AudioPlayer();

  Future<void> _playVoice([String asset = 'sounds/fak.mp3']) async {
    try {
      await _voice.stop();
      await _voice.play(AssetSource(asset));
    } catch (_) {
      // Sin sonido en este dispositivo: no pasa nada.
    }
  }

  // ───────────── Tema ─────────────

  /// Solo el tema: reiniciar, registro y salir tienen su botón a la vista.
  Future<void> _menu(int p) async {
    await _dialog<void>(
      p,
      (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final theme = ref.watch(duelThemeProvider);
          final pal = duelPalette(ref, ctx);
          return Theme(
            data: AppTheme.build(pal),
            child: AlertDialog(
              contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Tema de colores (se ve al momento).
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'TEMA',
                        style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: pal.textSecondary),
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        // Por defecto, el mismo tema de la app.
                        _ThemeSwatch(theme: null, selected: theme == null),
                        for (final t in DuelTheme.values) _ThemeSwatch(theme: t, selected: t == theme),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Registro de la partida (orientado hacia el lado [p]).
  Future<void> _log(int p) async {
    final m = ref.read(duelProvider);
    if (m == null) return;
    await _dialog<void>(
      p,
      (ctx) => Dialog(
        child: SizedBox(
          width: 420,
          height: MediaQuery.sizeOf(ctx).height * 0.6,
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _LogSheet(
              // Tocar una línea vuelve a ese momento del duelo.
              onGoTo: (i) {
                _act((m) => m.goTo(i));
                Navigator.of(ctx).pop();
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _half(DuelMatch m, int p, DateTime now) => _Half(
    match: m,
    player: p,
    now: now,
    onAct: _act,
    onCoin: () => _coin(p),
    onDice: () => _dice(p),
    onMenu: () => _menu(p),
    onLog: () => _log(p),
    // El giro de cada lado se recuerda en el teléfono (como el tema).
    onRotate: () => ref.read(duelTurnsProvider.notifier).rotate(p),
    // Al girar, los botones se quedan en su sitio: solo giran los LP, los
    // números y los iconos (para leerlos desde ese lado).
    turns: ref.read(duelTurnsProvider)[p] % 4,
  );

  @override
  Widget build(BuildContext context) {
    final m = ref.watch(duelProvider);
    _pal = duelPalette(ref, context);
    ref.watch(duelTurnsProvider);
    // (Otra partida en memoria: se ve la carga hasta abrir la de esta mesa.)
    if (m == null || m.matchId != widget.setup?.matchId) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final now = DateTime.now();
    // El teléfono en el centro de la mesa: el lado de arriba, girado para el
    // rival. Cada lado gira de 90 en 90° con su botón.
    return Theme(
      data: AppTheme.build(_pal),
      child: Scaffold(
        backgroundColor: _pal.background,
        body: SafeArea(
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: RotatedBox(quarterTurns: 2, child: _half(m, 1, now)),
                  ),
                  Divider(height: 2, thickness: 2, color: _pal.neon.withValues(alpha: 0.6)),
                  Expanded(
                    child: _half(m, 0, now),
                  ),
                ],
              ),
              // Salir siempre a la vista (en la web y en iPhone no hay botón
              // atrás): en el centro, sobre la línea entre los dos lados.
              Align(
                alignment: Alignment.center,
                // En teléfonos estrechos los botones se achican para caber.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _centerButton(
                      tooltip: 'Salir de la calculadora',
                      icon: Icons.close,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 10),
                    // Botón de voz: reproduce el grito de la comunidad.
                    _centerButton(
                      tooltip: 'Voz',
                      icon: Icons.record_voice_over_outlined,
                      onPressed: _playVoice,
                    ),
                    const SizedBox(width: 10),
                    // Grillos (6 s): para el silencio incómodo.
                    _centerButton(
                      tooltip: 'Grillos',
                      icon: Icons.bug_report_outlined,
                      onPressed: () => _playVoice('sounds/grillo.mp3'),
                    ),
                    const SizedBox(width: 10),
                    // Reiniciar (LP a 8000 y relojes a 0), con confirmación.
                    _centerButton(
                      tooltip: 'Reiniciar',
                      icon: Icons.restart_alt,
                      onPressed: () => _reset(0),
                    ),
                    // Tiempo de la ronda del torneo (desde Mi mesa).
                    if (_roundClock() case final clock?) ...[const SizedBox(width: 10), clock],
                  ],
                ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Muestra de un tema: tocarla lo aplica.
class _ThemeSwatch extends ConsumerWidget {
  const _ThemeSwatch({required this.theme, required this.selected});

  /// null: "Como la app".
  final DuelTheme? theme;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = theme?.palette ?? appPaletteNow(ref, context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => ref.read(duelThemeProvider.notifier).set(theme),
      child: Container(
        width: 74,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: p.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? p.neon : p.outline, width: selected ? 3 : 1),
        ),
        child: Column(
          children: [
            Text(
              '8000',
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: p.neon),
            ),
            Text(theme?.label ?? 'Como la app', style: TextStyle(fontSize: 11, color: p.textSecondary)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────── Lado de un jugador ─────────────────────────────

class _Half extends StatefulWidget {
  const _Half({
    required this.match,
    required this.player,
    required this.now,
    required this.onAct,
    required this.onCoin,
    required this.onDice,
    required this.onMenu,
    required this.onRotate,
    required this.onLog,
    this.turns = 0,
  });

  /// Cuartos de vuelta del contenido (botón girar).
  final int turns;

  final DuelMatch match;
  final int player;
  final DateTime now;
  final void Function(void Function(DuelMatch m)) onAct;
  final VoidCallback onCoin;
  final VoidCallback onDice;
  final VoidCallback onMenu;

  /// Girar este lado 90°.
  final VoidCallback onRotate;

  /// Registro de la partida.
  final VoidCallback onLog;

  @override
  State<_Half> createState() => _HalfState();
}

class _HalfState extends State<_Half> with SingleTickerProviderStateMixin {
  /// Animación de los LP al subir o bajar: cuentan hasta el valor nuevo, se
  /// tiñen de rojo (baja) o de verde (sube), laten y, al bajar, tiemblan.
  /// Vive en el estado del lado: también se ve al aplicar desde el teclado,
  /// que se cierra a la vez.
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..addListener(_tick);
  late double _from = m.lp[p].toDouble();
  late double _to = _from;

  double get _t => Curves.easeOutCubic.transform(_anim.value);

  /// LP que se ven ahora (durante la animación, entre el valor anterior y
  /// el nuevo).
  double get _shown => _from + (_to - _from) * _t;

  void _tick() => setState(() {});

  /// Gira el contenido con el lado (los botones no se mueven).
  Widget _r(Widget w) => widget.turns == 0 ? w : RotatedBox(quarterTurns: widget.turns, child: w);

  bool _keypad = false;
  String _typed = '';

  /// Se añaden los dos ceros a lo escrito (se quitan con el primer borrar).
  bool _zeros = true;

  /// Teclado para restar (1) o sumar (−1).
  int _mode = 1;

  /// Último cambio (−1800 / +500), visible unos segundos.
  int? _delta;
  Timer? _deltaTimer;

  DuelMatch get m => widget.match;
  int get p => widget.player;

  @override
  void didUpdateWidget(covariant _Half old) {
    super.didUpdateWidget(old);
    final before = old.match.lp[p];
    final after = m.lp[p];
    if (before != after) {
      _from = _shown;
      _to = after.toDouble();
      _anim.forward(from: 0);
      // Se suma a lo que ya se estaba viendo (varios cambios seguidos).
      _delta = (_delta ?? 0) + (after - before);
      _deltaTimer?.cancel();
      _deltaTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _delta = null);
      });
    }
  }

  @override
  void dispose() {
    _anim.dispose();
    _deltaTimer?.cancel();
    super.dispose();
  }

  void _apply(int sign) {
    final amount = typedAmount(_typed, zeros: _zeros);
    if (amount == null || amount == 0) return;
    widget.onAct((m) => m.damage(p, sign * amount));
    setState(() {
      _typed = '';
      _zeros = true;
      _keypad = false;
    });
  }

  void _type(String d) {
    if (_typed.length >= 5) return;
    setState(() => _typed += d);
  }

  void _backspace() {
    final (digits, zeros) = typedBackspace(_typed, zeros: _zeros);
    setState(() {
      _typed = digits;
      _zeros = zeros;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lp = m.lp[p];
    final active = m.active == p;
    // Los LP con el color del tema (en rojo a 0).
    final color = lp <= 0 ? _pal.loss : _pal.neon;
    // Diseño como "YGO Life Points Counter": marco con esquinas cortadas,
    // los LP en grande con la barra por segmentos, − ÷ + debajo y moneda y
    // dado al fondo; esquinas: opciones (temas), deshacer, girar y registro.
    // Desde el centro (arriba de este lado) hacia el borde del teléfono.
    return CustomPaint(
      painter: _FramePainter(line: _pal.outline, accent: _pal.neon, active: active),
      child: Container(
        color: active ? _pal.neon.withValues(alpha: 0.05) : null,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        // El teclado gira entero con el lado.
        child: _keypad ? _r(_keypadView()) : _mainView(lp, color),
      ),
    );
  }

  /// Lado de un jugador: en las cuatro esquinas, tema, deshacer, girar y
  /// registro (fijos: no se mueven al girar); en medio, el bloque que gira
  /// entero con el botón girar (LP, barra, − ÷ + y dado y moneda); en el
  /// borde, el reloj.
  Widget _mainView(int lp, Color color) => Column(
    children: [
      Expanded(
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: _r(_block(lp, color)),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              child: _BevelIcon(icon: Icons.palette_outlined, tooltip: 'Tema', onTap: widget.onMenu),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: Row(
                children: [
                  if (m.canRedo) ...[
                    _BevelIcon(icon: Icons.redo, tooltip: 'Ir adelante', onTap: () => widget.onAct((m) => m.redo())),
                    const SizedBox(width: 6),
                  ],
                  _BevelIcon(
                    icon: Icons.undo,
                    tooltip: 'Deshacer',
                    onTap: m.canUndo ? () => widget.onAct((m) => m.undo()) : null,
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              bottom: 0,
              child: _BevelIcon(
                icon: Icons.screen_rotation_alt_outlined,
                tooltip: 'Girar este lado 90°',
                onTap: widget.onRotate,
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: _BevelIcon(icon: Icons.receipt_long_outlined, tooltip: 'Registro', onTap: widget.onLog),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      // Reloj del turno y total (tocar: pasa el turno; mantener: pausa).
      // (De lado no cabe girado: solo se da la vuelta a 180°.)
      RotatedBox(
        quarterTurns: widget.turns == 2 ? 2 : 0,
        child: _Clocks(match: m, player: p, now: widget.now, onAct: widget.onAct),
      ),
    ],
  );

  /// El bloque que gira: desde el centro de la mesa, los LP (tocarlos abre
  /// el teclado para restar) con la barra, − ÷ + y dado y moneda.
  Widget _block(int lp, Color color) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      children: [
        Expanded(
          flex: 5,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _open(1),
            child: Column(
              children: [
                // Sin tapar los iconos de las esquinas.
                Expanded(
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 40), child: _lp(lp, color)),
                ),
                const SizedBox(height: 4),
                SizedBox(height: 12, child: _SegmentBar(lp: _shown.round(), empty: _pal.surfaceHighest)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // − ÷ +
        Expanded(
          flex: 4,
          child: Row(
            children: [
              Expanded(child: _BevelButton(onTap: () => _open(1), child: _sym('−'))),
              const SizedBox(width: 12),
              Expanded(child: _BevelButton(onTap: () => widget.onAct((m) => m.halve(p)), tooltip: 'La mitad', child: _sym('÷'))),
              const SizedBox(width: 12),
              Expanded(child: _BevelButton(onTap: () => _open(-1), child: _sym('+'))),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Dado y moneda (centrados: las esquinas son de los iconos fijos).
        Expanded(
          flex: 3,
          child: Row(
            children: [
              const Spacer(flex: 2),
              Expanded(flex: 3, child: _BevelButton(onTap: widget.onDice, tooltip: 'Dado', child: _icon(Icons.casino_outlined))),
              const SizedBox(width: 12),
              Expanded(flex: 3, child: _BevelButton(onTap: widget.onCoin, tooltip: 'Moneda', child: _icon(Icons.monetization_on_outlined))),
              const Spacer(flex: 2),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _sym(String t) => FittedBox(
    child: Text(t, style: TextStyle(fontSize: 44, fontWeight: FontWeight.w300, color: _pal.textSecondary, height: 1)),
  );

  Widget _icon(IconData i) => FittedBox(child: Icon(i, size: 40, color: _pal.textSecondary));

  /// Abre el teclado para restar (1) o sumar (−1).
  void _open(int mode) => setState(() {
    _mode = mode;
    _keypad = true;
    _typed = '';
    _zeros = true;
  });

  /// Los LP con el último cambio al lado. Al cambiar: cuentan hasta el
  /// valor nuevo, se tiñen (rojo al bajar, verde al subir), laten y, al
  /// bajar, tiemblan.
  Widget _lp(int lp, Color color) {
    final running = _anim.isAnimating;
    final t = _t;
    final down = _to < _from;
    final fade = running ? 1 - t : 0.0;
    final c = Color.lerp(color, down ? _pal.loss : _pal.win, fade) ?? color;
    final scale = running ? 1 + 0.10 * sin(pi * _anim.value) : 1.0;
    final shake = running && down ? sin(_anim.value * pi * 8) * 14 * fade : 0.0;
    return Center(
      child: KeyedSubtree(child:
        FittedBox(
          child: Transform.translate(
            offset: Offset(shake, 0),
            child: Transform.scale(
              scale: scale,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    '${_shown.round()}',
                    style: TextStyle(
                      fontSize: 200,
                      fontWeight: FontWeight.w900,
                      fontStyle: FontStyle.italic,
                      height: 1,
                      color: c,
                      shadows: _glow(c, 22 + 30 * fade),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (_delta != null && _delta != 0)
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: Text(
                        '${_delta! > 0 ? '+' : '−'}${_delta!.abs()}',
                        style: TextStyle(
                          fontSize: 60,
                          fontWeight: FontWeight.w900,
                          fontStyle: FontStyle.italic,
                          color: _delta! > 0 ? _pal.win : _pal.loss,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Teclado (tras tocar − o +): lo escrito con su signo, 1–9 y ← 0 =. "=" aplica (vacío, cierra); "←" borra (vacío,
  /// cierra; mantener: borra todo).
  Widget _keypadView() {
    final (typed, suffix) = typedPreview(_typed, zeros: _zeros);
    final minus = _mode == 1;
    final signColor = minus ? _pal.loss : _pal.neon;
    Widget key(Widget child, VoidCallback onTap, {VoidCallback? onLong, bool filled = false}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: _BevelButton(onTap: onTap, onLong: onLong, filled: filled, small: true, child: FittedBox(child: child)),
      ),
    );
    Widget digit(String d) => key(
      Text(d, style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: _pal.textPrimary)),
      () => _type(d),
    );
    return Column(
      children: [
        // Lo escrito con su signo (el "00" que se añade, en gris). Tocar el
        // signo cambia entre restar y sumar.
        SizedBox(
          height: 52,
          child: Row(
            children: [
              _BevelIcon(
                icon: Icons.close,
                tooltip: 'Cerrar',
                onTap: () => setState(() {
                  _keypad = false;
                  _typed = '';
                  _zeros = true;
                }),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _mode = -_mode),
                  child: FittedBox(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: minus ? '−' : '+', style: TextStyle(color: signColor)),
                          TextSpan(text: typed.isEmpty ? '0' : typed, style: TextStyle(color: signColor)),
                          TextSpan(text: suffix, style: TextStyle(color: _pal.textDisabled)),
                        ],
                      ),
                      style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 44),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(child: Row(children: [digit('1'), digit('2'), digit('3')])),
        Expanded(child: Row(children: [digit('4'), digit('5'), digit('6')])),
        Expanded(child: Row(children: [digit('7'), digit('8'), digit('9')])),
        Expanded(
          child: Row(
            children: [
              key(
                Icon(Icons.arrow_back, color: _pal.textPrimary),
                () => _typed.isEmpty
                    ? setState(() {
                        _keypad = false;
                        _zeros = true;
                      })
                    : _backspace(),
                onLong: () => setState(() {
                  _typed = '';
                  _zeros = true;
                }),
                filled: true,
              ),
              digit('0'),
              key(
                Text('=', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _pal.onAccent)),
                () => _typed.isEmpty
                    ? setState(() {
                        _keypad = false;
                        _zeros = true;
                      })
                    : _apply(_mode),
                filled: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Botón con dos esquinas cortadas (como "YGO Life Points Counter").
class _BevelButton extends StatelessWidget {
  const _BevelButton({required this.child, required this.onTap, this.onLong, this.tooltip, this.filled = false, this.small = false});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLong;
  final String? tooltip;

  /// Relleno con el acento (el "=" y el borrar del teclado).
  final bool filled;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final cut = Radius.circular(small ? 8 : 16);
    final shape = BeveledRectangleBorder(
      borderRadius: BorderRadius.only(topRight: cut, bottomLeft: cut),
      side: BorderSide(color: filled ? Colors.transparent : _pal.outline, width: 1.4),
    );
    final b = Material(
      color: filled ? _pal.neon.withValues(alpha: 0.85) : _pal.surfaceHigh,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLong,
        child: Padding(padding: EdgeInsets.all(small ? 6 : 10), child: Center(child: child)),
      ),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// Botón pequeño de esquina (opciones, deshacer, girar, registro).
class _BevelIcon extends StatelessWidget {
  const _BevelIcon({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: SizedBox(
      width: 40,
      height: 40,
      child: Material(
        color: _pal.surfaceHigh,
        shape: BeveledRectangleBorder(
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(10), bottomRight: Radius.circular(10)),
          side: BorderSide(color: _pal.outline, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Icon(icon, size: 20, color: onTap == null ? _pal.textDisabled : _pal.textSecondary),
        ),
      ),
    ),
  );
}

/// Barra de LP por segmentos inclinados: llena según los LP (de 8000 a 0),
/// con la escala de colores de siempre.
class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.lp, required this.empty});

  final int lp;
  final Color empty;

  @override
  Widget build(BuildContext context) => Center(
    child: FractionallySizedBox(
      widthFactor: 0.7,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SegmentsPainter(fill: (lp / kStartLp).clamp(0, 1).toDouble(), color: lifeBarColor(lp), empty: empty),
      ),
    ),
  );
}

class _SegmentsPainter extends CustomPainter {
  _SegmentsPainter({required this.fill, required this.color, required this.empty});

  final double fill;
  final Color color;
  final Color empty;
  static const n = 20;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = size.width * 0.012;
    final w = (size.width - gap * (n - 1)) / n;
    final on = (fill * n).ceil();
    final skew = size.height * 0.45;
    for (var i = 0; i < n; i++) {
      final x = i * (w + gap);
      final path = Path()
        ..moveTo(x + skew, 0)
        ..lineTo(x + w, 0)
        ..lineTo(x + w - skew, size.height)
        ..lineTo(x, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = i < on && fill > 0 ? color : empty);
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentsPainter old) => old.fill != fill || old.color != color || old.empty != empty;
}

/// Marco de cada lado: líneas finas con las esquinas cortadas y dos marcas
/// del color del tema a los lados.
class _FramePainter extends CustomPainter {
  _FramePainter({required this.line, required this.accent, required this.active});

  final Color line;
  final Color accent;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 4.0, cut = 22.0;
    final r = Rect.fromLTWH(inset, inset, size.width - 2 * inset, size.height - 2 * inset);
    final frame = Path()
      ..moveTo(r.left + cut, r.top)
      ..lineTo(r.right - cut, r.top)
      ..lineTo(r.right, r.top + cut)
      ..lineTo(r.right, r.bottom - cut)
      ..lineTo(r.right - cut, r.bottom)
      ..lineTo(r.left + cut, r.bottom)
      ..lineTo(r.left, r.bottom - cut)
      ..lineTo(r.left, r.top + cut)
      ..close();
    canvas.drawPath(
        frame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = line.withValues(alpha: 0.8));
    // Marcas a los lados (más vivas en el turno de este jugador).
    final mark = Paint()
      ..strokeWidth = 3
      ..color = accent.withValues(alpha: active ? 0.9 : 0.45);
    final h = r.height * 0.18;
    canvas.drawLine(Offset(r.left, r.center.dy - h / 2), Offset(r.left, r.center.dy + h / 2), mark);
    canvas.drawLine(Offset(r.right, r.center.dy - h / 2), Offset(r.right, r.center.dy + h / 2), mark);
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.line != line || old.accent != accent || old.active != active;
}

/// Relojes de un jugador: el de su turno (vuelve a 0 en cada turno) y su
/// total de la partida. Tocar: si es su turno, lo pasa al rival; si no,
/// empieza a correr el suyo. Mantener pulsado: pausa.
class _Clocks extends StatelessWidget {
  const _Clocks({required this.match, required this.player, required this.now, required this.onAct});

  final DuelMatch match;
  final int player;
  final DateTime now;
  final void Function(void Function(DuelMatch m)) onAct;

  @override
  Widget build(BuildContext context) {
    final m = match;
    final active = m.active == player;
    // Antes de empezar el duelo: el que empieza toca su reloj.
    final start = m.turn == 0 && !m.clockRunning;
    final fg = active ? _pal.background : _pal.textSecondary;
    final tabular = const [FontFeature.tabularFigures()];
    return Material(
      color: active ? _pal.neon : _pal.surfaceHighest,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: m.matchOver ? null : () => onAct((m) => active ? m.passTurn() : m.startClock(player)),
        onLongPress: active ? () => onAct((m) => m.pauseClock()) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          child: start
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.play_arrow, size: 20, color: fg),
                    Text(
                      'Empiezo yo',
                      style: TextStyle(fontWeight: FontWeight.w900, color: fg),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(active ? Icons.timer : Icons.pause, size: 18, color: fg),
                    const SizedBox(width: 4),
                    // Tiempo de este turno (grande) y total de la partida.
                    Text(
                      // Fuera de su turno, a 0 (en pausa durante su turno, el que lleva).
                      formatClock(
                        active || (!m.clockRunning && m.lastActive == player)
                            ? m.turnElapsed(player, now)
                            : Duration.zero,
                      ),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: fg, fontFeatures: tabular),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Total ${formatClock(m.elapsed(player, now))}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg, fontFeatures: tabular),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ───────────────────────────── Registro ─────────────────────────────

class _LogSheet extends ConsumerWidget {
  const _LogSheet({required this.onGoTo});

  /// Volver al momento de la línea (posición en registro + deshecho).
  final ValueChanged<int> onGoTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(duelProvider);
    if (m == null) return const SizedBox.shrink();
    // Lo hecho y, encima, lo deshecho (se puede recuperar con "ir adelante"
    // o tocándolo). Lo más reciente arriba.
    final all = [...m.log, ...m.future];
    final now = m.log.length - 1;
    String hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text('REGISTRO DE LA PARTIDA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Toca una línea para volver a ese momento del duelo. Con la flecha de ir adelante vuelves a como '
            'estaba; si haces otra operación, ya no.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: _pal.textSecondary),
          ),
        ),
        Expanded(
          child: all.isEmpty
              ? const EmptyState(icon: Icons.receipt_long_outlined, title: 'Sin cambios todavía')
              : ListView.builder(
                  itemCount: all.length,
                  itemBuilder: (_, k) {
                    final i = all.length - 1 - k;
                    final e = all[i];
                    final undone = i > now;
                    final current = i == now;
                    final can = !current && m.canGoTo(i);
                    final who = e.player == null ? '' : '${m.names[e.player!]} · ';
                    final lp = e.kind == 'lp' && e.from != null && e.to != null;
                    final delta = lp ? e.to! - e.from! : 0;
                    final dim = undone ? _pal.textDisabled : null;
                    return ListTile(
                      dense: true,
                      selected: current,
                      selectedTileColor: _pal.neon.withValues(alpha: 0.08),
                      onTap: can ? () => onGoTo(i) : null,
                      leading: Icon(switch (e.kind) {
                        'coin' => Icons.monetization_on_outlined,
                        'dice' => Icons.casino_outlined,
                        'game' => Icons.emoji_events_outlined,
                        'turn' => Icons.play_arrow,
                        _ => delta >= 0 ? Icons.add_circle_outline : Icons.remove_circle_outline,
                      }, color: dim ?? (lp ? (delta >= 0 ? _pal.neon : _pal.loss) : _pal.textSecondary)),
                      title: Text(
                        lp ? '$who${e.from} → ${e.to}' : '$who${e.text}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: dim,
                          decoration: undone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      subtitle: !lp && !current && !undone
                          ? null
                          : Text(
                              [
                                if (lp) e.text,
                                if (current) 'Ahora',
                                if (undone) 'Deshecho · toca para volver',
                              ].join(' · '),
                              style: TextStyle(fontSize: 12, color: current ? _pal.neon : _pal.textSecondary),
                            ),
                      trailing: Text(
                        'D${e.game} · ${hm(e.at)}',
                        style: TextStyle(fontSize: 12, color: _pal.textSecondary),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Colores de la app ahora mismo (tema de Ajustes → Apariencia y modo claro
/// u oscuro), para la calculadora cuando sigue el tema de la app.
AppPalette appPaletteNow(WidgetRef ref, BuildContext context) {
  final colors = ref.watch(colorThemeProvider);
  final dark = switch (ref.watch(themeModeProvider)) {
    ThemeMode.dark => true,
    ThemeMode.light => false,
    ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
  };
  return dark ? colors.dark : colors.light;
}

/// Colores de la calculadora: su tema propio o, por defecto, el de la app.
AppPalette duelPalette(WidgetRef ref, BuildContext context) =>
    ref.watch(duelThemeProvider)?.palette ?? appPaletteNow(ref, context);
