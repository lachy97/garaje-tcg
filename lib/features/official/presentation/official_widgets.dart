import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../core/db/app_database.dart';
import '../../../core/db/database_provider.dart';
import '../../decks/presentation/deck_image.dart';
import '../../decks/presentation/deck_picker.dart';
import '../../players/presentation/players_page.dart';
import '../data/official_repository.dart';
import '../domain/official.dart';

/// "Sáb, 28 dic 2026" a partir de 'AAAA-MM-DD'.
String officialDay(String day) {
  final d = DateTime.tryParse(day);
  return d == null ? day : DateFormat('EEE, d MMM yyyy', 'es').format(d);
}

/// Una partida: jugador y mazo a cada lado y el marcador en medio. El
/// ganador en el color del acento. [onTap]: solo quien puede anotar.
class OfficialMatchTile extends ConsumerWidget {
  const OfficialMatchTile({super.key, required this.match, this.onTap, this.subtitle});

  final OfficialMatch match;
  final VoidCallback? onTap;

  /// Línea pequeña arriba (p. ej. la sesión, en el perfil y el cara a cara).
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(officialPlayerNamesProvider).value ?? const {};
    final decks = ref.watch(officialDecksProvider).value ?? const {};
    final o = outcomeOf(match);
    Widget side(String playerId, String? deckId, bool won, {required bool left}) {
      final deck = deckId == null ? null : decks[deckId];
      final name = Text(
        names[playerId] ?? '—',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: left ? TextAlign.left : TextAlign.right,
        style: TextStyle(
          fontWeight: won ? FontWeight.w900 : FontWeight.w600,
          color: won ? AppColors.neon : AppColors.textPrimary,
        ),
      );
      final deckName = Text(
        deck?.name ?? 'Sin mazo',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: left ? TextAlign.left : TextAlign.right,
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      );
      final image = DeckImage(path: deck?.imagePath, name: deck?.name ?? '?', width: 34);
      final text = Expanded(
        child: Column(
          crossAxisAlignment: left ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [name, deckName],
        ),
      );
      return Expanded(
        child: Row(
          children: left
              ? [image, const SizedBox(width: 8), text]
              : [text, const SizedBox(width: 8), image],
        ),
      );
    }

    final pending = o == OfficialOutcome.pending;
    return NeonCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(subtitle!,
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ),
          Row(
            children: [
              side(match.player1Id, match.deck1Id, o == OfficialOutcome.p1, left: true),
              SizedBox(
                width: 64,
                child: Column(
                  children: [
                    Text(
                      scoreText(match),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: pending ? 14 : 18,
                        fontWeight: FontWeight.w900,
                        color: pending ? AppColors.textSecondary : AppColors.textPrimary,
                      ),
                    ),
                    if (pending || o == OfficialOutcome.draw)
                      Text(pending ? 'Pendiente' : 'Empate',
                          style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              side(match.player2Id, match.deck2Id, o == OfficialOutcome.p2, left: false),
            ],
          ),
          if (match.note != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(match.note!,
                  style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: AppColors.textSecondary)),
            ),
        ],
      ),
    );
  }
}

/// Récord "V-D-E" grande con el % de victorias.
class OfficialRecordLine extends StatelessWidget {
  const OfficialRecordLine({super.key, required this.record});

  final OfficialRecord record;

  @override
  Widget build(BuildContext context) {
    Widget cell(String label, String value, Color color) => Expanded(
          child: Column(
            children: [
              Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: color)),
              Text(label, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            ],
          ),
        );
    return NeonCard(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          cell('Partidas', '${record.played}', AppColors.textPrimary),
          cell('Victorias', '${record.wins}', AppColors.win),
          cell('Derrotas', '${record.losses}', AppColors.loss),
          cell('Empates', '${record.draws}', AppColors.draw),
          cell('% victorias', '${(record.winRate * 100).round()}%', AppColors.neon),
        ],
      ),
    );
  }
}

// ───────────────────────────── Formularios ─────────────────────────────

