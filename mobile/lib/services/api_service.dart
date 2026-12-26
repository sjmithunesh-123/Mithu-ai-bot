import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({required this.baseUrl, required this.token});

  static const _storage = FlutterSecureStorage();
  static const storageUrlKey = 'backend_url';
  static const storageTokenKey = 'backend_token';
  static const storageLanguageKey = 'response_language';
  static const storageVoiceKey = 'device_voice';

  final String baseUrl;
  final String token;
  final http.Client _client = http.Client();

  bool get isConfigured => baseUrl.trim().isNotEmpty && token.trim().isNotEmpty;

  static Future<ApiService> load() async => ApiService(
        baseUrl: (await _storage.read(key: storageUrlKey) ?? '').trim(),
        token: (await _storage.read(key: storageTokenKey) ?? '').trim(),
      );

  static Future<void> saveConnection(String url, String accessToken) async {
    final normalized = url.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.path.isNotEmpty ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      throw const ApiException('Enter a server URL such as https://jarvis.example.com');
    }
    if (uri.scheme != 'https' &&
        !{'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host)) {
      throw const ApiException('Use HTTPS for remote servers. HTTP is allowed only for local development.');
    }
    if (accessToken.trim().isEmpty) {
      throw const ApiException('Enter the backend access token.');
    }
    await _storage.write(key: storageUrlKey, value: normalized);
    await _storage.write(key: storageTokenKey, value: accessToken.trim());
  }

  static Future<String> readPreference(String key, {String fallback = ''}) async =>
      await _storage.read(key: key) ?? fallback;

  static Future<void> savePreference(String key, String value) =>
      _storage.write(key: key, value: value);

  Uri uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> get _headers => {
        'X-Jarvis-Token': token,
        'Accept': 'application/json',
      };

  Future<Map<String, dynamic>> _jsonRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    if (!isConfigured) {
      throw const ApiException('Configure the backend URL and token in Settings first.');
    }
    final request = http.Request(method, uri(path))
      ..headers.addAll(_headers);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final streamed = await _client.send(request).timeout(timeout);
      final response = await http.Response.fromStream(streamed).timeout(timeout);
      final decoded = _decode(response);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          decoded['detail']?.toString() ?? 'Server request failed.',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException('Could not reach the backend: $error');
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    try {
      final value = jsonDecode(utf8.decode(response.bodyBytes));
      if (value is Map<String, dynamic>) return value;
      throw const FormatException('Expected a JSON object.');
    } on FormatException {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return {'detail': 'Server returned HTTP ${response.statusCode}.'};
      }
      throw const ApiException('The backend returned an invalid response.');
    }
  }

  Future<Map<String, dynamic>> chat({
    required String message,
    required String conversationId,
    required String language,
    bool voice = false,
    bool regenerate = false,
  }) =>
      _jsonRequest(
        'POST',
        regenerate
            ? '/v1/chat/regenerate'
            : voice
                ? '/v1/voice/turn'
                : '/v1/chat',
        body: {
          'message': message,
          'conversation_id': conversationId,
          'language': language,
        },
      );

  Future<List<Map<String, dynamic>>> history() async {
    final data = await _jsonRequest('GET', '/v1/history');
    return (data['conversations'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<Map<String, dynamic>> conversation(String id) =>
      _jsonRequest('GET', '/v1/history/$id');

  Future<void> deleteConversation(String id) async {
    await _jsonRequest('DELETE', '/v1/history/$id');
  }

  Future<Map<String, dynamic>> settings() => _jsonRequest('GET', '/v1/settings');

  Future<Map<String, dynamic>> saveSettings(String language) =>
      _jsonRequest('PUT', '/v1/settings', body: {'language': language});

  Future<void> clearHistory() async {
    await _jsonRequest('DELETE', '/v1/history');
  }

  Future<List<Map<String, dynamic>>> imageHistory() async {
    final data = await _jsonRequest('GET', '/v1/images/history');
    return (data['images'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<Map<String, dynamic>> generateImage({
    required String prompt,
    required String style,
    required String aspectRatio,
  }) =>
      _jsonRequest(
        'POST',
        '/v1/image/generate',
        body: {
          'prompt': prompt,
          'style': style,
          'aspect_ratio': aspectRatio,
        },
        timeout: const Duration(minutes: 3),
      );

  Future<Map<String, dynamic>> analyzeImage({
    required String name,
    required Uint8List bytes,
    required String question,
    required String conversationId,
    required String language,
    String action = 'analyze',
  }) =>
      _upload(
        '/v1/image/analyze',
        name,
        bytes,
        fields: {
          'action': action,
          'question': question,
          'conversation_id': conversationId,
          'language': language,
        },
      );

  Future<Map<String, dynamic>> analyzeFile({
    required String name,
    required Uint8List bytes,
    required String question,
    required String conversationId,
    required String language,
  }) =>
      _upload(
        '/v1/files/analyze',
        name,
        bytes,
        fields: {
          'question': question,
          'conversation_id': conversationId,
          'language': language,
        },
      );

  Future<Map<String, dynamic>> _upload(
    String path,
    String name,
    Uint8List bytes, {
    required Map<String, String> fields,
  }) async {
    if (!isConfigured) {
      throw const ApiException('Configure the backend URL and token in Settings first.');
    }
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      throw const ApiException('Select a file no larger than 12 MB.');
    }
    final request = http.MultipartRequest('POST', uri(path))
      ..headers.addAll(_headers)
      ..fields.addAll(fields)
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: name));
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(minutes: 3));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(minutes: 3));
      final decoded = _decode(response);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          decoded['detail']?.toString() ?? 'File upload failed.',
          statusCode: response.statusCode,
        );
      }
      return decoded;
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException('File upload failed: $error');
    }
  }

  Future<Uint8List> imageBytes(String relativeUrl) async {
    if (!isConfigured) {
      throw const ApiException('Configure the backend URL and token in Settings first.');
    }
    try {
      final response = await _client
          .get(uri(relativeUrl), headers: _headers)
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200) {
        throw ApiException(
          'Image download failed (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      return response.bodyBytes;
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException('Image download failed: $error');
    }
  }

  void close() => _client.close();
}
