import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garaje_tcg/core/db/app_database.dart';
import 'package:garaje_tcg/core/sync/data_fixes.dart';
import 'package:garaje_tcg/features/tournaments/application/tournament_service.dart';
import 'package:garaje_tcg/features/tournaments/domain/game_score.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('Chain-Blackwing: inscripción y partidas de Lachy Lawton del 08/11', () async {
    final AppDatabase db;
    try {
      db = AppDatabase(NativeDatabase.memory());
      await db.customSelect('SELECT 1').get();
    } catch (e) {
      stderr.writeln('SQLite no disponible, prueba omitida: $e');
      return;
    }
    final s = TournamentService(db);
    final lachy = await db.playersDao.create(nickname: 'Lachy Lawton');
    final others = [for (var i = 1; i <= 3; i++) await db.playersDao.create(nickname: 'J$i')];
    final t = await db.tournamentsDao.createTournament(
        name: 'Torneo', date: DateTime(2026, 11, 8, 14), swissRounds: 2, topCutSize: 0);
    await db.tournamentsDao.registerPlayer(t.id, lachy.id, deckName: 'Blackwing');
    for (final p in others) {
      await db.tournamentsDao.registerPlayer(t.id, p.id);
    }
    await s.generateNextSwissRound(t.id);
    for (final m in await db.tournamentsDao.matchesOfTournament(t.id)) {
      if (!m.isBye) await s.reportScore(m.id, const GameScore(2, 0, 0));
    }

    expect(await fixChainBlackwing(db), isTrue);
    final reg = await (db.select(db.tournamentPlayers)
          ..where((r) => r.tournamentId.equals(t.id) & r.playerId.equals(lachy.id)))
        .getSingle();
    final deck = await db.decksDao.getById(reg.deckId!);
    expect(deck!.name, 'Chain-Blackwing');
    expect(deck.imagePath, 'assets/decks/chain_blackwing.webp');
    for (final m in await db.tournamentsDao.matchesOfTournament(t.id)) {
      if (m.player1Id == lachy.id) expect(m.deck1Id, deck.id);
      if (m.player2Id == lachy.id) expect(m.deck2Id, deck.id);
    }
    // Una sola vez.
    await applyDataFixes(db);
    final mark = await db.customSelect("SELECT v FROM sync_state WHERE k LIKE 'fix:%'").get();
    expect(mark.length, 1);
    await db.close();
  });
}
