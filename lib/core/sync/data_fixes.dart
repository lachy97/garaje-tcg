import 'package:drift/drift.dart';

import '../db/app_database.dart';
import '../utils/deck_photo.dart';

/// Correcciones puntuales de datos ya jugados. Las hace el teléfono del
/// organizador (o del administrador) antes de subir sus cambios, así llegan a
/// todos por la sincronización. Cada una se hace una sola vez (marca en
/// `sync_state`) y no hace nada si los datos ya están bien.
Future<void> applyDataFixes(AppDatabase db) async {
  await _once(db, 'fix:2026-11-08:chain-blackwing', () => fixChainBlackwing(db));
  // Fotos propias de mazo que solo estaban en este teléfono: a la base.
  try {
    await embedLocalDeckPhotos(db);
  } catch (_) {}
}

Future<void> _once(AppDatabase db, String key, Future<bool> Function() fix) async {
  final done = await db
      .customSelect('SELECT v FROM sync_state WHERE k = ?', variables: [Variable.withString(key)])
      .getSingleOrNull();
  if (done != null) return;
  try {
    // false = aún no están los datos en este teléfono: se reintenta luego.
    if (!await fix()) return;
  } catch (_) {
    // Temporada cerrada u otro impedimento: no se insiste.
  }
  await db.customStatement('INSERT OR REPLACE INTO sync_state (k, v) VALUES (?, ?)', [key, '1']);
}

/// Torneo del 08/11/2026: Lachy Lawton jugó con **Chain-Blackwing** (mazo
/// nuevo del catálogo). Cambia su inscripción y el mazo de todas sus partidas
/// de ese torneo. Devuelve false si el torneo o la inscripción no están.
Future<bool> fixChainBlackwing(AppDatabase db) async {
  final dao = db.tournamentsDao;
  final tournaments = await (db.select(db.tournaments)..where((t) => t.deletedAt.isNull())).get();
  final day = tournaments.where((t) {
    final d = t.date.toLocal();
    return d.year == 2026 && d.month == 11 && d.day == 8;
  }).toList();
  if (day.isEmpty) return false;
  final players = await (db.select(db.players)..where((p) => p.deletedAt.isNull())).get();
  // Por nombre o por apodo (desde el 04/12 el nombre es obligatorio y el
  // apodo opcional: "Lachy Lawton" puede estar en cualquiera de los dos).
  final lachy = players
      .where((p) => [p.nickname, p.fullName ?? ''].any((n) => n.trim().toLowerCase() == 'lachy lawton'))
      .firstOrNull;
  if (lachy == null) return false;
  var found = false;
  for (final t in day) {
    final reg = await (db.select(db.tournamentPlayers)
          ..where((r) => r.tournamentId.equals(t.id) & r.playerId.equals(lachy.id) & r.deletedAt.isNull()))
        .getSingleOrNull();
    if (reg == null) continue;
    found = true;
    final current = reg.deckId == null ? null : await db.decksDao.getById(reg.deckId!);
    if (current?.normalizedName == 'chain-blackwing') continue;
    await dao.setPlayerDeck(t.id, lachy.id, 'Chain-Blackwing');
  }
  return found;
}
