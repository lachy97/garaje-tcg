import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../features/decks/domain/deck_matchups.dart';
import '../../../features/decks/domain/deck_profile.dart';
import '../../../features/decks/domain/deck_stats.dart';
import '../../../features/ranking/domain/points_scale.dart';
import '../../../features/ranking/domain/ranking_row.dart';
import '../../../features/ranking/domain/ranking_score.dart';
import '../app_database.dart';
import '../tables.dart';

part 'ranking_dao.g.dart';

@DriftAccessor(tables: [PointsScaleEntries, SeasonResults])
class RankingDao extends DatabaseAccessor<AppDatabase> with _$RankingDaoMixin {
  RankingDao(super.attachedDatabase);

  /// Escala vigente para un tamaño de Top Cut (0 → escala vacía, nadie puntúa).
  Future<PointsScale> scaleFor(int topCutSize) async {
    final rows = await (select(pointsScaleEntries)
          ..where((e) => e.topCutSize.equals(topCutSize) & e.deletedAt.isNull())
          ..orderBy([(e) => OrderingTerm.asc(e.positionFrom)]))
        .get();
    return PointsScale(
      topCutSize,
      [for (final r in rows) PointsTier(r.positionFrom, r.positionTo, r.points)],
    );
  }

  /// Reemplaza la escala de un tamaño de Top Cut (pantalla de Ajustes).
  /// No recalcula torneos ya terminados.
  Future<void> replaceScale(PointsScale scale) {
    final now = DateTime.now();
    return transaction(() async {
      await (update(pointsScaleEntries)
            ..where((e) =>
                e.topCutSize.equals(scale.topCutSize) & e.deletedAt.isNull()))
          .write(PointsScaleEntriesCompanion(
              deletedAt: Value(now), updatedAt: Value(now)));
      await batch((b) => b.insertAll(pointsScaleEntries, [
            for (final t in scale.tiers)
              PointsScaleEntriesCompanion.insert(
                topCutSize: scale.topCutSize,
                positionFrom: t.from,
                positionTo: t.to,
                points: t.points,
              ),
          ]));
    });
  }

  /// Escribe los puntos de ranking de un torneo terminado.
  /// Idempotente: si se vuelve a finalizar el torneo, sobrescribe.
  Future<void> writeTournamentResults({
    required String seasonId,
    required String tournamentId,
    required int topCutSize,
    required Map<String, int> finalPositions, // playerId → posición
  }) async {
    final scale = await scaleFor(topCutSize);
    await batch((b) {
      b.deleteWhere(
          seasonResults, (r) => r.tournamentId.equals(tournamentId));
      b.insertAll(seasonResults, [
        for (final MapEntry(key: playerId, value: pos) in finalPositions.entries)
          SeasonResultsCompanion.insert(
            seasonId: seasonId,
            tournamentId: tournamentId,
            playerId: playerId,
            position: pos,
            points: scale.pointsFor(pos),
          ),
      ]);
    });
  }

  /// Ranking del trimestre con estadísticas completas.
  ///
  /// Solo cuentan los torneos **terminados** de la temporada (los mismos que dan
  /// puntos). Se recalcula cada vez que cambian los resultados de la temporada.
  ///
  /// Si la temporada está CERRADA se devuelve la foto guardada al cerrarla.
  Stream<List<RankingRow>> watchSeasonRanking(String seasonId) {
    final db = attachedDatabase;
    return customSelect(
      'SELECT COUNT(*) AS c FROM season_results WHERE season_id = ?',
      variables: [Variable.withString(seasonId)],
      readsFrom: {seasonResults, db.seasons, db.rankingSnapshots, db.players, db.tournaments},
    ).watch().asyncMap((_) => seasonRanking(seasonId));
  }

