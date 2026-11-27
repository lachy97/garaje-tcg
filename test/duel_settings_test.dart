import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/features/duel/application/duel_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('calculadora: el giro de cada lado se recuerda', () async {
    SharedPreferences.setMockInitialValues({});
    var c = ProviderContainer();
    expect(c.read(duelTurnsProvider), [0, 0]);
    await c.read(duelTurnsProvider.notifier).rotate(0);
    await c.read(duelTurnsProvider.notifier).rotate(1);
    await c.read(duelTurnsProvider.notifier).rotate(1);
    expect(c.read(duelTurnsProvider), [1, 2]);
    c.dispose();

    // Al volver a abrir la app.
    c = ProviderContainer();
    c.read(duelTurnsProvider);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(duelTurnsProvider), [1, 2]);
    // Cuatro toques: vuelta completa.
    for (var i = 0; i < 3; i++) {
      await c.read(duelTurnsProvider.notifier).rotate(0);
    }
    expect(c.read(duelTurnsProvider)[0], 0);
    c.dispose();
  });
}
