import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../core/auth/account.dart';
import '../../../core/db/app_database.dart';
import '../../decks/presentation/deck_image.dart';
import '../../decks/presentation/deck_picker.dart';
import '../../decks/presentation/decks_page.dart' show decksProvider;
import '../data/card_images.dart';
import '../data/my_decks.dart';
import 'deck_list_editor_page.dart';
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
                onTap: editable
                    ? () => openMyDeckEditor(context, ref, playerId: playerId, playerName: playerName, existing: d)
                    : () => _share(context, ref, d, decks[d.deckId]?.name),
                onAction: (a) => _action(context, ref, a, d, decks[d.deckId]?.name, full),
              ),
          ],
        );
      },
    );
  }

  Future<void> _action(
      BuildContext context, WidgetRef ref, String a, PlayerDeck d, String? deckName, bool full) async {
    switch (a) {
      case 'edit':
        await openMyDeckEditor(context, ref, playerId: playerId, playerName: playerName, existing: d);
      case 'copy':
        if (full) {
          showMessage(context, 'Puedes guardar como mucho $kMaxMyDecks listas. Borra alguna para guardar otra.',
              error: true);
          return;
        }
        await openMyDeckEditor(context, ref,
            playerId: playerId,
            playerName: playerName,
            start: MyDeckDraft(
              name: _copyName(d.name),
              deckId: d.deckId,
              cards: cardsOfMine(d),
              featured: d.featuredCard,
              notes: d.notes,
            ));
      case 'share':
        await _share(context, ref, d, deckName);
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

  static String _copyName(String name) {
    final n = '$name (copia)';
    return n.length > 40 ? n.substring(0, 40) : n;
  }

  Future<void> _share(BuildContext context, WidgetRef ref, PlayerDeck d, String? deckName) async {
    final option = await askDeckListShare(context);
    if (option == null || !context.mounted) return;
    await shareDeckLists(
      context,
      option: option,
      lists: [
        (
          target: DeckListTarget(
            tournamentId: '',
            tournamentName: d.name,
            date: d.updatedAt,
            playerId: playerId,
            playerName: playerName,
            deckName: deckName ?? d.name,
          ),
          cards: cardsOfMine(d),
          featured: d.featuredCard,
        ),
      ],
      db: ref.read(cardDbProvider).value,
      store: ref.read(cardImageStoreProvider),
    );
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
                  [if (deck != null) deck!.name, counts].join(' · '),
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
    name: from?.name ?? '',
    deckId: from?.deckId,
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
        final name = meta.name.text.trim();
        if (name.isEmpty) {
          showMessage(ctx, 'Ponle un nombre a la lista.', error: true);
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

/// Nombre, mazo y notas de una de "Mis listas" (mientras se edita).
class MyDeckMeta {
  MyDeckMeta({required String name, this.deckId, required String notes})
      : name = TextEditingController(text: name),
        notes = TextEditingController(text: notes);

  final TextEditingController name;
  final TextEditingController notes;
  String? deckId;

  void dispose() {
    name.dispose();
    notes.dispose();
  }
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: m.name,
            maxLength: 40,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nombre de la lista',
              hintText: 'Ej.: Blackwing v2 anti-Frog',
              prefixIcon: Icon(Icons.label_outline),
            ),
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(kFilterHeight)),
            onPressed: () async {
              final id = await showDeckPicker(context, current: m.deckId);
              if (id != null && mounted) setState(() => m.deckId = id);
            },
            icon: deck == null
                ? const Icon(Icons.style_outlined)
                : DeckImage(path: deck.imagePath, name: deck.name, width: 24),
            label: Text(deck == null ? 'Elegir mazo (opcional)' : deck.name),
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
