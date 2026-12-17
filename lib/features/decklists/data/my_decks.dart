import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/auth/account.dart';
import '../../../core/auth/auth_providers.dart';
import '../../../core/auth/http_auth_api.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../../core/sync/sync_service.dart';
import '../domain/deck_list.dart';

/// "Mis listas": como mucho estas por jugador (lo comprueba el servidor).
const kMaxMyDecks = 10;

SimpleSelectStatement<$PlayerDecksTable, PlayerDeck> _mine(AppDatabase db, String playerId) =>
    db.select(db.playerDecks)
      ..where((d) => d.playerId.equals(playerId) & d.deletedAt.isNull())
      ..orderBy([(d) => OrderingTerm.desc(d.updatedAt)]);

/// Listas guardadas de un jugador, la última editada primero.
final myDecksProvider = StreamProvider.autoDispose.family<List<PlayerDeck>, String>(
    (ref, playerId) => _mine(ref.watch(databaseProvider), playerId).watch());

/// Las mismas, una vez (p. ej. al subir la lista del Top).
Future<List<PlayerDeck>> loadMyDecks(AppDatabase db, String playerId) => _mine(db, playerId).get();

/// Cartas de una lista guardada.
DeckCards cardsOfMine(PlayerDeck d) => DeckCards(
      main: DeckCards.parseCodes(d.mainDeck),
      extra: DeckCards.parseCodes(d.extraDeck),
      side: DeckCards.parseCodes(d.sideDeck),
    );

/// Lo que se guarda de una lista (también el borrador).
class MyDeckDraft {
  const MyDeckDraft({
    this.id,
    required this.name,
    this.deckId,
    required this.cards,
    this.featured,
    this.notes,
  });

  /// null = lista nueva.
  final String? id;
  final String name;
  final String? deckId;
  final DeckCards cards;
  final int? featured;
  final String? notes;

  Map<String, Object?> toBody() => {
        'id': ?id,
        'name': name,
        'deckId': deckId,
        'main': DeckCards.joinCodes(cards.main),
        'extra': DeckCards.joinCodes(cards.extra),
        'side': DeckCards.joinCodes(cards.side),
        'featuredCard': featured,
        'notes': notes,
      };

  factory MyDeckDraft.fromBody(Map<String, Object?> j) => MyDeckDraft(
        id: j['id'] as String?,
        name: (j['name'] as String?) ?? '',
        deckId: j['deckId'] as String?,
        cards: DeckCards(
          main: DeckCards.parseCodes((j['main'] as String?) ?? ''),
          extra: DeckCards.parseCodes((j['extra'] as String?) ?? ''),
          side: DeckCards.parseCodes((j['side'] as String?) ?? ''),
        ),
        featured: (j['featuredCard'] as num?)?.toInt(),
        notes: j['notes'] as String?,
      );
}

/// Guardar y borrar "Mis listas" en el servidor (necesita conexión). Si
/// guardar falla, el editor deja un borrador en el teléfono.
class MyDecksApi {
  MyDecksApi(this.ref);

  final Ref ref;

  (HttpAuthApi, Session) _api() {
    final api = ref.read(authApiProvider);
    final session = ref.read(sessionProvider).value;
    if (api is! HttpAuthApi || session == null) {
      throw const AuthException('Necesitas conexión con el servidor para guardar tus listas.');
    }
    return (api, session);
  }

  /// Guarda (nueva o cambiada) y la baja a este teléfono. Devuelve su id.
  Future<String> save(MyDeckDraft d) async {
    final (api, session) = _api();
    final res = await api.request('POST', 'v1/my-decks', body: d.toBody(), token: session.token);
    await ref.read(syncControllerProvider.notifier).sync();
    return '${res['id']}';
  }

  Future<void> delete(String id) async {
    final (api, session) = _api();
    await api.request('POST', 'v1/my-decks/${Uri.encodeComponent(id)}/delete',
        body: const {}, token: session.token);
    await ref.read(syncControllerProvider.notifier).sync();
  }

  // ── Borrador en el teléfono (si guardar falla) ──

  static String _key(String? id) => 'mydeck.draft.${id ?? 'new'}';

  static Future<void> saveDraft(MyDeckDraft d) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(d.id), jsonEncode(d.toBody()));
    } catch (_) {
      // Sin almacenamiento: no hay borrador.
    }
  }

  static Future<MyDeckDraft?> draft(String? id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final s = prefs.getString(_key(id));
      if (s == null) return null;
      return MyDeckDraft.fromBody((jsonDecode(s) as Map).cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearDraft(String? id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key(id));
    } catch (_) {}
  }
}

final myDecksApiProvider = Provider<MyDecksApi>(MyDecksApi.new);