  Future<List<RankingRow>> seasonRanking(String seasonId) async {
    final season = await (attachedDatabase.select(attachedDatabase.seasons)
          ..where((s) => s.id.equals(seasonId)))
        .getSingleOrNull();
    if (season != null && season.status == SeasonStatus.closed) {
      final snap = await _snapshotRanking(seasonId);
      if (snap != null) {
        final (frozen, scored) = snap;
        // Importada (T1–T3 2026): el orden oficial por puntos, sin puntuación.
        if (frozen.first.imported) return frozen;
        // Cerrada con la puntuación nueva: el orden y los datos de la foto.
        if (scored) return RankingRow.scoreOnly(frozen);
      }
      // Sin foto, o foto anterior a la puntuación nueva: se calcula con sus
      // torneos (siguen en la base, bloqueados).
    }
    return liveSeasonRanking(seasonId);
  }

  /// Ranking global: todas las temporadas juntas (las importadas de antes
  /// de la app, las cerradas y la que esté en juego). Por jugador: suma de
  /// puntos, partidas y torneos; la mejor posición de todas; el último mazo
  /// conocido. Se ordena con los mismos criterios que el de temporada.
  Stream<List<RankingRow>> watchGlobalRanking({String game = kDefaultGame}) {
    final db = attachedDatabase;
    return customSelect(
      'SELECT (SELECT COUNT(*) FROM season_results) + (SELECT COUNT(*) FROM ranking_snapshots) AS c',
      readsFrom: {seasonResults, db.seasons, db.rankingSnapshots, db.players, db.tournaments},
    ).watch().asyncMap((_) => globalRanking(game: game));
  }

  Future<List<RankingRow>> globalRanking({String game = kDefaultGame}) async {
    final db = attachedDatabase;
    final seasons = await (select(db.seasons)
          ..where((s) => s.game.equals(game) & s.deletedAt.isNull())
          ..orderBy([(s) => OrderingTerm.asc(s.year), (s) => OrderingTerm.asc(s.quarter)]))
        .get();
    final names = {
      for (final p in await (select(db.players)..where((p) => p.deletedAt.isNull())).get()) p.id: p.nickname,
    };
    // Cada temporada aporta su fila (las importadas, sin conversión a Top
    // Cut); la puntuación se calcula sobre la suma.
    final acc = <String, RankingAcc>{};
    for (final s in seasons) {
      for (final r in await seasonRanking(s.id)) {
        acc.putIfAbsent(r.playerId, () => RankingAcc(r.playerId, names[r.playerId] ?? r.nickname)).addRow(r);
      }
    }
    return RankingRow.scoreAndRank([for (final a in acc.values) a.toRow()]);
  }

  /// Ranking calculado con los torneos actuales (sin mirar la foto):
  /// participaciones de [rankingEntries] sumadas por jugador y puntuadas.
  Future<List<RankingRow>> liveSeasonRanking(String seasonId) async {
    final entries = await rankingEntries(seasonId: seasonId);
    final acc = <String, RankingAcc>{};
    for (final e in entries) {
      acc.putIfAbsent(e.playerId, () => RankingAcc(e.playerId, e.nickname)).addEntry(e);
    }

    // Último mazo usado (torneo más reciente).
    final decks = await customSelect(
      'SELECT tp.player_id AS pid, d.name AS deck '
      'FROM tournament_players tp JOIN tournaments t ON t.id = tp.tournament_id '
      'LEFT JOIN decks d ON d.id = tp.deck_id '
      "WHERE t.season_id = ? AND t.deleted_at IS NULL AND t.status = 'finished' AND tp.deleted_at IS NULL "
      'ORDER BY t.date ASC, t.created_at ASC',
      variables: [Variable.withString(seasonId)],
    ).get();
    for (final row in decks) {
      final a = acc[row.read<String>('pid')];
      if (a != null) a.lastDeck = row.read<String?>('deck');
    }
    return RankingRow.scoreAndRank([for (final a in acc.values) a.toRow()]);
  }

