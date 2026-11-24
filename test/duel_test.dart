import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/features/duel/domain/duel.dart';

void main() {
  test('teclado: autocompleta con 00 hasta 4 cifras', () {
    expect(typedAmount(''), isNull);
    expect(typedAmount('5'), 500);
    expect(typedAmount('18'), 1800);
    expect(typedAmount('99'), 9900);
    expect(typedAmount('150'), 150);
    expect(typedAmount('050'), 50);
    expect(typedAmount('1800'), 1800);
    expect(typedAmount('12000'), 12000);
    expect(typedPreview('18'), ('18', '00'));
    expect(typedPreview('180'), ('180', ''));
  });

  test('LP: daño, curación, mitad, no baja de 0, deshacer y rehacer', () {
    final m = DuelMatch(names: ['Yo', 'Rival']);
    m.damage(1, 1800);
    m.damage(1, -500);
    expect(m.lp, [8000, 6700]);
    m.halve(1);
    expect(m.lp[1], 3350);
    m.halve(0);
    m.halve(0);
    m.halve(0);
    m.halve(0);
    m.halve(0);
    m.halve(0);
    expect(m.lp[0], 125, reason: '8000 → … → 250 → 125');
    m.halve(0);
    expect(m.lp[0], 63, reason: 'impar: redondea hacia arriba');
    m.damage(1, 9999);
    expect(m.lp[1], 0);
    expect(m.loserAtZero, 1);
    m.undo();
    expect(m.lp[1], 3350);
    expect(m.log.last.text, '½');
    m.redo();
    expect(m.lp[1], 0);
    expect(m.log.last.to, 0);
    m.undo();
    m.damage(1, 100); // rehacer se pierde con un cambio nuevo
    expect(m.canRedo, isFalse);
  });

  test('reloj de ajedrez: solo corre el del que juega; tiempos por duelo', () {
    final t0 = DateTime(2026, 11, 16, 15);
    final m = DuelMatch(names: ['Yo', 'Rival']);
    m.startClock(0, now: t0);
    expect(m.turn, 1);
    m.passTurn(now: t0.add(const Duration(minutes: 3)));
    m.passTurn(now: t0.add(const Duration(minutes: 5)));
    final now = t0.add(const Duration(minutes: 6));
    expect(m.elapsed(0, now), const Duration(minutes: 4));
    expect(m.elapsed(1, now), const Duration(minutes: 2));
    expect(m.turn, 3);
    m.pauseClock(now: now);
    expect(m.elapsed(0, now.add(const Duration(hours: 1))), const Duration(minutes: 4), reason: 'en pausa no corre');

    m.endGame(0, now: now);
    expect(m.gameClockMs.single, [240000, 120000]);
    m.nextGame();
    expect(m.lp, [kStartLp, kStartLp]);
    expect(m.turn, 0);
    m.startClock(1, now: now);
    m.endGame(1, now: now.add(const Duration(minutes: 10)));
    expect(m.gameClockMs.last, [0, 600000]);
    expect(m.elapsed(1, now), const Duration(minutes: 12));
  });

  test('partida al mejor de 3 y marcador para reportar', () {
    final m = DuelMatch(names: ['Yo', 'Rival'], iAmP1: false);
    m.endGame(0);
    m.nextGame();
    m.endGame(1);
    expect(m.matchOver, isFalse);
    m.nextGame();
    m.endGame(0);
    expect(m.matchOver, isTrue);
    expect(m.score, (2, 0, 1));
    expect(m.reportScore(), (1, 0, 2), reason: 'yo no soy el jugador 1: se da la vuelta');

    final t = DuelMatch(names: ['A', 'B'], topCut: true)
      ..endGame(-1)
      ..nextGame()
      ..endGame(0)
      ..nextGame()
      ..endGame(1);
    expect(t.reportScore(), isNull, reason: 'en el Top no hay empates');
  });

  test('se guarda y se recupera igual (JSON)', () {
    final t0 = DateTime(2026, 11, 16, 15);
    final m = DuelMatch(names: ['Yo', 'Rival'], tournamentId: 't', matchId: 'm');
    m.startClock(0, now: t0);
    m.damage(1, 2000, now: t0);
    m.note('Moneda: cara', kind: 'coin');
    final c = m.copy();
    expect(c.lp, [8000, 6000]);
    expect(c.active, 0);
    expect(c.runningSince, t0);
    expect(c.log.map((e) => e.text), m.log.map((e) => e.text));
    expect(c.matchId, 'm');
    c.undo();
    expect(c.lp[1], 8000);
  });

  test('teclado: borrar con los 00 puestos quita los ceros, no la cifra', () {
    // "30" → 3000; borrar → 30.
    var (d, z) = typedBackspace('30');
    expect((d, z), ('30', false));
    expect(typedAmount(d, zeros: z), 30);
    expect(typedPreview(d, zeros: z), ('30', ''));
    // Otra vez: ya quita la cifra.
    (d, z) = typedBackspace(d, zeros: z);
    expect((d, z), ('3', false));
    expect(typedAmount(d, zeros: z), 3);
    // Vacío: la siguiente cantidad vuelve a llevar los ceros.
    (d, z) = typedBackspace(d, zeros: z);
    expect((d, z), ('', true));
    expect(typedAmount('7', zeros: z), 700);
    // Con 3 cifras no hay ceros: borra la cifra.
    expect(typedBackspace('150'), ('15', true));
  });

  test('reloj del turno: vuelve a 0 en cada turno y sigue tras una pausa', () {
    final t0 = DateTime(2026, 11, 20, 15);
    final m = DuelMatch(names: ['Yo', 'Rival']);
    m.startClock(0, now: t0);
    final t1 = t0.add(const Duration(minutes: 2));
    expect(m.turnElapsed(0, t1), const Duration(minutes: 2));
    m.pauseClock(now: t1);
    // Reanuda el mismo jugador: su turno sigue (2 + 1 min).
    m.startClock(0, now: t1.add(const Duration(minutes: 5)));
    final t2 = t1.add(const Duration(minutes: 6));
    expect(m.turnElapsed(0, t2), const Duration(minutes: 3));
    expect(m.turn, 1);
    m.passTurn(now: t2);
    expect(m.turnElapsed(1, t2.add(const Duration(seconds: 40))), const Duration(seconds: 40));
    m.passTurn(now: t2.add(const Duration(seconds: 40)));
    // Nuevo turno del jugador 0: desde 0; su total sigue sumando.
    final t3 = t2.add(const Duration(seconds: 50));
    expect(m.turnElapsed(0, t3), const Duration(seconds: 10));
    expect(m.elapsed(0, t3), const Duration(minutes: 3, seconds: 10));
    expect(m.turn, 3);
  });

  test('registro: volver a un momento, rehacer y perderlo al operar', () {
    final m = DuelMatch(names: ['Yo', 'Rival']);
    m.damage(1, 1000); // 0: 7000
    m.note('Moneda: cara', kind: 'coin'); // 1
    m.damage(1, 2000); // 2: 5000
    m.damage(0, 500); // 3: Yo 7500
    expect(m.canGoTo(0), isTrue);

    // Tocar la moneda (línea 1): como estaba justo después (7000, la moneda).
    m.goTo(1);
    expect(m.lp, [8000, 7000]);
    expect(m.log.length, 2);
    expect(m.future.map((e) => e.to), [5000, 7500]);

    // Hacia delante con rehacer, o tocando una línea deshecha.
    m.redo();
    expect(m.lp, [8000, 5000]);
    m.goTo(3);
    expect(m.lp, [7500, 5000]);
    expect(m.future, isEmpty);

    // Volver al principio y operar: lo deshecho se pierde.
    m.goTo(0);
    expect(m.lp, [8000, 7000]);
    m.damage(0, 100);
    expect(m.canRedo, isFalse);
    expect(m.future, isEmpty);
    expect(m.lp, [7900, 7000]);

    // Moneda o dado también cuentan como operación.
    m.goTo(0);
    expect(m.canRedo, isTrue);
    m.note('Dado: 3', kind: 'dice');
    expect(m.canRedo, isFalse);
  });

  test('registro: no se vuelve a duelos ya cerrados', () {
    final m = DuelMatch(names: ['Yo', 'Rival']);
    m.damage(1, 8000);
    m.endGame(0);
    m.nextGame();
    m.damage(0, 1000);
    expect(m.canGoTo(0), isFalse);
    expect(m.canGoTo(1), isTrue, reason: 'fin del duelo 1: LP a 8000');
    m.goTo(1);
    expect(m.lp, [8000, 8000]);
  });
}
