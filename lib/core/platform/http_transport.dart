import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../auth/auth_api.dart';
import '../time/community_time.dart';

/// Envío HTTP en Android (dart:io): el mismo que se usaba antes.
class HttpTransport {
  HttpTransport(Duration timeout) : _client = HttpClient()..connectionTimeout = timeout;

  final HttpClient _client;

  /// Devuelve (código, texto). Los fallos de red salen como
  /// [AuthNetworkException].
  Future<(int, String)> send(
    String method,
    Uri uri,
    Map<String, String> headers,
    String? body,
    Duration timeout,
  ) async {
    try {
      final sent = DateTime.now();
      final req = await _client.openUrl(method, uri).timeout(timeout);
      headers.forEach(req.headers.set);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(body));
      }
      final res = await req.close().timeout(timeout);
      // Hora del servidor: la de referencia de la app (community_time.dart).
      final st = int.tryParse(res.headers.value('x-server-time') ?? '');
      if (st != null) AppClock.observe(st, sent, DateTime.now());
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      return (res.statusCode, text);
    } on TimeoutException {
      throw const AuthNetworkException('El servidor no responde. Revisa la conexión.');
    } on HandshakeException {
      throw const AuthNetworkException('No se pudo conectar de forma segura con el servidor.');
    } on SocketException {
      throw const AuthNetworkException(
          'Sin conexión con el servidor. Revisa los datos o el wifi.');
    } on HttpException catch (e) {
      throw AuthNetworkException('Error de conexión: ${e.message}');
    }
  }
}
