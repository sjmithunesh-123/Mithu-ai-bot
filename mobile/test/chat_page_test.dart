import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/pages/chat_page.dart';
import 'package:mithu_ai_bot/services/api_service.dart';

class _FakeApiService extends ApiService {
  _FakeApiService() : super(baseUrl: 'https://backend.example', token: 'test');

  @override
  Future<Map<String, dynamic>> chat({
    required String message,
    required String conversationId,
    required String language,
    bool voice = false,
    bool regenerate = false,
  }) async =>
      {
        'conversation_id': 'conversation-1',
        'response': 'Test response',
      };
}

void main() {
  testWidgets('send submits a message and renders the backend response', (tester) async {
    final api = _FakeApiService();
    var savedConversationId = '';

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          api: api,
          conversationId: '',
          revision: 0,
          language: 'en',
          onConversationChanged: (id) => savedConversationId = id,
          onNewConversation: () {},
          onOpenSettings: () {},
          onOpenVoice: () {},
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).last, 'Hello MITHU');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Hello MITHU'), findsOneWidget);
    expect(find.text('Test response'), findsOneWidget);
    expect(savedConversationId, 'conversation-1');
    api.close();
  });
}
