import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/features/account/link_warning.dart';

/// Vincular una cuenta a una ficha con torneos pide confirmar que es la
/// misma persona (14/12: el Marlon nuevo quedó en la ficha de otro Marlon).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('texto del historial', () {
    expect(historyLabel(null), 'Sin torneos');
    expect(historyLabel((tournaments: 1, last: null)), '1 torneo');
    expect(historyLabel((tournaments: 3, last: DateTime(2026, 11, 11))), '3 torneos · último 11/11/26');
  });

  testWidgets('avisa solo si la ficha ya jugó', (tester) async {
    late AppDatabase db;
    try {
      db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return;
    }
    addTearDown(() => tester.runAsync(db.close));
    late Player nuevo, viejo;
    await tester.runAsync(() async {
      nuevo = await db.playersDao.create(nickname: 'Nuevo');
      viejo = await db.playersDao.create(nickname: 'Marlon');
      await db.customStatement('PRAGMA foreign_keys = OFF');
      // Fila con lo mínimo: las columnas obligatorias sin valor por defecto.
      Future<void> insert(String t, Map<String, Object> values) async {
        final cols = await db.customSelect('PRAGMA table_info($t)').get();
        final row = <String, Object>{
          for (final c in cols)
            if (c.read<int>('notnull') == 1 && c.read<String?>('dflt_value') == null)
              c.read<String>('name'): c.read<String>('type').toUpperCase().contains('INT') ? 1 : 'x',
          ...values,
        };
        await db.customStatement(
            'INSERT INTO $t (${row.keys.join(', ')}) VALUES (${List.filled(row.length, '?').join(', ')})',
            row.values.toList());
      }

      await insert('tournaments', {'id': 't1', 'date': '2026-11-11T14:00:00.000'});
      await insert('tournament_players', {'id': 'tp1', 'tournament_id': 't1', 'player_id': viejo.id});
    });

    bool? result;
    Future<void> tap(Player p) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await confirmLinkHistory(context, db,
                playerId: p.id, playerName: p.nickname, accountLabel: '@marlon'),
            child: const Text('vincular'),
          ),
        ),
      ));
      result = null;
      await tester.tap(find.text('vincular'));
      for (var i = 0; i < 20 && result == null && find.byType(AlertDialog).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    await tap(nuevo);
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, isTrue);

    await tap(viejo);
    expect(find.text('¿Es la misma persona?'), findsOneWidget);
    expect(find.textContaining('1 torneo · último 11/11/26'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
