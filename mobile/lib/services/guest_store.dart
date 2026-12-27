import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class GuestStore {
  GuestStore({Directory? directory}) : _directory = directory;

  final Directory? _directory;
  Map<String, dynamic>? _data;
  Future<void> _pendingWrite = Future<void>.value();

  Future<Directory> _resolveDirectory() async =>
      _directory ?? await getApplicationDocumentsDirectory();

  Future<Map<String, dynamic>> _load() async {
    final cached = _data;
    if (cached != null) return cached;
    final directory = await _resolveDirectory();
    final file = File('${directory.path}${Platform.pathSeparator}guest_store.json');
    if (!await file.exists()) {
      _data = {'conversations': <String, dynamic>{}, 'images': <String, dynamic>{}};
      return _data!;
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Local guest history has an invalid format.');
    }
    _data = {
      'conversations': decoded['conversations'] is Map<String, dynamic>
          ? decoded['conversations']
          : <String, dynamic>{},
      'images': decoded['images'] is Map<String, dynamic>
          ? decoded['images']
          : <String, dynamic>{},
    };
    return _data!;
  }

  Future<void> _save(Map<String, dynamic> data) async {
    final directory = await _resolveDirectory();
    await directory.create(recursive: true);
    final file = File('${directory.path}${Platform.pathSeparator}guest_store.json');
    final snapshot = jsonEncode(data);
    final previousWrite = _pendingWrite;
    final write = previousWrite.catchError((Object _) {}).then((_) async {
      await file.writeAsString(snapshot, flush: true);
    });
    _pendingWrite = write;
    await write;
  }

  String _newId() {
    final random = Random.secure();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}'
        '${List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join()}';
  }

  Future<Map<String, dynamic>> createConversation({
    String title = 'New conversation',
  }) async {
    final data = await _load();
    final id = _newId();
    final now = DateTime.now().toUtc().toIso8601String();
    final item = <String, dynamic>{
      'id': id,
      'title': title.trim().isEmpty ? 'New conversation' : title.trim(),
      'created_at': now,
      'updated_at': now,
      'messages': <Map<String, dynamic>>[],
    };
    (data['conversations'] as Map<String, dynamic>)[id] = item;
    await _save(data);
    return Map<String, dynamic>.from(item);
  }

  Future<List<Map<String, dynamic>>> conversations() async {
    final data = await _load();
    final conversations =
        (data['conversations'] as Map<String, dynamic>).values
            .whereType<Map<String, dynamic>>()
            .toList();
    conversations.sort((a, b) =>
        (b['updated_at'] as String? ?? '').compareTo(a['updated_at'] as String? ?? ''));
    return conversations
        .map((conversation) => {
              'id': conversation['id'],
              'title': conversation['title'],
              'updated_at': conversation['updated_at'],
              'message_count': (conversation['messages'] as List<dynamic>? ?? [])
                  .length,
            })
        .toList();
  }

  Future<Map<String, dynamic>?> conversation(String id) async {
    final data = await _load();
    final value = (data['conversations'] as Map<String, dynamic>)[id];
    if (value is! Map<String, dynamic>) return null;
    return Map<String, dynamic>.from(value)
      ..['messages'] = (value['messages'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(Map<String, dynamic>.from)
          .toList();
  }

  Future<String> saveTurn({
    required String conversationId,
    required String prompt,
    required String response,
    required String modelName,
    bool replaceLastAssistant = false,
    String? userMessageId,
    String? assistantMessageId,
  }) async {
    final data = await _load();
    final conversations = data['conversations'] as Map<String, dynamic>;
    final id = conversationId.isEmpty ? _newId() : conversationId;
    final now = DateTime.now().toUtc().toIso8601String();
    final existing = conversations[id];
    final record = existing is Map<String, dynamic>
        ? existing
        : <String, dynamic>{
            'id': id,
            'title': prompt.trim().replaceAll(RegExp(r'\s+'), ' ').length > 56
                ? '${prompt.trim().replaceAll(RegExp(r'\s+'), ' ').substring(0, 53)}...'
                : prompt.trim().replaceAll(RegExp(r'\s+'), ' '),
            'created_at': now,
            'messages': <Map<String, dynamic>>[],
          };
    final messages = (record['messages'] as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList();
    final replacingResponse = replaceLastAssistant &&
        messages.isNotEmpty &&
        messages.last['role'] == 'assistant';
    if (replacingResponse) {
      messages.removeLast();
    }
    if (!replacingResponse ||
        messages.isEmpty ||
        messages.last['role'] != 'user' ||
        messages.last['content'] != prompt) {
      messages.add({
        'id': userMessageId ?? _newId(),
        'role': 'user',
        'content': prompt,
        'created_at': now,
      });
    }
    messages.add({
      'id': assistantMessageId ?? _newId(),
      'role': 'assistant',
      'content': response,
      'model_name': modelName,
      'created_at': now,
    });
    record['messages'] = messages;
    record['updated_at'] = now;
    conversations[id] = record;
    await _save(data);
    return id;
  }

  Future<void> updateTurn({
    required String conversationId,
    required String messageId,
    required String prompt,
    required String response,
    required String modelName,
  }) async {
    final data = await _load();
    final conversations = data['conversations'] as Map<String, dynamic>;
    final record = conversations[conversationId];
    if (record is! Map<String, dynamic>) return;
    final messages = (record['messages'] as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList();
    final index = messages.indexWhere((message) => message['id'] == messageId);
    if (index < 0) return;
    messages.removeRange(index, messages.length);
    final now = DateTime.now().toUtc().toIso8601String();
    messages.add({
      'id': messageId,
      'role': 'user',
      'content': prompt,
      'created_at': now,
    });
    messages.add({
      'id': _newId(),
      'role': 'assistant',
      'content': response,
      'model_name': modelName,
      'created_at': now,
    });
    record['messages'] = messages;
    record['updated_at'] = now;
    await _save(data);
  }

  Future<String> appendAnalysis({
    required String conversationId,
    required String prompt,
    required String response,
    String? attachmentName,
  }) async {
    final data = await _load();
    final conversations = data['conversations'] as Map<String, dynamic>;
    final id = conversationId.isEmpty ? _newId() : conversationId;
    final now = DateTime.now().toUtc().toIso8601String();
    final record = conversations[id] as Map<String, dynamic>? ??
        <String, dynamic>{
          'id': id,
          'title': prompt.trim().replaceAll(RegExp(r'\s+'), ' '),
          'created_at': now,
          'messages': <Map<String, dynamic>>[],
        };
    final messages = (record['messages'] as List<dynamic>);
    messages.add({
      'id': _newId(),
      'role': 'user',
      'content': prompt,
      if (attachmentName != null) 'attachment_name': attachmentName,
      'created_at': now,
    });
    messages.add({
      'id': _newId(),
      'role': 'assistant',
      'content': response,
      'created_at': now,
    });
    record['messages'] = messages;
    record['updated_at'] = now;
    conversations[id] = record;
    await _save(data);
    return id;
  }

  Future<void> renameConversation(String id, String title) async {
    final data = await _load();
    final record = (data['conversations'] as Map<String, dynamic>)[id];
    if (record is! Map<String, dynamic>) return;
    record['title'] = title.trim();
    record['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await _save(data);
  }

  Future<void> deleteConversation(String id) async {
    final data = await _load();
    (data['conversations'] as Map<String, dynamic>).remove(id);
    await _save(data);
  }

  Future<void> clearConversations() async {
    final data = await _load();
    data['conversations'] = <String, dynamic>{};
    await _save(data);
  }

  Future<void> deleteMessage(String id) async {
    final data = await _load();
    final conversations = data['conversations'] as Map<String, dynamic>;
    for (final value in conversations.values) {
      if (value is! Map<String, dynamic>) continue;
      final messages = value['messages'] as List<dynamic>? ?? [];
      messages.removeWhere(
          (message) => message is Map<String, dynamic> && message['id'] == id);
    }
    await _save(data);
  }

  Future<void> saveImage({
    required String id,
    required String prompt,
    required String provider,
    required String modelName,
    required int width,
    required int height,
    required Uint8List bytes,
    String style = 'cinematic',
    String aspectRatio = '1:1',
  }) async {
    final directory = await _resolveDirectory();
    final imageDirectory =
        Directory('${directory.path}${Platform.pathSeparator}guest_images');
    await imageDirectory.create(recursive: true);
    final imageFile = File('${imageDirectory.path}${Platform.pathSeparator}$id.png');
    await imageFile.writeAsBytes(bytes, flush: true);
    final data = await _load();
    final images = data['images'] as Map<String, dynamic>;
    images[id] = {
      'id': id,
      'prompt': prompt,
      'provider': provider,
      'model_name': modelName,
      'width': width,
      'height': height,
      'style': style,
      'aspect_ratio': aspectRatio,
      'status': 'completed',
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'url': 'local://$id',
      'path': imageFile.path,
    };
    await _save(data);
  }

  Future<List<Map<String, dynamic>>> images() async {
    final data = await _load();
    final images = (data['images'] as Map<String, dynamic>)
        .values
        .whereType<Map<String, dynamic>>()
        .map(Map<String, dynamic>.from)
        .toList();
    images.sort((a, b) =>
        (b['created_at'] as String? ?? '').compareTo(a['created_at'] as String? ?? ''));
    return images;
  }

  Future<Map<String, dynamic>?> image(String id) async {
    final data = await _load();
    final value = (data['images'] as Map<String, dynamic>)[id];
    return value is Map<String, dynamic> ? Map<String, dynamic>.from(value) : null;
  }

  Future<Uint8List> imageBytes(String id) async {
    final item = await image(id);
    final path = item?['path'] as String?;
    if (path == null) throw const FileSystemException('Image is not in local history.');
    return File(path).readAsBytes();
  }

  Future<void> deleteImage(String id) async {
    final data = await _load();
    final images = data['images'] as Map<String, dynamic>;
    final item = images.remove(id);
    if (item is Map<String, dynamic> && item['path'] is String) {
      final file = File(item['path'] as String);
      if (await file.exists()) await file.delete();
    }
    await _save(data);
  }

  Future<void> clearImages() async {
    final current = await images();
    for (final item in current) {
      await deleteImage(item['id'] as String);
    }
  }

  Future<void> clearAllHistory() async {
    await clearConversations();
    await clearImages();
  }
}
