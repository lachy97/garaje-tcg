import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/core/db/database_provider.dart';
import 'package:garaje_tcg/features/decklists/data/card_images.dart';
import 'package:garaje_tcg/features/decklists/data/my_decks.dart';
import 'package:garaje_tcg/features/decklists/domain/card_db.dart';
import 'package:garaje_tcg/features/decklists/domain/deck_list.dart';
import 'package:garaje_tcg/features/decklists/presentation/my_decks_tab.dart';

/// "Mis listas" (16/12): las listas guardadas en el perfil del jugador.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('el borrador guarda todo lo de la lista', () {
    final d = MyDeckDraft(
      id: 'x',
      name: 'Blackwing v2',
      deckId: 'd1',
      cards: DeckCards(main: [1, 1, 2], extra: [9], side: [3]),
      featured: 2,
      notes: 'anti Frog',
    );
    final back = MyDeckDraft.fromBody(d.toBody());
    expect(back.id, 'x');
    expect(back.name, 'Blackwing v2');
    expect(back.deckId, 'd1');
    expect(back.cards.main, [1, 1, 2]);
    expect(back.cards.extra, [9]);
    expect(back.cards.side, [3]);
    expect(back.featured, 2);
    expect(back.notes, 'anti Frog');
    // Lista nueva: sin id.
    expect(MyDeckDraft(name: 'n', cards: DeckCards()).toBody().containsKey('id'), isFalse);
  });

  testWidgets('se ven solo las del jugador, la última editada primero', (tester) async {
    late AppDatabase db;
    try {
      db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return;
    }
    await tester.runAsync(() async {
      Future<void> add(String id, String player, String name, DateTime at, {bool deleted = false}) =>
          db.into(db.playerDecks).insert(PlayerDecksCompanion.insert(
                id: Value(id),
                playerId: player,
                name: name,
                mainDeck: const Value('1,1,2'),
                updatedAt: Value(at),
                deletedAt: Value(deleted ? at : null),
              ));
      await add('a', 'p1', 'Vieja', DateTime(2026, 12, 1));
      await add('b', 'p1', 'Nueva', DateTime(2026, 12, 10));
      await add('c', 'p2', 'De otro', DateTime(2026, 12, 11));
      await add('d', 'p1', 'Borrada', DateTime(2026, 12, 12), deleted: true);
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: const MaterialApp(
        home: Scaffold(body: MyDecksTab(playerId: 'p1', playerName: 'Ana', editable: true)),
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.textContaining('2 de $kMaxMyDecks'), findsOneWidget);
    expect(find.text('Nueva'), findsWidgets); // botón y lista
    expect(find.text('Vieja'), findsOneWidget);
    expect(find.text('De otro'), findsNothing);
    expect(find.text('Borrada'), findsNothing);
    final nueva = tester.getTopLeft(find.text('Main 3').first);
    expect(nueva, isNotNull);
    expect(tester.getTopLeft(find.text('Vieja')).dy > tester.getTopLeft(find.text('Nueva').last).dy, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('elegir el mazo en una lista nueva y guardar no dice "Elige el mazo" (17/12)', (tester) async {
    late AppDatabase db;
    try {
      db = AppDatabase(NativeDatabase.memory());
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return;
    }
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        cardDbProvider.overrideWith((ref) async => CardDb([
              const YgoCard(id: 1, name: 'Carta Uno', frame: 'effect', limit: 3),
            ])),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => openMyDeckEditor(context, ref,
                  playerId: 'p1',
                  playerName: 'Ana',
                  start: MyDeckDraft(name: '', cards: DeckCards(main: [1, 1, 1]))),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await settle();
    await tester.tap(find.text('Elegir mazo *'));
    await settle();
    await tester.tap(find.text('Blackwing').first);
    await settle();
    expect(find.text('Elegir mazo *'), findsNothing);
    expect(find.text('Blackwing'), findsWidgets);
    await tester.tap(find.text('Guardar'));
    await settle();
    expect(find.text('Elige el mazo de la lista.'), findsNothing);
    // Sin servidor en la prueba: no se puede guardar (y queda el borrador).
    expect(find.textContaining('Necesitas conexión'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
