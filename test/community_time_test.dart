import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/time/community_time.dart';

/// Hora de referencia (20/12/2026): la del servidor y la de pared de Cuba,
/// sin depender del reloj ni de la zona horaria del teléfono.
void main() {
  test('reglas de Cuba: verano, invierno y la excepción 2026-2027', () {
    expect(communityOffset(DateTime.utc(2026, 7, 1, 12)), const Duration(hours: -4));
    expect(communityOffset(DateTime.utc(2026, 1, 10, 12)), const Duration(hours: -5));
    // En noviembre de 2026 no se atrasó la hora: sigue UTC-4.
    expect(communityOffset(DateTime.utc(2026, 12, 20, 12)), const Duration(hours: -4));
    expect(communityOffset(DateTime.utc(2027, 2, 1, 12)), const Duration(hours: -4));
    // Vuelve a UTC-5 el 7/11/2027.
    expect(communityOffset(DateTime.utc(2027, 12, 1, 12)), const Duration(hours: -5));
    // Cambio de marzo de 2026 (domingo 8, 00:00 de Cuba = 05:00 UTC).
    expect(communityOffset(DateTime.utc(2026, 3, 8, 4, 59)), const Duration(hours: -5));
    expect(communityOffset(DateTime.utc(2026, 3, 8, 5)), const Duration(hours: -4));
  });

  test('hora de pared ↔ instante', () {
    // 11:00 del 20/12/2026 en Cuba = 15:00 UTC.
    expect(communityWallToInstant(DateTime.utc(2026, 12, 20, 11)), DateTime.utc(2026, 12, 20, 15));
    expect(communityWall(DateTime.utc(2026, 12, 20, 15)), DateTime.utc(2026, 12, 20, 11));
    expect(communityWallToInstant(DateTime.utc(2026, 1, 10, 14)), DateTime.utc(2026, 1, 10, 19));
    // Del servidor: los números escritos, sin importar la zona guardada.
    expect(parseCommunityWall('2026-11-29T11:00:00.000 -05:00'), DateTime.utc(2026, 11, 29, 11));
    expect(parseCommunityWall('2026-12-20T14:00:00.000Z'), DateTime.utc(2026, 12, 20, 14));
    expect(parseCommunityWall('basura'), isNull);
  });

  test('la hora del servidor manda sobre el reloj del teléfono', () {
    final sent = DateTime.now();
    final received = sent.add(const Duration(milliseconds: 200));
    // El servidor va una hora por detrás del teléfono (teléfono adelantado a mano).
    final server = sent.add(const Duration(milliseconds: 100)).subtract(const Duration(hours: 1));
    AppClock.observe(server.millisecondsSinceEpoch, sent, received);
    expect((AppClock.offset + const Duration(hours: 1)).abs() < const Duration(seconds: 1), isTrue);
    expect(appNow().difference(DateTime.now().toUtc()).inMinutes, -60);
    AppClock.setOffsetForTest(Duration.zero);
  });
}
