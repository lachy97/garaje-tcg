import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_image_compress/flutter_image_compress.dart';

import '../db/app_database.dart';
import 'app_paths.dart';

/// Prefijo de las fotos propias de mazo guardadas dentro de la base (viajan
/// con la sincronización a todos los teléfonos y a la web).
const kDeckPhotoPrefix = 'data:image/jpeg;base64,';

/// Tope de lo que se guarda (el servidor acepta filas de hasta 64 KB).
const _maxChars = 40 * 1024;

/// Reduce una foto a un JPEG pequeño (~256 px) y la devuelve como `data:`
/// para guardarla en `decks.image_path`. null si no se pudo.
Future<String?> deckPhotoDataUri(Uint8List bytes) async {
  for (final (size, quality) in [(256, 80), (224, 70), (192, 60), (160, 55)]) {
    final out = await FlutterImageCompress.compressWithList(
      bytes,
      minWidth: size,
      minHeight: size,
      quality: quality,
      format: CompressFormat.jpeg,
    );
    final uri = '$kDeckPhotoPrefix${base64Encode(out)}';
    if (uri.length <= _maxChars) return uri;
  }
  return null;
}

/// Las fotos propias guardadas antes como archivo en este teléfono
/// (`docs:deck_images/…`) pasan a la base, para que las vean todos. Solo
/// las que tiene este teléfono; las demás se quedan como están hasta que las
/// convierta el teléfono que las tiene. Lo llama la sincronización del
/// organizador.
Future<int> embedLocalDeckPhotos(AppDatabase db) async {
  if (kIsWeb) return 0;
  final decks = await (db.select(db.decks)..where((d) => d.imagePath.like('${AppPaths.docsPrefix}%'))).get();
  var done = 0;
  for (final d in decks) {
    final real = AppPaths.resolve(d.imagePath!);
    if (real == null) continue;
    final f = File(real);
    if (!f.existsSync()) continue;
    try {
      final uri = await deckPhotoDataUri(await f.readAsBytes());
      if (uri == null) continue;
      await (db.update(db.decks)..where((x) => x.id.equals(d.id)))
          .write(DecksCompanion(imagePath: Value(uri), updatedAt: Value(DateTime.now())));
      done++;
    } catch (_) {
      // Foto dañada o sin el plugin: se queda como estaba.
    }
  }
  return done;
}
