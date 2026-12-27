import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'guest_store.dart';

class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({
    required this.baseUrl,
    GuestStore? store,
    http.Client? client,
    String? installationId,
  })  : store = store ?? GuestStore(),
        _client = client ?? http.Client(),
        _installationId = installationId ?? _newInstallationId();

  static const _storage = FlutterSecureStorage();
  static const storageUrlKey = 'backend_url';
  static const storageInstallationIdKey = 'guest_installation_id';
  static const storageLanguageKey = 'response_language';
  static const storageVoiceKey = 'device_voice';
  static const _legacyAccessTokenKey = 'account_access_token';
  static const _legacyRefreshTokenKey = 'account_refresh_token';
  static const _configuredBaseUrl =
      String.fromEnvironment('MITHU_API_BASE_URL');
  static const _debugHttpHosts = {
    'localhost',
    '127.0.0.1',
    '10.0.2.2',
    '192.168.31.99',
  };

  final GuestStore store;
  final http.Client _client;
  final String _installationId;
  String baseUrl;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  static String _newInstallationId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0'));
    final value = hex.join();
    return '${value.substring(0, 8)}-${value.substring(8, 12)}-'
        '${value.substring(12, 16)}-${value.substring(16, 20)}-'
        '${value.substring(20)}';
  }

  static Future<ApiService> load() async {
    await _storage.delete(key: _legacyAccessTokenKey);
    await _storage.delete(key: _legacyRefreshTokenKey);
    var installationId =
        await _storage.read(key: storageInstallationIdKey) ?? '';
    if (installationId.isEmpty) {
      installationId = _newInstallationId();
      await _storage.write(
        key: storageInstallationIdKey,
        value: installationId,
      );
    }
    final configuredUrl = _configuredBaseUrl.trim();
    final savedUrl = (await _storage.read(key: storageUrlKey) ?? '').trim();
    final selectedUrl = configuredUrl.isNotEmpty ? configuredUrl : savedUrl;
    return ApiService(
      baseUrl: selectedUrl.isEmpty ? '' : _validateBaseUrl(selectedUrl),
      installationId: installationId,
    );
  }

  static String _validateBaseUrl(String url) {
    final normalized = url.trim().replaceFirst(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.path.isNotEmpty ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      throw const ApiException(
        'Enter a backend URL such as https://api.example.com',
      );
    }
    if (uri.scheme == 'http' &&
        (!kDebugMode || !_debugHttpHosts.contains(uri.host))) {
      throw const ApiException(
        'Use HTTPS for remote servers. HTTP is allowed only for local development.',
      );
    }
    return normalized;
  }

  static Future<void> saveBaseUrl(String url) async {
    final normalized = _validateBaseUrl(url);
    await _storage.write(key: storageUrlKey, value: normalized);
  }

  Future<void> configureBaseUrl(String url) async {
    await saveBaseUrl(url);
    baseUrl = _validateBaseUrl(url);
  }

  static Future<String> readPreference(
    String key, {
    String fallback = '',
  }) async =>
      await _storage.read(key: key) ?? fallback;

  static Future<void> savePreference(String key, String value) =>
      _storage.write(key: key, value: value);

  Uri uri(String path) => Uri.parse('$baseUrl$path');

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        'X-Installation-ID': _installationId,
      };

  Future<http.Response> _sendJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final request = http.Request(method, uri(path))..headers.addAll(_headers);
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final streamed = await _client.send(request).timeout(timeout);
    return http.Response.fromStream(streamed).timeout(timeout);
  }

  Future<Map<String, dynamic>> _jsonRequest(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    if (!isConfigured) {
      throw const ApiException(
        'Backend URL is not configured. Set MITHU_API_BASE_URL for this build.',
      );
    }
    try {
      final response = await _sendJson(
        method,
        path,
        body: body,
        timeout: timeout,
      );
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

  Future<Map<String, dynamic>> testConnection() =>
      _jsonRequest('GET', '/v1/health');

  Future<Map<String, dynamic>> chat({
    required String message,
    required String conversationId,
    required String language,
    bool voice = false,
    bool regenerate = false,
  }) async {
    final saved = conversationId.isEmpty
        ? null
        : await store.conversation(conversationId);
    final turns = (saved?['messages'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final history = regenerate && turns.isNotEmpty
        ? turns.take(turns.length - 1).toList()
        : turns;
    final result = await _jsonRequest(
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
        'history': history
            .map((turn) => {
                  'role': turn['role'],
                  'content': turn['content'],
                })
            .toList(),
      },
    );
    final id = await store.saveTurn(
      conversationId: conversationId,
      prompt: message,
      response: result['response'] as String? ?? '',
      modelName: result['model_name'] as String? ?? '',
      replaceLastAssistant: regenerate,
      userMessageId: result['user_message_id'] as String?,
      assistantMessageId: result['assistant_message_id'] as String?,
    );
    return {...result, 'conversation_id': id};
  }

  Future<List<Map<String, dynamic>>> history() => store.conversations();

  Future<String> saveLocalTurn({
    required String conversationId,
    required String prompt,
    required String response,
    required String modelName,
  }) =>
      store.saveTurn(
        conversationId: conversationId,
        prompt: prompt,
        response: response,
        modelName: modelName,
      );

  Future<Map<String, dynamic>> conversation(String id) async =>
      await store.conversation(id) ??
      <String, dynamic>{'id': id, 'messages': <Map<String, dynamic>>[]};

  Future<Map<String, dynamic>> createConversation({
    String title = 'New conversation',
  }) =>
      store.createConversation(title: title);

  Future<Map<String, dynamic>> renameConversation(
    String id,
    String title,
  ) async {
    await store.renameConversation(id, title);
    return {'id': id, 'title': title};
  }

  Future<void> deleteConversation(String id) => store.deleteConversation(id);

  Future<void> deleteMessage(String id) => store.deleteMessage(id);

  Future<Map<String, dynamic>> editMessage({
    required String id,
    required String content,
    required String language,
  }) async {
    final conversations = await store.conversations();
    for (final item in conversations) {
      final conversation = await store.conversation(item['id'] as String);
      final messages = conversation?['messages'] as List<dynamic>? ?? const [];
      final index = messages.indexWhere(
        (message) => message is Map<String, dynamic> && message['id'] == id,
      );
      if (index < 0) continue;
      final history = messages.take(index).whereType<Map<String, dynamic>>();
      final result = await _jsonRequest(
        'POST',
        '/v1/chat',
        body: {
          'message': content,
          'conversation_id': item['id'],
          'language': language,
          'history': history
              .map((turn) => {
                    'role': turn['role'],
                    'content': turn['content'],
                  })
              .toList(),
        },
      );
      await store.updateTurn(
        conversationId: item['id'] as String,
        messageId: id,
        prompt: content,
        response: result['response'] as String? ?? '',
        modelName: result['model_name'] as String? ?? '',
      );
      return {
        ...result,
        'user_message_id': id,
      };
    }
    throw const ApiException('That message is no longer in local history.');
  }

  Future<void> clearConversations() => store.clearConversations();

  Future<Map<String, dynamic>> settings() async => {
        'language': await readPreference(storageLanguageKey, fallback: 'en'),
        'theme': await readPreference('theme_mode', fallback: 'dark'),
        'voice_settings': {
          'voice': await readPreference(storageVoiceKey),
          'speech_rate': await readPreference('voice_speed', fallback: '.48'),
        },
      };

  Future<Map<String, dynamic>> saveSettings(
    String language, {
    String theme = 'dark',
    Map<String, String> voiceSettings = const {},
  }) async {
    await savePreference(storageLanguageKey, language);
    await savePreference('theme_mode', theme);
    for (final entry in voiceSettings.entries) {
      await savePreference(entry.key, entry.value);
    }
    return settings();
  }

  Future<void> clearHistory() => store.clearAllHistory();

  Future<List<Map<String, dynamic>>> imageHistory() => store.images();

  Future<Map<String, dynamic>> imageDetail(String id) async =>
      await store.image(id) ?? (throw const ApiException('Image not found.'));

  Future<void> deleteImage(String id) => store.deleteImage(id);

  Future<Map<String, dynamic>> cancelImageGeneration(String id) =>
      _jsonRequest('POST', '/api/images/$id/cancel');

  Future<Map<String, dynamic>> imageProviderHealth() async {
    final data = await _jsonRequest('GET', '/v1/providers/health');
    return Map<String, dynamic>.from(data['image'] as Map? ?? const {});
  }

  Future<Map<String, dynamic>> generateImage({
    required String imageId,
    required String prompt,
    required String style,
    required String aspectRatio,
    String resolution = 'standard',
  }) async {
    final result = await _jsonRequest(
      'POST',
      '/v1/image/generate',
      body: {
        'image_id': imageId,
        'prompt': prompt,
        'style': style,
        'aspect_ratio': aspectRatio,
        'resolution': resolution,
      },
      timeout: const Duration(minutes: 6),
    );
    final encoded = result['image_base64'] as String?;
    if (encoded == null || encoded.isEmpty) {
      throw const ApiException('The backend returned no generated image.');
    }
    final bytes = base64Decode(encoded);
    await store.saveImage(
      id: result['id'] as String? ?? imageId,
      prompt: result['prompt'] as String? ?? prompt,
      provider: result['provider'] as String? ?? '',
      modelName: result['model_name'] as String? ?? '',
      width: result['width'] as int? ?? 0,
      height: result['height'] as int? ?? 0,
      bytes: bytes,
      style: style,
      aspectRatio: aspectRatio,
    );
    return {...result, 'url': 'local://${result['id'] ?? imageId}'};
  }

  Future<Map<String, dynamic>> analyzeImage({
    required String name,
    required Uint8List bytes,
    required String question,
    required String conversationId,
    required String language,
    String action = 'analyze',
  }) async {
    final result = await _upload(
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
    final id = await store.appendAnalysis(
      conversationId: conversationId,
      prompt: question,
      response: result['result'] as String? ?? '',
      attachmentName: name,
    );
    return {...result, 'conversation_id': id};
  }

  Future<Map<String, dynamic>> analyzeFile({
    required String name,
    required Uint8List bytes,
    required String question,
    required String conversationId,
    required String language,
  }) async {
    final result = await _upload(
      '/v1/files/analyze',
      name,
      bytes,
      fields: {
        'question': question,
        'conversation_id': conversationId,
        'language': language,
      },
    );
    final id = await store.appendAnalysis(
      conversationId: conversationId,
      prompt: question,
      response: result['result'] as String? ?? '',
      attachmentName: name,
    );
    return {...result, 'conversation_id': id};
  }

  Future<Map<String, dynamic>> _upload(
    String path,
    String name,
    Uint8List bytes, {
    required Map<String, String> fields,
  }) async {
    if (!isConfigured) {
      throw const ApiException('Configure the backend URL before uploading.');
    }
    if (bytes.isEmpty || bytes.length > 12 * 1024 * 1024) {
      throw const ApiException('Select a file no larger than 12 MB.');
    }
    try {
      final request = http.MultipartRequest('POST', uri(path))
        ..headers.addAll(_headers)
        ..fields.addAll(fields)
        ..files.add(http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: name,
        ));
      final streamed =
          await _client.send(request).timeout(const Duration(minutes: 3));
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
    final uri = Uri.tryParse(relativeUrl);
    if (uri?.scheme == 'local') {
      return store
          .imageBytes(uri!.host.isNotEmpty ? uri.host : uri.pathSegments.first);
    }
    throw const ApiException('Only locally stored guest images can be opened.');
  }

  void close() => _client.close();
}
