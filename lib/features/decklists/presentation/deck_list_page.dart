
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../data/card_images.dart';
import '../data/deck_lists_provider.dart';
import '../data/my_decks.dart';
import '../domain/card_db.dart';
import '../domain/deck_list.dart';
import '../../../core/auth/auth_providers.dart';
import 'card_image.dart';
import 'deck_list_editor_page.dart';
import 'deck_list_export.dart';

/// Ver la lista de un jugador: carta principal, Main/Extra/Side. Desde aquí
/// se comparte (imagen o .ydk), se edita o se borra. Si aún no
/// tiene lista, ofrece subirla.
class DeckListPage extends ConsumerWidget {
  const DeckListPage({super.key, required this.target});

  final DeckListTarget target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lists = ref.watch(tournamentDeckListsProvider(target.tournamentId));
    final db = ref.watch(cardDbProvider);
    final saved = lists.value?[target.playerId];
    final cards = saved == null ? null : cardsOf(saved);
    final cardDb = db.value;
    // Subir y corregir: el propio jugador del Top, el organizador y el
    // administrador. Borrar: solo desde el teléfono del organizador.
    final perms = ref.watch(permissionsProvider);
    final canEdit = perms.canEditDeckList(target.playerId);
    final canDelete = perms.savesDeckListsLocally;
    return Scaffold(
      appBar: AppBar(
        title: NameTitle('Lista de ${target.playerName}'),
        actions: [
          if (saved != null && cards != null) ...[
            IconButton(
              tooltip: 'Compartir (imagen o .ydk)',
              icon: const Icon(Icons.share),
              onPressed: () async {
                final option = await askDeckListShare(context);
                if (option == null || !context.mounted) return;
                await shareDeckLists(
                  context,
                  option: option,
                  lists: [(target: target, cards: cards, featured: saved.featuredCard)],
                  db: cardDb,
                  store: ref.read(cardImageStoreProvider),
                );
              },
            ),
            if (canEdit)
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'edit' => _edit(context, cards, saved),
                'delete' => _delete(context, ref),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Editar lista')),
                if (canDelete) const PopupMenuItem(value: 'delete', child: Text('Borrar lista')),
              ],
            ),
          ],
        ],
      ),
      body: AsyncView(
        value: lists,
        builder: (_) {
          if (saved == null || cards == null) {
            return EmptyState(
              icon: Icons.style_outlined,
              title: 'Sin lista todavía',
              subtitle: canEdit
                  ? (perms.playerId == target.playerId
                      ? 'Sube tu lista: importa tu .ydk o escríbela a mano.'
                      : 'Importa el .ydk del jugador o escribe la lista a mano.')
                  : 'Todavía no se subió esta lista.',
              action: canEdit
                  ? FilledButton.icon(
                      onPressed: () => _upload(context, ref),
                      icon: const Icon(Icons.add),
                      label: const Text('Subir lista'),
                    )
                  : null,
            );
          }
          if (cardDb == null) {
            return db.hasError
                ? Center(child: Text('Error al leer la base de cartas: ${db.error}'))
                : const Center(child: CircularProgressIndicator());
          }
          final featured = saved.featuredCard == null ? null : cardDb.byId(saved.featuredCard!);
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              NeonCard(
                child: Row(
                  children: [
                    if (featured != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: CardImage(
                            id: featured.id,
                            name: featured.name,
                            size: CardImageSize.art,
                            width: 110),
                      ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (target.position != null)
                            Text('${target.position}º lugar',
                                style: TextStyle(
                                    fontWeight: FontWeight.w900, color: AppColors.neon)),
                          Text(target.playerName,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                          Text(target.deckName ?? 'Sin mazo',
                              style: TextStyle(color: AppColors.textSecondary)),
                          const SizedBox(height: 6),
                          Text(
                            'Main ${cards.main.length} · Extra ${cards.extra.length} · '
                            'Side ${cards.side.length}',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              for (final w in validateDeck(cards, cardDb))
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
                  child: Text('⚠ $w',
                      style: TextStyle(fontSize: 12, color: AppColors.draw)),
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

  /// Subir la lista: el propio jugador puede partir de una de "Mis listas"
  /// (se copia: cambiarla después no cambia la del torneo).
  Future<void> _upload(BuildContext context, WidgetRef ref) async {
    final mine = ref.read(permissionsProvider).playerId == target.playerId;
    final db = ref.read(databaseProvider);
    final lists = !mine
        ? const <PlayerDeck>[]
        : await loadMyDecks(db, target.playerId);
    if (!context.mounted) return;
    if (lists.isEmpty) {
      await _edit(context, null, null);
      return;
    }
    final picked = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('¿Usas una de tus listas?', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
            for (final d in lists)
              ListTile(
                leading: const Icon(Icons.style_outlined),
                title: Text(d.name),
                subtitle: Text('Main ${cardsOfMine(d).main.length} · '
                    'editada el ${DateFormat('dd/MM/yy').format(d.updatedAt.toLocal())}'),
                onTap: () => Navigator.pop(ctx, d),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Empezar de cero'),
              subtitle: const Text('Importar un .ydk o escribirla a mano'),
              onTap: () => Navigator.pop(ctx, 'new'),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked is PlayerDeck) {
      await _edit(context, cardsOfMine(picked), null, featured: picked.featuredCard);
    } else {
      await _edit(context, null, null);
    }
  }

  Future<void> _edit(BuildContext context, DeckCards? cards, DeckList? saved, {int? featured}) {
    return Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => DeckListEditorPage(
        target: target,
        initial: cards,
        initialFeatured: saved?.featuredCard ?? featured,
        initialSecondary: saved?.secondaryCard,
        initialBackground: saved?.backgroundCard,
      ),
    ));
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDialog(context,
        title: 'Borrar lista',
        message: '¿Borrar la lista de ${target.playerName}?',
        confirm: 'Borrar',
        danger: true);
    if (!ok || !context.mounted) return;
    await runGuarded(context,
        () => ref.read(tournamentsDaoProvider).deleteDeckList(target.tournamentId, target.playerId));
  }
}

/// Cartas de la sección, una imagen por copia (3 copias = 3 cartas).
class DeckCardGrid extends StatelessWidget {
  const DeckCardGrid({super.key, required this.rows});

  final List<(YgoCard, int)> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (card, n) in rows)
            for (var i = 0; i < n; i++)
              Tooltip(
                message: card.name,
                child: CardImage(id: card.id, name: card.name, width: 62),
              ),
        ],
      ),
    );
  }
}
