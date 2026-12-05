/// Avisos del navegador (solo en la versión web). En Android no hace nada:
/// allí avisa `flutter_local_notifications`.
class BrowserNotify {
  BrowserNotify._();

  static bool get supported => false;
  static bool get granted => false;
  static Future<bool> request() async => false;
  static void show(String tag, String title, String body, {void Function()? onClick}) {}
}