/// Elegir una ficha de jugador (búsqueda por apodo o nombre). [exclude]: el
/// rival ya elegido.
Future<Player?> pickOfficialPlayer(BuildContext context, {String? exclude}) => showModalBottomSheet<Player>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PlayerPicker(exclude: exclude),
    );

class _PlayerPicker extends ConsumerStatefulWidget {
  const _PlayerPicker({this.exclude});

  final String? exclude;

  @override
  ConsumerState<_PlayerPicker> createState() => _PlayerPickerState();
}

class _PlayerPickerState extends ConsumerState<_PlayerPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = [
      for (final p in ref.watch(playersProvider(_q)).value ?? const <Player>[])
        if (p.id != widget.exclude) p,
    ];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Buscar jugador', prefixIcon: Icon(Icons.search)),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('Ningún jugador coincide'))
                : ListView(
                    children: [
                      for (final p in list)
                        ListTile(
                          leading: const Icon(Icons.person_outline),
                          title: Text(p.nickname),
                          subtitle: p.fullName == null ? null : Text('«${p.fullName}»'),
                          onTap: () => Navigator.pop(context, p),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Crear o editar una sesión: nombre, día y notas.
Future<({String name, DateTime day, String? notes})?> showOfficialSessionForm(
  BuildContext context, {
  OfficialSession? session,
}) =>
    showDialog(context: context, builder: (_) => _SessionForm(session: session));

class _SessionForm extends StatefulWidget {
  const _SessionForm({this.session});

  final OfficialSession? session;

  @override
  State<_SessionForm> createState() => _SessionFormState();
}

class _SessionFormState extends State<_SessionForm> {
  late final _name = TextEditingController(text: widget.session?.name ?? '');
  late final _notes = TextEditingController(text: widget.session?.notes ?? '');
  late DateTime _day = DateTime.tryParse(widget.session?.day ?? '') ?? DateTime.now();

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _name.text.trim().isNotEmpty;
    return AlertDialog(
      title: Text(widget.session == null ? 'Nueva sesión oficial' : 'Editar sesión'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.session == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nombre', hintText: 'Ej.: Retos de diciembre'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(DateFormat('EEEE d MMMM yyyy', 'es').format(_day)),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: _day,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(DateTime.now().year + 2),
                );
                if (d != null) setState(() => _day = d);
              },
            ),
            TextField(
              controller: _notes,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notas (opcional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, (name: _name.text.trim(), day: _day, notes: _notes.text.trim()))
              : null,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

typedef OfficialPairing = ({String player1Id, String player2Id, String? deck1Id, String? deck2Id, String? note});

/// Emparejar dos jugadores (con su mazo) o cambiar una partida.
Future<OfficialPairing?> showOfficialMatchForm(BuildContext context, {OfficialMatch? match}) =>
    showDialog(context: context, builder: (_) => _MatchForm(match: match));

class _MatchForm extends ConsumerStatefulWidget {
  const _MatchForm({this.match});

  final OfficialMatch? match;

  @override
  ConsumerState<_MatchForm> createState() => _MatchFormState();
}

class _MatchFormState extends ConsumerState<_MatchForm> {
  late String? _p1 = widget.match?.player1Id;
  late String? _p2 = widget.match?.player2Id;
  late String? _d1 = widget.match?.deck1Id;
  late String? _d2 = widget.match?.deck2Id;
  late final _note = TextEditingController(text: widget.match?.note ?? '');

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _player(int slot) async {
    final p = await pickOfficialPlayer(context, exclude: slot == 1 ? _p2 : _p1);
    if (p != null) setState(() => slot == 1 ? _p1 = p.id : _p2 = p.id);
  }

  Future<void> _deck(int slot, String? current) async {
    final name = await showDeckPicker(context, current: current);
    if (name == null || !mounted) return;
    final deck = await ref.read(databaseProvider).decksDao.findOrCreate(name);
    if (mounted) setState(() => slot == 1 ? _d1 = deck.id : _d2 = deck.id);
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(officialPlayerNamesProvider).value ?? const {};
    final decks = ref.watch(officialDecksProvider).value ?? const {};
    Widget slot(int n, String? player, String? deck) {
      final d = deck == null ? null : decks[deck];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel('Jugador $n', padding: const EdgeInsets.only(top: 8, bottom: 4)),
          OutlinedButton.icon(
            onPressed: () => _player(n),
            icon: const Icon(Icons.person_outline),
            label: Text(player == null ? 'Elegir jugador' : names[player] ?? '—'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: () => _deck(n, d?.name),
            icon: d == null
                ? const Icon(Icons.style_outlined)
                : DeckImage(path: d.imagePath, name: d.name, width: 22),
            label: Text(d?.name ?? 'Mazo (opcional)'),
          ),
        ],
      );
    }

    final ok = _p1 != null && _p2 != null && _p1 != _p2;
    return AlertDialog(
      title: Text(widget.match == null ? 'Nueva partida' : 'Editar partida'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            slot(1, _p1, _d1),
            const SizedBox(height: 8),
            Center(child: Text('vs', style: TextStyle(fontWeight: FontWeight.w900, color: AppColors.textSecondary))),
            slot(2, _p2, _d2),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nota (opcional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, (
                    player1Id: _p1!,
                    player2Id: _p2!,
                    deck1Id: _d1,
                    deck2Id: _d2,
                    note: _note.text.trim(),
                  ))
              : null,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

/// Anotar el marcador: rápidos (2-0, 2-1, 1-2, 0-2, 1-1) o a mano.
Future<(int, int, int)?> showOfficialScoreDialog(
  BuildContext context, {
  required String name1,
  required String name2,
  OfficialMatch? match,
}) =>
    showDialog(
      context: context,
      builder: (_) => _ScoreDialog(name1: name1, name2: name2, match: match),
    );

class _ScoreDialog extends StatefulWidget {
  const _ScoreDialog({required this.name1, required this.name2, this.match});

  final String name1;
  final String name2;
  final OfficialMatch? match;

  @override
  State<_ScoreDialog> createState() => _ScoreDialogState();
}

class _ScoreDialogState extends State<_ScoreDialog> {
  late int _g1 = widget.match?.games1 ?? 0;
  late int _gd = widget.match?.gamesDraw ?? 0;
  late int _g2 = widget.match?.games2 ?? 0;

  @override
  Widget build(BuildContext context) {
    final error = validateScore(_g1, _gd, _g2);
    Widget quick(int a, int b, [int d = 0]) {
      final on = _g1 == a && _g2 == b && _gd == d;
      return ChoiceChip(
        label: Text(d > 0 ? '$a-$d-$b' : '$a-$b', style: const TextStyle(fontWeight: FontWeight.w800)),
        selected: on,
        onSelected: (_) => setState(() {
          _g1 = a;
          _g2 = b;
          _gd = d;
        }),
      );
    }

    Widget row(String label, int value, ValueChanged<int> set) => Row(
          children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            NumberStepper(value: value, min: 0, max: 3, onChanged: (v) => setState(() => set(v))),
          ],
        );
    final o = error != null
        ? null
        : _g1 > _g2
            ? 'Gana ${widget.name1}'
            : _g2 > _g1
                ? 'Gana ${widget.name2}'
                : 'Empate';
    return AlertDialog(
      title: const Text('Resultado'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${widget.name1}  vs  ${widget.name2}',
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [quick(2, 0), quick(2, 1), quick(1, 2), quick(0, 2), quick(1, 1), quick(1, 1, 1)],
            ),
            const SizedBox(height: 12),
            row(widget.name1, _g1, (v) => _g1 = v),
            row('Juegos empatados', _gd, (v) => _gd = v),
            row(widget.name2, _g2, (v) => _g2 = v),
            const SizedBox(height: 8),
            Text(
              error ?? o!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: error != null ? AppColors.loss : AppColors.neon,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: error == null ? () => Navigator.pop(context, (_g1, _gd, _g2)) : null,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
