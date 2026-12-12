import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/export/export_models.dart';
import '../../../app/theme.dart';
import '../../../app/widgets/brand.dart';
import '../../../app/widgets/common.dart';
import '../../../app/widgets/table_export.dart';
import '../data/card_images.dart';
import '../domain/card_db.dart';
import '../domain/deck_list.dart';
import 'deck_list_editor_page.dart' show DeckListTarget;

// ───────────────────────── Color de fondo ─────────────────────────

/// Color medio de una imagen (muestreando píxeles).
Future<Color?> averageColor(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
    final frame = await codec.getNextFrame();
    final img = frame.image;
    codec.dispose();
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    if (data == null) return null;
    var r = 0, g = 0, b = 0, n = 0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4 * 3) {
      r += data.getUint8(i);
      g += data.getUint8(i + 1);
      b += data.getUint8(i + 2);
      n++;
    }
    if (n == 0) return null;
    return Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  } catch (_) {
    return null;
  }
}

/// Fondo que contrasta con la ilustración: el tono opuesto al dominante, y
/// oscuro si la ilustración es clara (o claro si es oscura).
Color contrastBackground(Color dominant) {
  final hsl = HSLColor.fromColor(dominant);
  final light = dominant.computeLuminance() > 0.35;
  return HSLColor.fromAHSL(
    1,
    (hsl.hue + 180) % 360,
    math.min(math.max(hsl.saturation, 0.35), 0.75),
    light ? 0.13 : 0.78,
  ).toColor();
}

/// Fondo acorde con la ilustración: su mismo tono, oscuro y algo saturado
/// (el texto va en blanco encima).
Color harmonyBackground(Color dominant) {
  final hsl = HSLColor.fromColor(dominant);
  return HSLColor.fromAHSL(
    1,
    hsl.hue,
    math.min(math.max(hsl.saturation, 0.3), 0.65),
    0.17,
  ).toColor();
}

/// Texto legible sobre [bg].
Color textOn(Color bg) => bg.computeLuminance() > 0.4 ? const Color(0xFF0B0B0D) : Colors.white;

// ───────────────────────── Exportar ─────────────────────────

/// Qué compartir de una lista: la imagen o el archivo .ydk.
enum DeckListShare { image, ydk }