  /// Participaciones en torneos terminados (una por torneo y jugador), con
  /// sus partidas de ese torneo. [seasonId] null = todas las temporadas de
  /// [game]; [playerId] = solo ese jugador. Ordenadas por fecha.
  ///
  /// - Solo cuentan las inscripciones válidas (no borradas) con su fila de
  ///   puntos en `season_results`.
  /// - Participantes = inscritos del torneo; Top Cut = su tamaño guardado
  ///   (el real, si se redujo por drops).
  /// - Partidas sin BYE; la doble derrota es derrota para los dos y el ID,
  ///   empate. Cada partida se cuenta una sola vez por jugador.
  Future<List<RankingEntry>> rankingEntries({String? seasonId, String? playerId, String game = kDefaultGame}) async {
    final filter = StringBuffer("t.deleted_at IS NULL AND t.status = 'finished' AND t.game = ?");
    final vars = <Variable<Object>>[Variable.withString(game)];
    if (seasonId != null) {
      filter.write(' AND t.season_id = ?');
      vars.add(Variable.withString(seasonId));
    }
    final rows = await customSelect(
      'SELECT sr.player_id AS pid, p.nickname AS nick, t.id AS tid, t.name AS tname, t.date AS tdate, '
      't.created_at AS tcreated, t.top_cut_size AS cut, sr.position AS pos, sr.points AS pts, '
      '(SELECT COUNT(*) FROM tournament_players x WHERE x.tournament_id = t.id AND x.deleted_at IS NULL) AS n '
      'FROM season_results sr JOIN players p ON p.id = sr.player_id '
      'JOIN tournaments t ON t.id = sr.tournament_id '
      'WHERE $filter AND sr.deleted_at IS NULL '
      '${playerId == null ? '' : 'AND sr.player_id = ? '}'
      'AND EXISTS (SELECT 1 FROM tournament_players tp WHERE tp.tournament_id = t.id '
      'AND tp.player_id = sr.player_id AND tp.deleted_at IS NULL) '
      'ORDER BY t.date ASC, t.created_at ASC',
      variables: [...vars, if (playerId != null) Variable.withString(playerId)],
    ).get();
    if (rows.isEmpty) return const [];

    // V/D/E de cada jugador en cada torneo.
    final matches = await customSelect(
      'SELECT m.tournament_id AS tid, m.player1_id AS p1, m.player2_id AS p2, m.result AS r '
      'FROM matches m JOIN tournaments t ON t.id = m.tournament_id '
      "WHERE $filter AND m.deleted_at IS NULL AND m.is_bye = 0 AND m.result != 'pending'",
      variables: vars,
    ).get();
    final tally = <String, List<int>>{}; // "torneo|jugador" → [V, D, E]
    void add(String tid, String pid, int i) => (tally['$tid|$pid'] ??= [0, 0, 0])[i]++;
    for (final m in matches) {
      final tid = m.read<String>('tid');
      final p1 = m.read<String>('p1');
      final p2 = m.read<String?>('p2');
      if (p2 == null) continue;
      switch (m.read<String>('r')) {
        case 'p1Win':
          add(tid, p1, 0);
          add(tid, p2, 1);
        case 'p2Win':
          add(tid, p2, 0);
          add(tid, p1, 1);
        case 'draw':
          add(tid, p1, 2);
          add(tid, p2, 2);
        case 'doubleLoss':
          add(tid, p1, 1);
          add(tid, p2, 1);
      }
    }
    return [
      for (final r in rows)
        () {
          final tid = r.read<String>('tid');
          final pid = r.read<String>('pid');
          final t = tally['$tid|$pid'] ?? const [0, 0, 0];
          return RankingEntry(
            playerId: pid,
            nickname: r.read<String>('nick'),
            tournamentId: tid,
            tournamentName: r.read<String>('tname'),
            date: r.read<DateTime>('tdate'),
            position: r.read<int>('pos'),
            points: r.read<int>('pts'),
            topCutSize: r.read<int>('cut'),
            participants: r.read<int>('n'),
            wins: t[0],
            losses: t[1],
            draws: t[2],
          );
        }(),
    ];
  }

