import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../core/auth/account.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../decks/presentation/deck_image.dart';
import '../../decks/presentation/deck_picker.dart';
import '../../decks/presentation/decks_page.dart' show decksProvider;
import '../data/card_images.dart';
import '../data/my_decks.dart';
import '../domain/deck_list.dart';
import 'card_image.dart';
import 'deck_list_editor_page.dart';
import 'deck_list_page.dart' show DeckCardGrid;
import 'deck_list_export.dart';

/// "Mis listas" (pestaña del perfil): las listas de mazo que guarda el
/// jugador para consultarlas, decidir qué jugar y subir la suya si queda en
/// el Top. Solo las ve él (y el administrador, por soporte, sin cambiarlas).
/// Guardar y borrar necesitan conexión; si guardar falla, queda un borrador
/// en el teléfono.
class MyDecksTab extends ConsumerWidget {
  const MyDecksTab({super.key, required this.playerId, required this.playerName, required this.editable});

  final String playerId;
  final String playerName;

  /// El propio jugador (el administrador solo las ve y las comparte).
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(myDecksProvider(playerId));
    final decks = {for (final d in ref.watch(decksProvider).value ?? const <Deck>[]) d.id: d};
    return AsyncView(
      value: lists,
      builder: (all) {
        final full = all.length >= kMaxMyDecks;
        return ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      editable
                          ? 'Tus listas (${all.length} de $kMaxMyDecks). Solo las ves tú.'
                          : 'Listas de $playerName (${all.length}). Solo las ven el jugador y el administrador.',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ),
                  if (editable)
                    FilledButton.icon(
                      onPressed: full
                          ? () => showMessage(context,
                              'Puedes guardar como mucho $kMaxMyDecks listas. Borra alguna para guardar otra.',
                              error: true)
                          : () => openMyDeckEditor(context, ref, playerId: playerId, playerName: playerName),
                      icon: const Icon(Icons.add),
                      label: const Text('Nueva'),
                    ),
                ],
              ),
            ),
            if (all.isEmpty)
              SizedBox(
                height: 320,
                child: EmptyState(
                  icon: Icons.style_outlined,
                  title: editable ? 'Todavía no guardaste listas' : 'Sin listas guardadas',
                  subtitle: editable
                      ? 'Guarda tus listas (importa tu .ydk o escríbela a mano) para tenerlas a '
                          'mano, decidir qué jugar y subirla en un toque si quedas en el Top.'
                      : null,
                ),
              ),
            for (final d in all)
              _MyDeckCard(
                list: d,
                deck: d.deckId == null ? null : decks[d.deckId],
                editable: editable,
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => MyDeckViewPage(
                      id: d.id, playerId: playerId, playerName: playerName, editable: editable),
                )),
                onAction: (a) => myDeckAction(context, ref,
                    action: a, list: d, playerId: playerId, playerName: playerName),
              ),
          ],
        );
      },
    );
  }
}

