import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient._();

  static final instance = ApiClient._();
  static const _tokenKey = 'rutana.access_token';
  static const _defaultBaseUrl = 'https://rutana-api.onrender.com';

  static const _storage = FlutterSecureStorage();
  final _client = http.Client();

  String get baseUrl {
    const configured = String.fromEnvironment('API_BASE_URL');
    final value = configured.isEmpty ? _defaultBaseUrl : configured;
    return value.endsWith('/') ? value : '$value/';
  }

  Future<Map<String, dynamic>> getJson(
      String path, {
        bool authenticated = false,
      }) => _send('GET', path, authenticated: authenticated);

  Future<List<Map<String, dynamic>>> getList(
      String path, {
        bool authenticated = false,
      }) async {
    final payload = await _sendRaw('GET', path, authenticated: authenticated);
    if (payload is! List) {
      throw const FormatException('La API no devolvió una lista.');
    }
    return payload
        .map((item) {
      if (item is! Map) {
        throw const FormatException(
          'La API devolvió un elemento inválido.',
        );
      }
      return Map<String, dynamic>.from(item);
    })
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> postJson(
      String path, {
        Object? body,
        bool authenticated = false,
      }) => _send('POST', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> putJson(
      String path, {
        Object? body,
        bool authenticated = false,
      }) => _send('PUT', path, body: body, authenticated: authenticated);

  Future<Map<String, dynamic>> patchJson(
      String path, {
        Object? body,
        bool authenticated = false,
      }) => _send('PATCH', path, body: body, authenticated: authenticated);

  Future<void> delete(String path, {bool authenticated = false}) async {
    await _sendRaw('DELETE', path, authenticated: authenticated);
  }

  Future<Map<String, dynamic>> _send(
      String method,
      String path, {
        Object? body,
        bool authenticated = false,
      }) async {
    final payload = await _sendRaw(
      method,
      path,
      body: body,
      authenticated: authenticated,
    );
    if (payload is! Map) {
      throw const FormatException('La API no devolvió un objeto válido.');
    }
    return Map<String, dynamic>.from(payload);
  }

  Future<Object?> _sendRaw(
      String method,
      String path, {
        Object? body,
        bool authenticated = false,
      }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (authenticated) {
      final token = await _storage.read(key: _tokenKey);
      if (token == null || token.isEmpty) {
        throw const ApiException(401, 'Inicia sesión para continuar.');
      }
      headers['Authorization'] = 'Bearer $token';
    }

    final uri = Uri.parse(baseUrl).resolve(path);
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);
    final streamedResponse = await _client
        .send(request)
        .timeout(const Duration(seconds: 15));
    final response = await http.Response.fromStream(streamedResponse);

    final dynamic decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : _decode(response.body);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final payload = decoded is Map ? decoded : const <String, dynamic>{};
      final message =
          payload['detail'] as String? ??
              payload['message'] as String? ??
              payload['title'] as String? ??
              (response.statusCode < 500 && decoded is String
                  ? decoded.trim()
                  : null) ??
              'Error del servidor (${response.statusCode}).';
      throw ApiException(response.statusCode, message);
    }
    return decoded;
  }

  Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return body;
    }
  }

  Future<void> saveToken(String token) =>
      _storage.write(key: _tokenKey, value: token);

  Future<String?> readToken() => _storage.read(key: _tokenKey);

  Future<void> clearSession() => _storage.delete(key: _tokenKey);

  void close() => _client.close();
}
