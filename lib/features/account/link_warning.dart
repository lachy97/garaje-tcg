import 'package:drift/drift.dart' show QueryRow, Variable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/widgets/common.dart';
import '../../core/db/app_database.dart';
import '../../core/db/database_provider.dart';

/// Torneos jugados por una ficha: cuántos y la fecha del último.
typedef PlayerHistory = ({int tournaments, DateTime? last});

const _sql = 'SELECT tp.player_id AS pid, COUNT(*) AS n, MAX(t.date) AS last '
    'FROM tournament_players tp JOIN tournaments t ON t.id = tp.tournament_id '
    'WHERE tp.deleted_at IS NULL AND t.deleted_at IS NULL';

PlayerHistory _read(QueryRow r) => (
      tournaments: r.read<int>('n'),
      last: DateTime.tryParse(r.read<String?>('last') ?? ''),
    );

/// Historial de todas las fichas (para mostrarlo al elegir una).
final playerHistoryProvider = FutureProvider.autoDispose<Map<String, PlayerHistory>>((ref) async {
  final db = ref.watch(databaseProvider);
  final rows = await db.customSelect('$_sql GROUP BY tp.player_id').get();
  return {for (final r in rows) r.read<String>('pid'): _read(r)};
});

/// "3 torneos · último 11/11/26" o "Sin torneos".
String historyLabel(PlayerHistory? h) {
  if (h == null || h.tournaments == 0) return 'Sin torneos';
  final n = h.tournaments == 1 ? '1 torneo' : '${h.tournaments} torneos';
  return h.last == null ? n : '$n · último ${DateFormat('dd/MM/yy').format(h.last!)}';
}

/// Antes de vincular una cuenta a una ficha que ya jugó torneos: avisa de
/// que solo se haga si es la misma persona. (14/12: un jugador nuevo quedó
/// vinculado a la ficha de otro con el mismo nombre y sus resultados se
/// mezclaron.) Devuelve true si se puede seguir.
Future<bool> confirmLinkHistory(
  BuildContext context,
  AppDatabase db, {
  required String playerId,
  required String playerName,
  required String accountLabel,
}) async {
  final r = await db
      .customSelect('$_sql AND tp.player_id = ?', variables: [Variable(playerId)])
      .getSingleOrNull();
  final h = r == null ? null : _read(r);
  if (h == null || h.tournaments == 0 || !context.mounted) return true;
  return confirmDialog(
    context,
    title: '¿Es la misma persona?',
    message: '«$playerName» ya tiene ${historyLabel(h)}.\n\n'
        'Vincúlala a $accountLabel solo si es la misma persona. Si es otro '
        'jugador con el mismo nombre, crea una ficha nueva: si no, sus '
        'resultados se mezclan con los de esta ficha.',
    confirm: 'Es la misma persona',
  );
}