/// Acciones de una de "Mis listas" (desde la lista o desde su vista).
Future<void> myDeckAction(
  BuildContext context,
  WidgetRef ref, {
  required String action,
  required PlayerDeck list,
  required String playerId,
  required String playerName,
}) async {
  final d = list;
  switch (action) {
    case 'edit':
      await openMyDeckEditor(context, ref, playerId: playerId, playerName: playerName, existing: d);
    case 'copy':
      final count = (await loadMyDecks(ref.read(databaseProvider), playerId)).length;
      if (!context.mounted) return;
      if (count >= kMaxMyDecks) {
        showMessage(context, 'Puedes guardar como mucho $kMaxMyDecks listas. Borra alguna para guardar otra.',
            error: true);
        return;
      }
      await openMyDeckEditor(context, ref,
          playerId: playerId,
          playerName: playerName,
          start: MyDeckDraft(
            name: d.name,
            deckId: d.deckId,
            cards: cardsOfMine(d),
            featured: d.featuredCard,
            notes: d.notes,
          ));
    case 'share':
      final option = await askDeckListShare(context);
      if (option == null || !context.mounted) return;
      await shareDeckLists(
        context,
        option: option,
        lists: [
          (
            target: DeckListTarget(
              tournamentId: '',
              tournamentName: 'Lista guardada',
              date: d.updatedAt,
              playerId: playerId,
              playerName: playerName,
              deckName: d.name,
            ),
            cards: cardsOfMine(d),
            featured: d.featuredCard,
          ),
        ],
        db: ref.read(cardDbProvider).value,
        store: ref.read(cardImageStoreProvider),
      );
    case 'delete':
      final ok = await confirmDialog(context,
          title: 'Borrar «${d.name}»',
          message: 'Se borra esta lista guardada. No se puede deshacer.',
          confirm: 'Borrar',
          danger: true);
      if (!ok || !context.mounted) return;
      await runGuarded(context, () => ref.read(myDecksApiProvider).delete(d.id), success: 'Lista borrada');
  }
}

class _MyDeckCard extends StatelessWidget {
  const _MyDeckCard({
    required this.list,
    required this.deck,
    required this.editable,
    required this.onTap,
    required this.onAction,
  });

  final PlayerDeck list;
  final Deck? deck;
  final bool editable;
  final VoidCallback onTap;
  final void Function(String) onAction;