  /// Puntos obtenidos en un torneo (para la pantalla de resultado final).
  Stream<List<SeasonResult>> watchTournamentResults(String tournamentId) {
    return (select(seasonResults)
          ..where((r) => r.tournamentId.equals(tournamentId) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.position)]))
        .watch();
  }

  // ───────────────────────── Mazos (tier list) ─────────────────────────

  /// Tabla de mazos de la temporada ([seasonId] = '*': todas, el histórico).
  /// Se recalcula al terminar torneos o al renombrar/fusionar mazos.
  ///
  /// Si la temporada está CERRADA se devuelve la foto guardada al cerrarla.
  Stream<List<DeckSeasonStats>> watchSeasonDecks(String seasonId) {
    final db = attachedDatabase;
    return customSelect(
      "SELECT COUNT(*) AS c FROM tournaments WHERE season_id = ?1 OR ?1 = '*'",
      variables: [Variable.withString(seasonId)],
      readsFrom: {
        db.tournaments,
        db.tournamentPlayers,
        db.decks,
        db.matches,
        db.seasons,
        db.deckSnapshots,
      },
    ).watch().asyncMap((_) => seasonDecks(seasonId));
  }

  Future<List<DeckSeasonStats>> seasonDecks(String seasonId) async {
    final season = await (attachedDatabase.select(attachedDatabase.seasons)
          ..where((s) => s.id.equals(seasonId)))
        .getSingleOrNull();
    if (season != null && season.status == SeasonStatus.closed) {
      final frozen = await _snapshotDecks(seasonId);
      // Foto con la puntuación nueva; si es anterior, se calcula con sus
      // torneos (siguen en la base, bloqueados).
      if (frozen != null) return frozen;
    }
    return liveSeasonDecks(seasonId);
  }

  /// Tabla de mazos calculada con los torneos actuales (sin mirar la foto).
  Future<List<DeckSeasonStats>> liveSeasonDecks(String seasonId) async {
    final sid = Variable.withString(seasonId);
    const finished =
        "(t.season_id = ?1 OR ?1 = '*') AND t.deleted_at IS NULL AND t.status = 'finished'";

    // Cada inscripción con su mazo, los puntos de ranking que ganó y los
    // inscritos del torneo (para la conversión esperada).
    final entries = await customSelect(
      'SELECT tp.deck_id AS deck, d.name AS name, d.image_path AS img, tp.player_id AS pid, '
      't.top_cut_size AS top, tp.final_position AS pos, COALESCE(sr.points, 0) AS pts, '
      '(SELECT COUNT(*) FROM tournament_players x WHERE x.tournament_id = t.id AND x.deleted_at IS NULL) AS n, '
      '(SELECT COALESCE(MAX(s2.points), 0) FROM season_results s2 '
      'WHERE s2.tournament_id = t.id AND s2.deleted_at IS NULL) AS cp '
      'FROM tournament_players tp '
      'JOIN tournaments t ON t.id = tp.tournament_id '
      'JOIN decks d ON d.id = tp.deck_id '
      'LEFT JOIN season_results sr ON sr.tournament_id = t.id AND sr.player_id = tp.player_id '
      'AND sr.deleted_at IS NULL '
      'WHERE $finished AND tp.deleted_at IS NULL AND tp.deck_id IS NOT NULL',
      variables: [sid],
    ).get();

    final matches = await seasonDeckMatches(seasonId);

    return DeckStats.compute(
      entries: [
        for (final e in entries)
          DeckEntryRow(
            deckId: e.read<String>('deck'),
            deckName: e.read<String>('name'),
            playerId: e.read<String>('pid'),
            topCutSize: e.read<int>('top'),
            finalPosition: e.read<int?>('pos'),
            imagePath: e.read<String?>('img'),
            points: e.read<int>('pts'),
            participants: e.read<int>('n'),
            championPoints: e.read<int>('cp'),
          ),
      ],
      matches: matches,
    );
  }

  /// Partidas (sin BYE, reportadas) de los torneos terminados de la temporada,
  /// con el mazo de cada lado.
  Future<List<DeckMatchRow>> seasonDeckMatches(String seasonId) async {
    const finished =
        "(t.season_id = ?1 OR ?1 = '*') AND t.deleted_at IS NULL AND t.status = 'finished'";
    final rows = await customSelect(
      'SELECT m.deck1_id AS d1, m.deck2_id AS d2, m.result AS r, rd.phase AS phase '
      'FROM matches m '
      'JOIN tournaments t ON t.id = m.tournament_id '
      'JOIN rounds rd ON rd.id = m.round_id '
      "WHERE $finished AND m.deleted_at IS NULL AND m.is_bye = 0 AND m.result != 'pending'",
      variables: [Variable.withString(seasonId)],
    ).get();
    return [
      for (final m in rows)
        DeckMatchRow(
          deck1Id: m.read<String?>('d1'),
          deck2Id: m.read<String?>('d2'),
          result: MatchResult.values.byName(m.read<String>('r')),
          isTopCut: m.read<String>('phase') == RoundPhase.topCut.name,
        ),
    ];
  }

  /// Matriz de enfrentamientos de la temporada (se recalcula con los torneos).
  Stream<DeckMatchups> watchSeasonMatchups(String seasonId) {
    final db = attachedDatabase;
    return customSelect(
      "SELECT COUNT(*) AS c FROM tournaments WHERE season_id = ?1 OR ?1 = '*'",
      variables: [Variable.withString(seasonId)],
      readsFrom: {db.tournaments, db.matches, db.decks},
    ).watch().asyncMap((_) async => DeckMatchups.compute(await seasonDeckMatches(seasonId)));
  }

  /// Inscripciones con [deckId] en los torneos terminados de la temporada
  /// (ficha del mazo), del torneo más reciente al más antiguo.
  Stream<List<DeckTournamentEntry>> watchDeckEntries(String seasonId, String deckId) {
    final db = attachedDatabase;
    return customSelect(
      'SELECT t.id AS tid, t.name AS tname, t.date AS tdate, t.top_cut_size AS top, '
      'p.id AS pid, p.nickname AS nick, tp.final_position AS pos, COALESCE(sr.points, 0) AS pts '
      'FROM tournament_players tp '
      'JOIN tournaments t ON t.id = tp.tournament_id '
      'JOIN players p ON p.id = tp.player_id '
      'LEFT JOIN season_results sr ON sr.tournament_id = t.id AND sr.player_id = tp.player_id '
      'AND sr.deleted_at IS NULL '
      "WHERE (t.season_id = ?1 OR ?1 = '*') AND t.deleted_at IS NULL "
      "AND t.status = 'finished' AND tp.deleted_at IS NULL AND tp.deck_id = ?2 "
      'ORDER BY t.date DESC, tp.final_position ASC',
      variables: [Variable.withString(seasonId), Variable.withString(deckId)],
      readsFrom: {db.tournaments, db.tournamentPlayers, db.players, seasonResults},
    ).watch().map((rows) => [
          for (final r in rows)
            DeckTournamentEntry(
              tournamentId: r.read<String>('tid'),
              tournamentName: r.read<String>('tname'),
              date: r.read<DateTime>('tdate'),
              playerId: r.read<String>('pid'),
              playerName: r.read<String>('nick'),
              topCutSize: r.read<int>('top'),
              finalPosition: r.read<int?>('pos'),
              points: r.read<int>('pts'),
            ),
        ]);
  }

  /// Ficha completa del mazo en la temporada ([seasonId] '*' = histórico):
  /// partidas desde el lado del mazo (en un espejo, una por piloto) e
  /// inscripciones con el mazo.
  Stream<DeckProfile> watchDeckProfile(String seasonId, String deckId) {
    final db = attachedDatabase;
    return customSelect(
      "SELECT COUNT(*) AS c FROM tournaments WHERE season_id = ?1 OR ?1 = '*'",
      variables: [Variable.withString(seasonId)],
      readsFrom: {db.tournaments, db.tournamentPlayers, db.matches, db.players, db.decks},
    ).watch().asyncMap((_) => deckProfile(seasonId, deckId));
  }

  Future<DeckProfile> deckProfile(String seasonId, String deckId) async {
    final vars = [Variable.withString(seasonId), Variable.withString(deckId)];
    final rows = await customSelect(
      'SELECT t.id AS tid, t.name AS tname, t.date AS tdate, rd.number AS rn, rd.phase AS phase, '
      'm.result AS r, m.player1_id AS p1, m.player2_id AS p2, m.deck1_id AS d1, m.deck2_id AS d2, '
      'pl1.nickname AS n1, pl2.nickname AS n2, dk1.name AS dn1, dk2.name AS dn2 '
      'FROM matches m '
      'JOIN tournaments t ON t.id = m.tournament_id '
      'JOIN rounds rd ON rd.id = m.round_id '
      'JOIN players pl1 ON pl1.id = m.player1_id '
      'LEFT JOIN players pl2 ON pl2.id = m.player2_id '
      'LEFT JOIN decks dk1 ON dk1.id = m.deck1_id '
      'LEFT JOIN decks dk2 ON dk2.id = m.deck2_id '
      "WHERE (t.season_id = ?1 OR ?1 = '*') AND t.deleted_at IS NULL AND t.status = 'finished' "
      "AND m.deleted_at IS NULL AND m.is_bye = 0 AND m.result != 'pending' "
      'AND m.player2_id IS NOT NULL AND (m.deck1_id = ?2 OR m.deck2_id = ?2)',
      variables: vars,
    ).get();
    final games = <DeckGameRow>[];
    for (final r in rows) {
      final result = MatchResult.values.byName(r.read<String>('r'));
      DeckGameRow side(bool asP1) => DeckGameRow(
            tournamentId: r.read<String>('tid'),
            tournamentName: r.read<String>('tname'),
            date: r.read<DateTime>('tdate'),
            round: r.read<int>('rn'),
            isTopCut: r.read<String>('phase') == RoundPhase.topCut.name,
            playerId: r.read<String>(asP1 ? 'p1' : 'p2'),
            playerName: r.read<String?>(asP1 ? 'n1' : 'n2') ?? '?',
            opponentId: r.read<String>(asP1 ? 'p2' : 'p1'),
            opponentName: r.read<String?>(asP1 ? 'n2' : 'n1') ?? '?',
            opponentDeckId: r.read<String?>(asP1 ? 'd2' : 'd1'),
            opponentDeckName: r.read<String?>(asP1 ? 'dn2' : 'dn1'),
            outcome: DeckGameRow.outcomeFor(result, asPlayer1: asP1),
          );
      if (r.read<String?>('d1') == deckId) games.add(side(true));
      if (r.read<String?>('d2') == deckId) games.add(side(false));
    }
    final entries = await customSelect(
      'SELECT t.id AS tid, t.top_cut_size AS top, tp.player_id AS pid, p.nickname AS nick, '
      'tp.final_position AS pos '
      'FROM tournament_players tp '
      'JOIN tournaments t ON t.id = tp.tournament_id '
      'JOIN players p ON p.id = tp.player_id '
      "WHERE (t.season_id = ?1 OR ?1 = '*') AND t.deleted_at IS NULL "
      "AND t.status = 'finished' AND tp.deleted_at IS NULL AND tp.deck_id = ?2",
      variables: vars,
    ).get();
    return DeckProfile.compute(
      deckId: deckId,
      games: games,
      entries: [
        for (final e in entries)
          () {
            final row = DeckEntryRow(
              deckId: deckId,
              deckName: '',
              playerId: e.read<String>('pid'),
              topCutSize: e.read<int>('top'),
              finalPosition: e.read<int?>('pos'),
            );
            return DeckEntryResult(
              tournamentId: e.read<String>('tid'),
              playerId: row.playerId,
              playerName: e.read<String>('nick'),
              finalPosition: row.finalPosition,
              madeTop: row.madeTop,
            );
          }(),
      ],
    );
  }

  // ───────────────────────── Cierre de temporada ─────────────────────────

  /// Torneos sin terminar de la temporada (impiden cerrarla).
  Future<List<Tournament>> unfinishedTournaments(String seasonId) {
    final t = attachedDatabase.tournaments;
    return (attachedDatabase.select(t)
          ..where((x) =>
              x.seasonId.equals(seasonId) &
              x.deletedAt.isNull() &
              x.status.equalsValue(TournamentStatus.finished).not()))
        .get();
  }

  /// Cierra la temporada: guarda la foto del ranking de jugadores y de la
  /// tabla de mazos y marca la temporada como cerrada. A partir de ahí sus
  /// torneos no se pueden cambiar (ver TournamentsDao.ensureEditable).
  Future<void> closeSeason(String seasonId) {
    final db = attachedDatabase;
    return transaction(() async {
      final pending = await unfinishedTournaments(seasonId);
      if (pending.isNotEmpty) {
        throw StateError('Termina o borra antes estos torneos: '
            '${pending.map((t) => t.name).join(', ')}.');
      }
      final ranking = await liveSeasonRanking(seasonId);
      final decks = await liveSeasonDecks(seasonId);
      final now = DateTime.now();
      // Borrado lógico de la foto anterior (listo para sincronizar).
      await (update(db.rankingSnapshots)
            ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull()))
          .write(RankingSnapshotsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await (update(db.deckSnapshots)
            ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull()))
          .write(DeckSnapshotsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await batch((b) {
        b.insertAll(db.rankingSnapshots, [
          for (final r in ranking)
            RankingSnapshotsCompanion.insert(
              seasonId: seasonId,
              playerId: r.playerId,
              rank: r.rank,
              points: r.points,
              statsJson: jsonEncode({
                'nickname': r.nickname,
                'tournaments': r.tournaments,
                'best': r.bestPosition,
                'w': r.wins,
                'l': r.losses,
                'd': r.draws,
                'deck': r.lastDeck,
                // Puntuación del ranking (desde el 26/11/2026).
                'v': 2,
                'titles': r.titles,
                'bestScore': r.bestScore,
                'topCuts': r.topCuts,
                'tcT': r.tcTournaments,
                'exp': r.expectedSum,
              }),
            ),
        ]);
        b.insertAll(db.deckSnapshots, [
          for (final d in decks)
            DeckSnapshotsCompanion.insert(
              seasonId: seasonId,
              deckId: d.deckId,
              rank: d.rank,
              score: d.score,
              statsJson: jsonEncode({
                'name': d.name,
                'tier': d.tier.name,
                'power': d.power,
                'presence': d.presence,
                'conversion': d.conversion,
                'entries': d.entries,
                'pilots': d.pilots.toList(),
                'topEntries': d.topEntries,
                'titles': d.titles,
                'best': d.bestPosition,
                'swiss': [d.swissWins, d.swissLosses, d.swissDraws],
                'top': [d.topWins, d.topLosses],
                // Poder de la tier list (desde el 01/12/2026).
                'v': 3,
                'points': d.points,
                'bestScore': d.bestScore,
                'tc': [d.tcEntries, d.topCuts],
                'exp': d.expectedSum,
                'vs': [d.mWins, d.mLosses, d.mDraws],
                'mirrors': d.mirrors,
                'perf': d.performanceSum,
              }),
            ),
        ]);
      });
      await (update(db.seasons)..where((s) => s.id.equals(seasonId))).write(
        SeasonsCompanion(
          status: const Value(SeasonStatus.closed),
          closedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
  }

  /// Reabre una temporada cerrada (Modo administrador): borra la foto y sus
  /// torneos vuelven a ser editables; el ranking vuelve a calcularse en vivo.
  Future<void> reopenSeason(String seasonId) {
    final db = attachedDatabase;
    return transaction(() async {
      final now = DateTime.now();
      // Borrado lógico de la foto anterior (listo para sincronizar).
      await (update(db.rankingSnapshots)
            ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull()))
          .write(RankingSnapshotsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await (update(db.deckSnapshots)
            ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull()))
          .write(DeckSnapshotsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await (update(db.seasons)..where((s) => s.id.equals(seasonId))).write(
        SeasonsCompanion(
          status: const Value(SeasonStatus.active),
          closedAt: const Value(null),
          updatedAt: Value(now),
        ),
      );
    });
  }

  /// Ranking guardado al cerrar la temporada (null = no hay foto) y si la
  /// foto trae los datos de la puntuación (cerradas desde el 26/11/2026).
  Future<(List<RankingRow>, bool)?> _snapshotRanking(String seasonId) async {
    final db = attachedDatabase;
    final rows = await (select(db.rankingSnapshots)
          ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.rank)]))
        .get();
    if (rows.isEmpty) return null;
    var scored = true;
    final out = [
      for (final r in rows)
        () {
          final j = jsonDecode(r.statsJson) as Map<String, dynamic>;
          if (j['v'] != 2) scored = false;
          int n(Object? v) => v is num ? v.toInt() : 0;
          return RankingRow(
            playerId: r.playerId,
            nickname: j['nickname'] as String? ?? '?',
            points: r.points,
            tournaments: j['tournaments'] as int? ?? 0,
            bestPosition: j['best'] as int? ?? 0,
            wins: j['w'] as int? ?? 0,
            losses: j['l'] as int? ?? 0,
            draws: j['d'] as int? ?? 0,
            lastDeck: j['deck'] as String?,
            rank: r.rank,
            games: j['games'] as int?,
            bestLabel: j['bestLabel'] as String?,
            imported: j['imported'] == true,
            titles: n(j['titles']),
            bestScore: n(j['bestScore']),
            topCuts: n(j['topCuts']),
            tcTournaments: n(j['tcT']),
            expectedSum: (j['exp'] as num?)?.toDouble() ?? 0,
          );
        }(),
    ];
    return (out, scored);
  }

  /// Tabla de mazos guardada al cerrar la temporada (null = no hay foto).
  /// El nombre es el de ese momento; la imagen, la actual del mazo.
  Future<List<DeckSeasonStats>?> _snapshotDecks(String seasonId) async {
    final db = attachedDatabase;
    final rows = await (select(db.deckSnapshots)
          ..where((r) => r.seasonId.equals(seasonId) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.rank)]))
        .get();
    if (rows.isEmpty) return null;
    // Foto anterior al Poder (01/12/2026): null (se recalcula en vivo).
    if (rows.any((r) => (jsonDecode(r.statsJson) as Map)['v'] != 3)) return null;
    final images = {
      for (final d in await select(db.decks).get()) d.id: d.imagePath,
    };
    int n(Object? v) => v is num ? v.toInt() : 0;
    final list = [
      for (final r in rows)
        () {
          final j = jsonDecode(r.statsJson) as Map<String, dynamic>;
          final swiss = (j['swiss'] as List?) ?? const [0, 0, 0];
          final top = (j['top'] as List?) ?? const [0, 0];
          final s = DeckSeasonStats(r.deckId, j['name'] as String? ?? '?',
              imagePath: images[r.deckId])
            ..entries = n(j['entries'])
            ..swissWins = n(swiss.elementAtOrNull(0))
            ..swissLosses = n(swiss.elementAtOrNull(1))
            ..swissDraws = n(swiss.elementAtOrNull(2))
            ..topWins = n(top.elementAtOrNull(0))
            ..topLosses = n(top.elementAtOrNull(1))
            ..topEntries = n(j['topEntries'])
            ..titles = n(j['titles'])
            ..bestPosition = j['best'] as int?
            ..power = n(j['power'])
            ..presence = (j['presence'] as num?)?.toDouble() ?? 0
            ..rank = r.rank
            // 'rogue' = el F de antes (Rogue/Local).
            ..tier = DeckTier.values.asNameMap()[j['tier'] == 'rogue' ? 'f' : j['tier']] ?? DeckTier.few;
          final pilots = j['pilots'];
          if (pilots is List) s.pilots.addAll(pilots.whereType<String>());
          final tc = (j['tc'] as List?) ?? const [0, 0];
          final vs = (j['vs'] as List?) ?? const [0, 0, 0];
          s
            ..points = n(j['points'])
            ..bestScore = n(j['bestScore'])
            ..tcEntries = n(tc.elementAtOrNull(0))
            ..topCuts = n(tc.elementAtOrNull(1))
            ..expectedSum = (j['exp'] as num?)?.toDouble() ?? 0
            ..mWins = n(vs.elementAtOrNull(0))
            ..mLosses = n(vs.elementAtOrNull(1))
            ..mDraws = n(vs.elementAtOrNull(2))
            ..mirrors = n(j['mirrors'])
            ..performanceSum = (j['perf'] as num?)?.toDouble() ?? 0;
          return s;
        }(),
    ];
    // El orden y los tiers de la foto; el desglose se calcula con sus datos.
    DeckStats.scoreAll(list);
    return list;
  }
}
