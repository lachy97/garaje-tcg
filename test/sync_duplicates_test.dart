import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/core/sync/sync_service.dart';

/// Al bajar un mazo con el mismo nombre que otro de aquí, se queda el más
/// antiguo (13/12: una base nueva subió el catálogo con ids nuevos y en los
/// demás teléfonos los mazos de los torneos desaparecían).
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  Future<AppDatabase?> open() async {
    try {
      final db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
      return db;
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return null;
    }
  }

  Future<String> deckId(AppDatabase db, String norm) async => (await db
          .customSelect('SELECT id FROM decks WHERE normalized_name = ?', variables: [Variable(norm)])
          .getSingle())
      .read<String>('id');

  test('un duplicado más nuevo que llega se descarta', () async {
    final db = await open();
    if (db == null) return;
    addTearDown(db.close);
    final mine = await deckId(db, 'blackwing');
    // Copia creada después (id UUID v7 mayor).
    final skip = await keepOlderRow(db, 'decks', 'ffffffff-ffff-7fff-bfff-ffffffffffff',
        {'game': 'ygo', 'normalized_name': 'blackwing'});
    expect(skip, isTrue);
    expect(await deckId(db, 'blackwing'), mine);
  });

  test('uno más antiguo reemplaza al de aquí y se lleva sus referencias', () async {
    final db = await open();
    if (db == null) return;
    addTearDown(db.close);
    final mine = await deckId(db, 'blackwing');
    final p = await db.playersDao.create(nickname: 'Ana');
    const older = '00000000-0000-7000-8000-000000000000';
    // Una partida de aquí que usa el mazo.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
        "INSERT INTO tournament_players (id, tournament_id, player_id, deck_id, created_at, updated_at) "
        "VALUES ('tp1', 't1', ?, ?, '2026-12-13T00:00:00.000', '2026-12-13T00:00:00.000')",
        [p.id, mine]);
    final skip = await keepOlderRow(db, 'decks', older, {'game': 'ygo', 'normalized_name': 'blackwing'});
    expect(skip, isFalse);
    final left = await db.customSelect('SELECT COUNT(*) AS n FROM decks WHERE id = ?', variables: [Variable(mine)]).getSingle();
    expect(left.read<int>('n'), 0);
    final tp = await db.customSelect("SELECT deck_id FROM tournament_players WHERE id = 'tp1'").getSingle();
    expect(tp.read<String>('deck_id'), older);
    final queued = await db.customSelect('SELECT COUNT(*) AS n FROM sync_outbox WHERE tbl = ? AND row_id = ?',
        variables: [Variable('decks'), Variable(mine)]).getSingle();
    expect(queued.read<int>('n'), 0);
  });

  test('escala de puntos: no se duplica', () async {
    final db = await open();
    if (db == null) return;
    addTearDown(db.close);
    final skip = await keepOlderRow(db, 'points_scale_entries', 'ffffffff-ffff-7fff-bfff-ffffffffffff',
        {'top_cut_size': 8, 'position_from': 1});
    expect(skip, isTrue);
  });
}
