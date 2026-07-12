import 'dart:convert';
import 'dart:io' show Platform, File;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Talks to the Mindrion backend.
///
/// The old client hardcoded `10.0.2.2`, which is the Android emulator's alias for
/// the host machine — so it only ever worked in one place. Here the base URL is
/// resolved per platform, and can be overridden at build time:
///
///     flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000
///
/// which is what you use on a real phone, or when the backend runs on the GPU
/// machine and the app runs on your laptop.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isAuthError => statusCode == 401;
  bool get isForbidden => statusCode == 403;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient._();

  static final ApiClient instance = ApiClient._();

  static const _tokenKey = 'mindrion.access_token';
  static const _refreshKey = 'mindrion.refresh_token';

  static const _override = String.fromEnvironment('API_BASE_URL');

  String? _cachedToken;

  /// Where the API lives, from the running app's point of view.
  static String get baseUrl {
    if (_override.isNotEmpty) return _override;

    if (kIsWeb) return 'http://localhost:8000';

    try {
      // The Android emulator cannot see the host as `localhost` — 10.0.2.2 is
      // the loopback alias it provides. Every other platform can.
      if (Platform.isAndroid) return 'http://10.0.2.2:8000';
    } catch (_) {
      // Platform is unavailable on some targets; fall through.
    }
    return 'http://localhost:8000';
  }

  // ---------------------------------------------------------------- session

  Future<String?> token() async {
    if (_cachedToken != null) return _cachedToken;
    final prefs = await SharedPreferences.getInstance();
    return _cachedToken = prefs.getString(_tokenKey);
  }

  Future<void> saveSession(String accessToken, String refreshToken) async {
    _cachedToken = accessToken;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, accessToken);
    if (refreshToken.isNotEmpty) {
      await prefs.setString(_refreshKey, refreshToken);
    }
  }

  Future<void> clearSession() async {
    _cachedToken = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_refreshKey);
  }

  Future<bool> get hasSession async => (await token()) != null;

  // ---------------------------------------------------------------- verbs

  Future<dynamic> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);

  Future<dynamic> post(String path, {Object? body}) =>
      _send('POST', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(
      queryParameters: query?.isNotEmpty == true ? query : null,
    );

    final headers = <String, String>{'Content-Type': 'application/json'};
    final auth = await token();
    if (auth != null) headers['Authorization'] = 'Bearer $auth';

    late http.Response response;
    try {
      response = switch (method) {
        'GET' => await http.get(uri, headers: headers).timeout(_timeout),
        'POST' => await http
            .post(uri, headers: headers, body: body == null ? null : jsonEncode(body))
            .timeout(_timeout),
        'DELETE' => await http.delete(uri, headers: headers).timeout(_timeout),
        _ => throw ApiException('Unsupported method $method'),
      };
    } catch (error) {
      throw ApiException(
        'Cannot reach the Mindrion server at $baseUrl.\n\n'
        'Start it with:  cd backend && uvicorn main:app --reload\n'
        '($error)',
      );
    }

    return _decode(response);
  }

  /// Multipart upload — the AI Whiteboard sends a photo of handwritten notes.
  Future<dynamic> uploadImage(
    String path,
    File file, {
    Map<String, String> fields = const {},
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl$path'),
    );

    final auth = await token();
    if (auth != null) request.headers['Authorization'] = 'Bearer $auth';
    request.fields.addAll(fields);
    request.files.add(await http.MultipartFile.fromPath('file', file.path));

    try {
      final streamed = await request.send().timeout(const Duration(minutes: 3));
      return _decode(await http.Response.fromStream(streamed));
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException('Upload failed: $error');
    }
  }

  // A locally hosted 12B model can need more than a minute for its first
  // structured response. This remains above the backend's 120-second model
  // deadline so the client receives its explicit engine fallback when needed.
  static const _timeout = Duration(seconds: 150);

  dynamic _decode(http.Response response) {
    final status = response.statusCode;

    if (status == 204 || response.body.isEmpty) {
      if (status >= 400) throw ApiException('Request failed', statusCode: status);
      return null;
    }

    dynamic payload;
    try {
      payload = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      if (status >= 400) {
        throw ApiException(response.body, statusCode: status);
      }
      return null;
    }

    if (status >= 400) {
      throw ApiException(_errorMessage(payload, status), statusCode: status);
    }
    return payload;
  }

  String _errorMessage(dynamic payload, int status) {
    if (payload is Map && payload['detail'] != null) {
      final detail = payload['detail'];

      // FastAPI validation errors arrive as a list of field problems.
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map) {
          final field = (first['loc'] as List?)?.last ?? 'input';
          return '$field: ${first['msg'] ?? 'is invalid'}';
        }
      }
      return detail.toString();
    }
    return switch (status) {
      401 => 'Your session has expired. Please sign in again.',
      403 => 'You do not have access to that.',
      404 => 'Not found.',
      503 => 'The server is not ready. Check that Supabase is configured.',
      _ => 'Something went wrong (HTTP $status).',
    };
  }
}
