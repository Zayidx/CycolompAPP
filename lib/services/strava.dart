import 'dart:convert';
import 'dart:math';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import '../models/ride.dart';
import 'gpx.dart';

class Strava {
  static const clientId = String.fromEnvironment('STRAVA_CLIENT_ID');
  static const base = String.fromEnvironment('STRAVA_TOKEN_BROKER');
  static const scheme = 'id.cyclopro.oauth';
  final _vault = const FlutterSecureStorage();
  Map<String, dynamic>? _token;
  Future<String>? _refresh;
  bool get linked => _token != null;
  Uri get _broker {
    final uri = Uri.tryParse(base);
    if (clientId.isEmpty ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty) {
      throw StateError(
        'Set STRAVA_CLIENT_ID and the HTTPS STRAVA_TOKEN_BROKER',
      );
    }
    return uri;
  }

  Future<void> init() async {
    final raw = await _vault.read(key: 'strava');
    if (raw != null) {
      _token = jsonDecode(raw) as Map<String, dynamic>;
    }
  }

  Future<void> connect() async {
    final broker = _broker;
    final random = Random.secure();
    final state = base64UrlEncode(
      List.generate(32, (_) => random.nextInt(256)),
    );
    final url = Uri.https('www.strava.com', '/oauth/mobile/authorize', {
      'client_id': clientId,
      'redirect_uri': '$scheme://${broker.host}/callback',
      'response_type': 'code',
      'approval_prompt': 'auto',
      'scope': 'activity:write,read',
      'state': state,
    });
    final result = Uri.parse(
      await FlutterWebAuth2.authenticate(
        url: url.toString(),
        callbackUrlScheme: scheme,
      ),
    );
    final params = result.queryParameters;
    if (result.scheme != scheme ||
        result.host != broker.host ||
        result.path != '/callback' ||
        params['state'] != state) {
      throw StateError('Invalid Strava callback');
    }
    if (params['code'] == null ||
        !(params['scope'] ?? '').split(',').contains('activity:write')) {
      throw StateError('Strava activity write permission is required');
    }
    await _exchange({
      'grant_type': 'authorization_code',
      'code': params['code']!,
    });
  }

  Future<String> _exchange(Map<String, String> data) async {
    final response = await http
        .post(_broker, body: data)
        .timeout(const Duration(seconds: 20));
    final value = _decode(response);
    if (value['access_token'] is! String ||
        value['refresh_token'] is! String ||
        value['expires_at'] is! int) {
      throw StateError('Invalid token response');
    }
    await _vault.write(key: 'strava', value: jsonEncode(value));
    _token = value;
    return value['access_token'] as String;
  }

  Future<String> _access() async {
    final token = _token;
    if (token == null) {
      throw StateError('Connect Strava in Settings');
    }
    if ((token['expires_at'] as int) >
        DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60) {
      return token['access_token'] as String;
    }
    return _refresh ??= _exchange({
      'grant_type': 'refresh_token',
      'refresh_token': token['refresh_token'] as String,
    }).whenComplete(() => _refresh = null);
  }

  Map<String, String> _headers(String token) => {
    'Authorization': 'Bearer $token',
  };
  Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Strava request failed (HTTP ${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<String> submit(Ride ride) async {
    if (ride.track.points.length < 2) {
      throw StateError('At least two GPS points are required');
    }
    final request =
        http.MultipartRequest(
            'POST',
            Uri.https('www.strava.com', '/api/v3/uploads'),
          )
          ..headers.addAll(_headers(await _access()))
          ..fields.addAll({
            'data_type': 'gpx',
            'name': ride.track.title,
            'sport_type': 'Ride',
            'external_id': ride.track.id,
          })
          ..files.add(
            http.MultipartFile.fromString(
              'file',
              Gpx.encode(ride.track),
              filename: '${ride.track.id}.gpx',
            ),
          );
    final client = http.Client();
    try {
      final response = await (() async => http.Response.fromStream(
        await client.send(request),
      ))().timeout(const Duration(seconds: 30));
      final data = _decode(response);
      final id = data['id_str'] ?? data['id'];
      if (id == null) {
        throw StateError('Strava returned no upload ID');
      }
      return id.toString();
    } finally {
      client.close();
    }
  }

  Future<String?> status(String id) async {
    final value = _decode(
      await http
          .get(
            Uri.https('www.strava.com', '/api/v3/uploads/$id'),
            headers: _headers(await _access()),
          )
          .timeout(const Duration(seconds: 20)),
    );
    if (value['activity_id'] != null) {
      return value['activity_id'].toString();
    }
    final error = value['error'];
    if (error is String && error.isNotEmpty) {
      throw StravaProcessingError(error);
    }
    return null;
  }
}

class StravaProcessingError implements Exception {
  final String message;
  const StravaProcessingError(this.message);
  @override
  String toString() => message;
}
