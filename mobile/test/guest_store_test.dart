import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/services/guest_store.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('mithu-guest-store-');
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('persists conversations and renamed titles across store instances',
      () async {
    final store = GuestStore(directory: directory);
    final id = await store.saveTurn(
      conversationId: '',
      prompt: 'Explain this idea',
      response: 'Here is an explanation.',
      modelName: 'test-model',
    );
    await store.renameConversation(id, 'A saved conversation');

    final reopened = GuestStore(directory: directory);
    final history = await reopened.conversations();
    final conversation = await reopened.conversation(id);

    expect(history.single['title'], 'A saved conversation');
    expect(history.single['message_count'], 2);
    expect(
      (conversation!['messages'] as List<Map<String, dynamic>>)
          .map((message) => message['content']),
      ['Explain this idea', 'Here is an explanation.'],
    );
  });

  test('keeps each device store independent', () async {
    final otherDirectory =
        await Directory.systemTemp.createTemp('mithu-guest-device-');
    try {
      final first = GuestStore(directory: directory);
      await first.saveTurn(
        conversationId: '',
        prompt: 'Private on this device',
        response: 'Only this device can load it.',
        modelName: 'test-model',
      );

      expect(
          await GuestStore(directory: otherDirectory).conversations(), isEmpty);
    } finally {
      await otherDirectory.delete(recursive: true);
    }
  });

  test('regeneration replaces only the prior assistant response', () async {
    final store = GuestStore(directory: directory);
    final id = await store.saveTurn(
      conversationId: '',
      prompt: 'Hello',
      response: 'First answer',
      modelName: 'test-model',
    );
    await store.saveTurn(
      conversationId: id,
      prompt: 'Hello',
      response: 'Second answer',
      modelName: 'test-model',
      replaceLastAssistant: true,
    );

    final messages =
        (await store.conversation(id))!['messages'] as List<dynamic>;
    expect(messages, hasLength(2));
    expect(messages.last['content'], 'Second answer');
  });

  test('stores image files locally and removes them with image history',
      () async {
    final store = GuestStore(directory: directory);
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    await store.saveImage(
      id: 'image-1',
      prompt: 'A small robot',
      provider: 'automatic1111',
      modelName: 'local',
      width: 256,
      height: 256,
      bytes: bytes,
    );

    expect(await store.imageBytes('image-1'), bytes);
    expect((await store.images()).single['url'], 'local://image-1');
    await store.deleteImage('image-1');
    expect(await store.images(), isEmpty);
  });
}