  @override
  Widget build(BuildContext context) {
    final c = cardsOfMine(list);
    final counts = [
      'Main ${c.main.length}',
      if (c.extra.isNotEmpty) 'Extra ${c.extra.length}',
      if (c.side.isNotEmpty) 'Side ${c.side.length}',
    ].join(' · ');
    return NeonCard(
      onTap: onTap,
      child: Row(
        children: [
          DeckImage(path: deck?.imagePath, name: deck?.name ?? list.name, width: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(list.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  [if (deck != null && deck!.name != list.name) deck!.name, counts].join(' · '),
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                Text(
                  'Editada el ${DateFormat('dd/MM/yy').format(list.updatedAt.toLocal())}'
                  '${list.notes == null ? '' : ' · ${list.notes}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Opciones',
            onSelected: onAction,
            itemBuilder: (_) => [
              if (editable) const PopupMenuItem(value: 'edit', child: Text('Editar')),
              if (editable) const PopupMenuItem(value: 'copy', child: Text('Duplicar')),
              const PopupMenuItem(value: 'share', child: Text('Compartir (imagen o .ydk)')),
              if (editable) PopupMenuItem(value: 'delete', child: Text('Borrar', style: TextStyle(color: AppColors.loss))),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Editor ─────────────────────────

/// Abre el editor de listas para una de "Mis listas": [existing] para
/// cambiarla, [start] para empezar con unas cartas (duplicar), o vacía.
/// Si hay un borrador sin guardar de esa lista, pregunta si recuperarlo.
Future<void> openMyDeckEditor(
  BuildContext context,
  WidgetRef ref, {
  required String playerId,
  required String playerName,
  PlayerDeck? existing,
  MyDeckDraft? start,
}) async {
  var from = start ??
      (existing == null
          ? null
          : MyDeckDraft(
              id: existing.id,
              name: existing.name,
              deckId: existing.deckId,
              cards: cardsOfMine(existing),
              featured: existing.featuredCard,
              notes: existing.notes,
            ));
  final draft = start == null ? await MyDecksApi.draft(existing?.id) : null;
  if (draft != null && context.mounted) {
    final use = await confirmDialog(
      context,
      title: 'Borrador sin guardar',
      message: '«${draft.name.isEmpty ? 'Sin nombre' : draft.name}» no se pudo guardar la última vez '
          '(sin conexión). ¿Lo recuperas?',
      confirm: 'Recuperar',
      cancel: 'Descartar',
    );
    if (use) {
      from = draft;
    } else {
      await MyDecksApi.clearDraft(existing?.id);
    }
  }
  if (!context.mounted) return;
  final meta = MyDeckMeta(
    deckId: from?.deckId,
    deckName: from?.deckId == null ? null : from?.name,
    notes: from?.notes ?? '',
  );
  final id = existing?.id;
  await Navigator.of(context).push(MaterialPageRoute<bool>(
    builder: (ctx) => DeckListEditorPage(
      target: DeckListTarget(
        tournamentId: '',
        tournamentName: '',
        date: DateTime.now(),
        playerId: playerId,
        playerName: playerName,
      ),
      title: id == null ? 'Nueva lista' : 'Editar lista',
      initial: from?.cards,
      initialFeatured: from?.featured,
      header: _MyDeckHeader(meta: meta),
      onSave: (cards, featured) async {
        // El nombre de la lista es el del mazo (de la base de mazos).
        final name = meta.deckName?.trim() ?? '';
        if (name.isEmpty) {
          showMessage(ctx, 'Elige el mazo de la lista.', error: true);
          return false;
        }
        final d = MyDeckDraft(
          id: id,
          name: name,
          deckId: meta.deckId,
          cards: cards,
          featured: featured,
          notes: meta.notes.text.trim().isEmpty ? null : meta.notes.text.trim(),
        );
        try {
          await ref.read(myDecksApiProvider).save(d);
          await MyDecksApi.clearDraft(id);
          if (ctx.mounted) showMessage(ctx, 'Lista guardada');
          return true;
        } catch (e) {
          // Sin conexión u otro fallo: borrador en el teléfono.
          await MyDecksApi.saveDraft(d);
          final why = e is AuthException ? e.message : 'No se pudo guardar.';
          if (ctx.mounted) {
            showMessage(ctx, '$why Quedó un borrador en el teléfono: se recupera al volver a abrirla.',
                error: true);
          }
          return false;
        }
      },
    ),
  ));
  meta.dispose();
}

/// Mazo y notas de una de "Mis listas" (mientras se edita). La lista se
/// llama como el mazo elegido y lleva su imagen.
class MyDeckMeta {
  MyDeckMeta({this.deckId, this.deckName, required String notes}) : notes = TextEditingController(text: notes);

  final TextEditingController notes;
  String? deckId;
  String? deckName;

  void dispose() => notes.dispose();
}

class _MyDeckHeader extends ConsumerStatefulWidget {
  const _MyDeckHeader({required this.meta});

  final MyDeckMeta meta;

  @override
  ConsumerState<_MyDeckHeader> createState() => _MyDeckHeaderState();
}

class _MyDeckHeaderState extends ConsumerState<_MyDeckHeader> {
  @override
  Widget build(BuildContext context) {
    final m = widget.meta;
    final decks = ref.watch(decksProvider).value ?? const <Deck>[];
    final deck = decks.where((d) => d.id == m.deckId).firstOrNull;
    // Mazo renombrado: el nombre de la lista lo sigue.
    if (deck != null) m.deckName = deck.name;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Mazo de la base de mazos (obligatorio): da el nombre y la imagen.
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: () async {
              // El selector devuelve el NOMBRE del mazo (no su id).
              final name = await showDeckPicker(context, current: deck?.name ?? m.deckName);
              if (name == null || !mounted) return;
              // Buscado en la base (también un mazo recién añadido).
              final key = name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
              final picked = (await ref.read(databaseProvider).select(ref.read(databaseProvider).decks).get())
                  .where((d) => d.deletedAt == null && d.normalizedName == key)
                  .firstOrNull;
              if (!mounted) return;
              setState(() {
                m.deckId = picked?.id;
                m.deckName = picked?.name ?? name.trim();
              });
            },
            icon: deck == null
                ? const Icon(Icons.style_outlined)
                : DeckImage(path: deck.imagePath, name: deck.name, width: 36),
            label: Text(deck == null ? 'Elegir mazo *' : deck.name,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text('La lista se llama como el mazo y lleva su imagen.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: m.notes,
            maxLength: 500,
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: 'Notas (opcional)',
              hintText: 'Ej.: side contra Frog',
              prefixIcon: Icon(Icons.notes),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Vista ─────────────────────────

/// Una de "Mis listas": la carta principal y las cartas en cuadrícula (una
/// imagen por copia). Editar abre el editor en formato lista (+ / −).
class MyDeckViewPage extends ConsumerWidget {
  const MyDeckViewPage({
    super.key,
    required this.id,
    required this.playerId,
    required this.playerName,
    required this.editable,
  });

  final String id;
  final String playerId;
  final String playerName;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(myDecksProvider(playerId));
    final list = all.value?.where((d) => d.id == id).firstOrNull;
    final cardDb = ref.watch(cardDbProvider).value;
    final decks = ref.watch(decksProvider).value ?? const <Deck>[];
    void act(String a) =>
        myDeckAction(context, ref, action: a, list: list!, playerId: playerId, playerName: playerName);
    return Scaffold(
      appBar: AppBar(
        title: NameTitle(list?.name ?? 'Lista'),
        actions: [
          if (list != null) ...[
            if (editable)
              IconButton(tooltip: 'Editar', icon: const Icon(Icons.edit_outlined), onPressed: () => act('edit')),
            IconButton(
                tooltip: 'Compartir (imagen o .ydk)', icon: const Icon(Icons.share), onPressed: () => act('share')),
            if (editable)
              PopupMenuButton<String>(
                tooltip: 'Más',
                onSelected: (a) async {
                  await myDeckAction(context, ref, action: a, list: list, playerId: playerId, playerName: playerName);
                  // Borrada: se vuelve a la lista.
                  if (a == 'delete' && context.mounted) {
                    final still = (await loadMyDecks(ref.read(databaseProvider), playerId)).any((d) => d.id == id);
                    if (!still && context.mounted) Navigator.of(context).maybePop();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'copy', child: Text('Duplicar')),
                  PopupMenuItem(value: 'delete', child: Text('Borrar', style: TextStyle(color: AppColors.loss))),
                ],
              ),
          ],
        ],
      ),
      body: AsyncView(
        value: all,
        builder: (_) {
          if (list == null) {
            return const EmptyState(icon: Icons.style_outlined, title: 'Esta lista ya no existe');
          }
          if (cardDb == null) return const Center(child: CircularProgressIndicator());
          final cards = cardsOfMine(list);
          final deck = decks.where((d) => d.id == list.deckId).firstOrNull;
          final featured = list.featuredCard == null ? null : cardDb.byId(list.featuredCard!);
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              NeonCard(
                child: Row(
                  children: [
                    if (featured != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CardImage(id: featured.id, name: featured.name, size: CardImageSize.art, width: 110),
                      )
                    else
                      DeckImage(path: deck?.imagePath, name: list.name, width: 72),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (featured != null) ...[
                                DeckImage(path: deck?.imagePath, name: list.name, width: 28),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: Text(list.name,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Main ${cards.main.length} · Extra ${cards.extra.length} · Side ${cards.side.length}',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                          Text('Editada el ${DateFormat('dd/MM/yy').format(list.updatedAt.toLocal())}',
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (list.notes != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(list.notes!, style: TextStyle(color: AppColors.textSecondary)),
                ),
              for (final w in validateDeck(cards, cardDb))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                  child: Text('⚠ $w', style: TextStyle(fontSize: 12, color: AppColors.draw)),
                ),
              for (final s in DeckSection.values)
                if (cards.of(s).isNotEmpty) ...[
                  SectionLabel('${s.label} (${cards.of(s).length})'),
                  DeckCardGrid(rows: groupedSection(cards, s, cardDb)),
                ],
            ],
          );
        },
      ),
    );
  }
}
