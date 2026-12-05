import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Avisos del navegador en la versión web (API Notification). Salen mientras
/// la página está abierta, también en otra pestaña o minimizada. En iPhone
/// solo funcionan con la web añadida a la pantalla de inicio (iOS 16.4+).
class BrowserNotify {
  BrowserNotify._();

  static bool get supported => web.window.hasProperty('Notification'.toJS).toDart;

  static bool get granted => supported && web.Notification.permission == 'granted';

  /// Pide permiso. En Safari solo funciona tras un toque del usuario (p. ej.
  /// al activar Ajustes → Avisos).
  static Future<bool> request() async {
    if (!supported) return false;
    if (granted) return true;
    try {
      final r = await web.Notification.requestPermission().toDart;
      return r.toDart == 'granted';
    } catch (_) {
      return false;
    }
  }

  static void show(String tag, String title, String body, {void Function()? onClick}) {
    if (!granted) return;
    try {
      final n = web.Notification(
        title,
        web.NotificationOptions(body: body, tag: tag, icon: 'icons/Icon-192.png'),
      );
      n.onclick = ((web.Event _) {
        web.window.focus();
        n.close();
        onClick?.call();
      }).toJS;
    } catch (_) {
      // Navegador sin avisos: la app sigue igual.
    }
  }
}