/// Menú de compartir de una o varias listas: imagen o .ydk.
Future<DeckListShare?> askDeckListShare(BuildContext context, {int count = 1}) =>
    showModalBottomSheet<DeckListShare>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('Compartir las $count listas',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(count > 1 ? 'Imágenes' : 'Imagen'),
              subtitle: const Text('1440 × 1100, con la ilustración de la carta principal'),
              onTap: () => Navigator.pop(ctx, DeckListShare.image),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text(count > 1 ? 'Archivos .ydk' : 'Archivo .ydk'),
              subtitle: const Text('Para importar la lista en el simulador'),
              onTap: () => Navigator.pop(ctx, DeckListShare.ydk),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

/// Una lista para compartir: de quién es, sus cartas y la carta principal.
typedef DeckListEntry = ({DeckListTarget target, DeckCards cards, int? featured});

/// Todo lo que necesita la imagen (archivos ya en el teléfono).
class DeckListArt {
  const DeckListArt({
    required this.target,
    required this.cards,
    required this.db,
    required this.small,
    this.featured,
    this.featuredArt,
  });

  final DeckListTarget target;
  final DeckCards cards;
  final CardDb db;
  /// Imágenes (JPEG) de las cartas y de la ilustración principal: en memoria,
  /// igual en Android y en la web.
  final Map<int, Uint8List> small;
  final YgoCard? featured;
  final Uint8List? featuredArt;

  String get positionLabel => switch (target.position) {
        null => '',
        1 => 'CAMPEÓN',
        final p => '$pº LUGAR',
      };
}

/// Evita lanzar dos exportaciones a la vez (doble toque).
bool _exporting = false;

String _shareText(DeckListTarget t) => '${t.position == null ? '' : '${t.position}º · '}'
    '${t.playerName} · ${t.deckName ?? ''} · ${t.tournamentName}';

/// Comparte una o varias listas según [option]: imágenes (todas juntas en el
/// mismo menú de compartir) o archivos .ydk.
Future<void> shareDeckLists(
  BuildContext context, {
  required DeckListShare option,
  required List<DeckListEntry> lists,
  required CardDb? db,
  required CardImageStore store,
}) async {
  if (lists.isEmpty || _exporting) return;
  _exporting = true;
  try {
    if (option == DeckListShare.ydk) {
      await _shareYdk(lists);
      return;
    }
    if (db == null) {
      showMessage(context, 'La base de cartas aún no está lista.', error: true);
      return;
    }
    final files = <XFile>[];
    // Nombre de cada archivo (único). XFile.fromData pierde el nombre en
    // Android y share_plus les ponía a todas uno casi igual: WhatsApp las
    // tomaba por la misma imagen y mandaba la primera repetida.
    final names = <String>[];
    var missing = 0;
    for (var i = 0; i < lists.length; i++) {
      if (!context.mounted) return;
      showMessage(
          context,
          lists.length == 1
              ? 'Preparando la imagen…'
              : 'Preparando imagen ${i + 1} de ${lists.length}…');
      // Las imágenes compartidas siempre se dibujan en oscuro.
      final file = await AppColors.runDark(() async {
        final (spec, faltan) = await _deckListSpec(lists[i], db: db, store: store);
        missing += faltan;
        if (!context.mounted) return null;
        // En memoria (también en la web, que no tiene carpetas).
        final r = await renderExportBytes(context, spec);
        return r == null ? null : (XFile.fromData(r.$1, mimeType: 'image/png', name: r.$2), r.$2);
      });
      if (file != null) {
        files.add(file.$1);
        names.add(_uniqueName(file.$2, names));
      }
    }
    if (!context.mounted || files.isEmpty) return;
    if (missing > 0) {
      showMessage(context, '$missing carta(s) sin imagen (sin conexión): salen con su nombre.',
          error: true);
    }
    await SharePlus.instance.share(ShareParams(
      files: files,
      fileNameOverrides: names,
      text: lists.length == 1
          ? _shareText(lists.first.target)
          : 'Listas del Top ${lists.length} · ${lists.first.target.tournamentName}',
    ));
  } catch (e) {
    if (context.mounted) showMessage(context, 'No se pudo compartir: $e', error: true);
  } finally {
    _exporting = false;
  }
}

Future<void> _shareYdk(List<DeckListEntry> lists) async {
  final files = <XFile>[];
  final names = <String>[];
  for (final l in lists) {
    final t = l.target;
    final name = '${t.position == null ? '' : '${t.position}_'}'
            '${t.playerName}_${t.deckName ?? 'mazo'}'
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_');
    final file = _uniqueName('$name.ydk', names);
    names.add(file);
    files.add(XFile.fromData(utf8.encode(l.cards.toYdk()), mimeType: 'text/plain', name: file));
  }
  await SharePlus.instance.share(ShareParams(
    files: files,
    fileNameOverrides: names,
    text: lists.length == 1
        ? _shareText(lists.first.target)
        : 'Listas del Top ${lists.length} · ${lists.first.target.tournamentName}',
  ));
}

/// [name] sin repetir entre [taken] (añade _2, _3… antes de la extensión).
String _uniqueName(String name, List<String> taken) {
  if (!taken.contains(name)) return name;
  final dot = name.lastIndexOf('.');
  final base = dot < 0 ? name : name.substring(0, dot);
  final ext = dot < 0 ? '' : name.substring(dot);
  var n = 2;
  while (taken.contains('${base}_$n$ext')) {
    n++;
  }
  return '${base}_$n$ext';
}

/// Prepara la imagen de una lista (descarga las cartas que falten).
/// Devuelve la especificación y cuántas cartas quedaron sin imagen.
Future<(ExportSpec<int>, int)> _deckListSpec(
  DeckListEntry entry, {
  required CardDb db,
  required CardImageStore store,
}) async {
  final (:target, :cards, :featured) = entry;
  // 1) Imágenes de todas las cartas (se descargan las que falten).
  final ids = {...cards.main, ...cards.extra, ...cards.side};
  final small = <int, Uint8List>{};
  var missing = 0;
  await Future.wait([
    for (final id in ids)
      store.bytes(id, CardImageSize.small).then((f) {
        if (f == null) {
          missing++;
        } else {
          small[id] = f;
        }
      }),
  ]);
  // 2) Ilustración principal.
  final mainId = featured ?? _fallbackFeatured(cards, db);
  final featuredArt = mainId == null ? null : await store.bytes(mainId, CardImageSize.art);

  final data = DeckListArt(
    target: target,
    cards: cards,
    db: db,
    small: small,
    featured: mainId == null ? null : db.byId(mainId),
    featuredArt: featuredArt,
  );
  final poster = DeckListPoster(data: data);
  final position = target.position == null ? '' : '${target.position}_';
  return (
    ExportSpec<int>(
      heading: 'LISTA · ${target.playerName}',
      items: const [],
      page: poster,
      contentWidth: DeckListPoster.width,
      summaryHeightEstimate: DeckListPoster.height,
      legend: '',
      fileBase: 'lista_$position${_fileSafe(target.playerName)}_'
          '${_fileSafe(target.tournamentName)}',
      shareText: _shareText(target),
      preload: [
        for (final f in small.values) MemoryImage(f),
        if (featuredArt != null) MemoryImage(featuredArt),
      ],
    ),
    missing,
  );
}

int? _fallbackFeatured(DeckCards cards, CardDb db) {
  for (final id in cards.main) {
    if (db.byId(id)?.group == CardGroup.monster) return id;
  }
  return cards.main.firstOrNull ?? cards.extra.firstOrNull;
}

String _fileSafe(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');

// ───────────────────────── Piezas comunes ─────────────────────────

/// Imagen pequeña de una carta (o su nombre si no se pudo descargar).
class _CardTile extends StatelessWidget {
  const _CardTile({required this.card, required this.file, required this.size});

  final YgoCard card;
  final Uint8List? file;
  final Size size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: size,
      child: file != null
          ? Image.memory(file!, fit: BoxFit.cover, filterQuality: FilterQuality.medium, gaplessPlayback: true)
          : Container(
              color: const Color(0xFF223338),
              padding: const EdgeInsets.all(3),
              alignment: Alignment.center,
              child: Text(card.name,
                  textAlign: TextAlign.center,
                  maxLines: 5,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Inter', fontSize: size.width * 0.13, color: const Color(0xFFF8F5EE))),
            ),
    );
  }
}

/// Una carta por copia, en el orden de la lista agrupada.
List<YgoCard> _everyCopy(DeckCards cards, DeckSection s, CardDb db) => [
      for (final (card, n) in groupedSection(cards, s, db))
        for (var i = 0; i < n; i++) card,
    ];

/// Tamaño de carta para [n] cartas en una zona de [width] × [height]: el del
/// diseño ([base]) si caben en [minCols] columnas; si no, el mayor que quepa
/// (más columnas o más filas, con la proporción del diseño).
Size fitCards({
  required int n,
  required double width,
  required double height,
  required Size base,
  required int minCols,
  required double gap,
  required double rowGap,
}) {
  if (n <= minCols * ((height + rowGap) / (base.height + rowGap)).floor()) return base;
  final ratio = base.width / base.height;
  var best = 0.0;
  for (var cols = minCols; cols <= 30; cols++) {
    final rows = (n / cols).ceil();
    final byW = (width - (cols - 1) * gap) / cols;
    final byH = ((height - (rows - 1) * rowGap) / rows) * ratio;
    best = math.max(best, math.min(byW, byH));
  }
  final w = math.min(best, base.width).floorToDouble();
  return Size(w, (w / ratio).floorToDouble());
}

// ───────────────────────── Imagen de la lista ─────────────────────────

/// Colores y letras del diseño de Figma ("Yu-Gi-Oh! · Decklist export
/// template", 1440 × 1100).
abstract final class _Dk {
  static const canvas = Color(0xFF101C20);
  static const base = Color(0xFF1D2F33);
  static const ink = Color(0xFFF8F5EE);
  static const muted = Color(0xFFBBCBC7);
  static const gold = Color(0xFFF2D58A);
  static const onGold = Color(0xFF22271E);

  static TextStyle inter(double size, double height, FontWeight w, double spacing,
          {Color color = ink}) =>
      TextStyle(
        fontFamily: 'Inter',
        fontSize: size,
        height: height / size,
        fontWeight: w,
        letterSpacing: spacing,
        color: color,
      );

  static TextStyle mono(double size, double height, double spacing, {Color color = ink}) => TextStyle(
        fontFamily: 'IBMPlexMono',
        fontSize: size,
        height: height / size,
        fontWeight: FontWeight.w500,
        letterSpacing: spacing,
        color: color,
      );
}

/// Imagen de la lista (diseño de Figma, 1440 × 1100):
/// - fondo verde azulado; a la derecha, la ilustración de la carta principal
///   en todo el alto, que se funde hacia la izquierda y hacia abajo;
/// - arriba a la izquierda: logo, GARAGE TCG, torneo y fecha, puesto (dorado),
///   jugador y el mazo en grande;
/// - MAIN DECK (panel morado, 10 por fila), SIDE DECK (turquesa) y EXTRA DECK
///   (marrón), una imagen por copia; con más de 40 cartas en el Main o más de
///   15 en Side/Extra, las cartas se achican para que quepa todo;
/// - al pie, "YU-GI-OH! / DECKLIST" y "GARAGE TCG · EDISON FORMAT".
class DeckListPoster extends StatelessWidget {
  const DeckListPoster({super.key, required this.data});

  final DeckListArt data;

  static const width = 1440.0;
  static const height = 1100.0;

  static const _left = 52.0;
  static const _gridW = 798.0;

  /// Paneles: (sección, título, color del título, fondo, borde).
  static const _sections = [
    (DeckSection.main, 'MAIN DECK', Color(0xFFDBC9FA), Color(0xFF2B263B), Color(0xFF73638B)),
    (DeckSection.side, 'SIDE DECK', Color(0xFFA6E4DD), Color(0xFF17353A), Color(0xFF467D7D)),
    (DeckSection.extra, 'EXTRA DECK', Color(0xFFF2D58A), Color(0xFF362D25), Color(0xFF8D7249)),
  ];

  @override
  Widget build(BuildContext context) {
    final d = data;
    final t = d.target;

    Widget section(DeckSection s, String title, Color titleColor, Color bg, Color border) {
      final isMain = s == DeckSection.main;
      final cards = _everyCopy(d.cards, s, d.db);
      // Main: 4 filas de 10 cartas de 70 × 100. Side y Extra: 1 fila de 15
      // cartas de 46 × 66.
      final pad = isMain ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10) : const EdgeInsets.symmetric(horizontal: 11, vertical: 8);
      final gap = isMain ? 8.0 : 6.0;
      final rowGap = isMain ? 7.0 : 6.0;
      final size = fitCards(
        n: cards.length,
        width: _gridW - 2 - pad.horizontal,
        height: isMain ? 4 * 100 + 3 * 7 : 66,
        base: isMain ? const Size(70, 100) : const Size(46, 66),
        minCols: isMain ? 10 : 15,
        gap: gap,
        rowGap: rowGap,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: _gridW,
            height: 22,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: _Dk.inter(17, 22, FontWeight.w700, 1.1, color: titleColor)),
                Text('${cards.length} CARTAS', style: _Dk.mono(15, 22, 0.65)),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Container(
            width: _gridW,
            padding: pad,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: border),
            ),
            child: Wrap(
              spacing: gap,
              runSpacing: rowGap,
              children: [for (final c in cards) _CardTile(card: c, file: d.small[c.id], size: size)],
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: width,
      height: height,
      child: Material(
        color: _Dk.canvas,
        child: Stack(
          children: [
            // Ilustración de la carta principal, con sus fundidos.
            const Positioned.fill(child: ColoredBox(color: _Dk.base)),
            if (d.featuredArt != null)
              Positioned(
                left: 607,
                top: 0,
                right: 0,
                bottom: 0,
                child: Image.memory(d.featuredArt!,
                    fit: BoxFit.cover, filterQuality: FilterQuality.high, gaplessPlayback: true),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Color(0xFF1D2F33),
                      Color(0xFF1D2F33),
                      Color(0xF51D2F33),
                      Color(0xAD1D2F33),
                      Color(0x051D2F33),
                      Color(0x001D2F33),
                    ],
                    stops: [0, 0.425, 0.5, 0.575, 0.705, 1],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x1A0A1318), Color(0x000A1318), Color(0x000A1318), Color(0xFC0A1318)],
                    stops: [0, 0.16, 0.72, 1],
                  ),
                ),
              ),
            ),
            // Logo (recortado a su dibujo: el PNG tiene margen alrededor).
            Positioned(
              left: _left,
              top: 44,
              width: 84,
              height: 72,
              child: FittedBox(
                child: ClipRect(
                  child: Align(
                    alignment: const Alignment(0, -0.015),
                    widthFactor: 860 / 1024,
                    heightFactor: 817 / 1024,
                    child: Image.asset(BrandAssets.logo,
                        width: 1024, height: 1024, filterQuality: FilterQuality.high),
                  ),
                ),
              ),
            ),
            // GARAGE TCG, torneo y fecha.
            Positioned(
              left: _left + 105,
              top: 43,
              width: 700,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('GARAGE TCG', style: _Dk.inter(42, 48, FontWeight.w900, -1.3)),
                  const SizedBox(height: 2),
                  Text(
                    '${t.tournamentName.toUpperCase().replaceAll(' · ', ' ')}  /  '
                    '${DateFormat('dd/MM/yy').format(t.date)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _Dk.mono(17, 24, 0.75, color: _Dk.muted),
                  ),
                ],
              ),
            ),
            Positioned(
              left: _left,
              top: 43 + 87,
              width: 796,
              height: 1,
              child: const ColoredBox(color: Color(0x80728B88)),
            ),
            // Puesto y jugador.
            Positioned(
              left: _left,
              top: 43 + 105,
              width: 796,
              height: 30,
              child: Row(
                children: [
                  if (d.positionLabel.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                      decoration: BoxDecoration(color: _Dk.gold, borderRadius: BorderRadius.circular(3)),
                      child: Text(d.positionLabel,
                          style: _Dk.inter(16, 22, FontWeight.w700, 1, color: _Dk.onGold)),
                    ),
                    const SizedBox(width: 14),
                  ],
                  Flexible(
                    child: Text(t.playerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _Dk.inter(24, 30, FontWeight.w700, -0.3)),
                  ),
                ],
              ),
            ),
            // Mazo (se achica si el nombre es muy largo).
            Positioned(
              left: _left,
              top: 43 + 154,
              width: 796,
              height: 81,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(t.deckName ?? 'Sin mazo', style: _Dk.inter(69, 81, FontWeight.w900, -2.8)),
              ),
            ),
            // Main, Side y Extra.
            Positioned(
              left: _left,
              top: 296,
              width: _gridW,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (s, title, color, bg, border) in _sections)
                    if (d.cards.of(s).isNotEmpty) ...[
                      section(s, title, color, bg, border),
                      const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
            // Pie.
            Positioned(
              left: _left,
              top: 1022,
              right: _left,
              child: Column(
                children: [
                  const SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: Color(0x669BB4AE))),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('YU-GI-OH!  /  DECKLIST', style: _Dk.mono(14, 20, 1, color: _Dk.muted)),
                      Text('GARAGE TCG  ·  EDISON FORMAT', style: _Dk.mono(14, 20, 1)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
