import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mithu_ai_bot/services/api_service.dart';
import 'package:mithu_ai_bot/services/guest_store.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mithu-guest-api-');
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('sends guest chat context without a bearer token and stores the turn',
      () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'conversation_id': 'server-id',
          'response': 'A helpful answer',
          'model_name': 'test-model',
          'user_message_id': 'remote-user-id',
          'assistant_message_id': 'remote-assistant-id',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final store = GuestStore(directory: directory);
    final id = await store.saveTurn(
      conversationId: '',
      prompt: 'Earlier question',
      response: 'Earlier answer',
      modelName: 'test-model',
    );
    final api = ApiService(
      baseUrl: 'https://api.example.test',
      store: store,
      client: client,
      installationId: '123e4567-e89b-42d3-a456-426614174000',
    );

    final result = await api.chat(
      message: 'Follow-up',
      conversationId: id,
      language: 'en',
    );
    final requestBody = jsonDecode(captured!.body) as Map<String, dynamic>;
    final saved = await store.conversation(id);

    expect(captured!.url.path, '/v1/chat');
    expect(captured!.headers['authorization'], isNull);
    expect(
      captured!.headers['x-installation-id'],
      '123e4567-e89b-42d3-a456-426614174000',
    );
    expect((requestBody['history'] as List).length, 2);
    expect(result['conversation_id'], id);
    expect((saved!['messages'] as List).length, 4);
    api.close();
  });

  test('sends voice turns without an Authorization header', () async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'conversation_id': 'voice-server-id',
          'response': 'Voice response',
          'model_name': 'test-model',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = ApiService(
      baseUrl: 'https://api.example.test',
      store: GuestStore(directory: directory),
      client: client,
      installationId: '123e4567-e89b-42d3-a456-426614174000',
    );

    await api.chat(
      message: 'Hello MITHU',
      conversationId: '',
      language: 'en',
      voice: true,
    );

    expect(captured!.url.path, '/v1/voice/turn');
    expect(captured!.headers['authorization'], isNull);
    expect(captured!.headers['x-jarvis-token'], isNull);
    api.close();
  });
}
