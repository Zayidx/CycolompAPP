import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final env = Platform.environment;
  final id = env['STRAVA_CLIENT_ID'], secret = env['STRAVA_CLIENT_SECRET'];
  if (id == null || id.isEmpty || secret == null || secret.isEmpty) {
    throw StateError('Configure STRAVA_CLIENT_ID and STRAVA_CLIENT_SECRET');
  }
  final server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    int.parse(env['PORT'] ?? '8080'),
  );
  await for (final request in server) {
    handle(request, id, secret);
  }
}

Future<void> handle(HttpRequest request, String id, String secret) async {
  final response = request.response;
  response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
  try {
    if (request.method != 'POST' || request.uri.path != '/token') {
      response.statusCode = 404;
      return;
    }
    if (request.contentLength < 1 || request.contentLength > 8192) {
      response.statusCode = 400;
      return;
    }
    final form = Uri.splitQueryString(
      await utf8.decoder
          .bind(request)
          .join()
          .timeout(const Duration(seconds: 10)),
    );
    final grant = form['grant_type'];
    final field = switch (grant) {
      'authorization_code' => 'code',
      'refresh_token' => 'refresh_token',
      _ => null,
    };
    if (field == null || (form[field] ?? '').isEmpty) {
      response.statusCode = 400;
      return;
    }
    final result = await http
        .post(
          Uri.https('www.strava.com', '/api/v3/oauth/token'),
          body: {
            'client_id': id,
            'client_secret': secret,
            'grant_type': grant!,
            field: form[field]!,
          },
        )
        .timeout(const Duration(seconds: 15));
    response.statusCode = result.statusCode;
    if (result.statusCode == 200) {
      final payload = jsonDecode(result.body) as Map<String, dynamic>;
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          for (final key in ['access_token', 'refresh_token', 'expires_at'])
            key: payload[key],
        }),
      );
    }
  } catch (_) {
    response.statusCode = 502;
  } finally {
    await response.close();
  }
}
