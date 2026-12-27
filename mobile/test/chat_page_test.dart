import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/pages/chat_page.dart';
import 'package:mithu_ai_bot/services/api_service.dart';

class _FakeApiService extends ApiService {
  _FakeApiService({this.reply = 'Test response'})
      : super(
          baseUrl: 'https://backend.example',
        );

  final String reply;
  String? deletedMessageId;

  @override
  Future<List<Map<String, dynamic>>> history() async => [];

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
        'response': reply,
        'model_name': 'gemini-3.5-flash-lite',
        'user_message_id': 'user-message-1',
        'assistant_message_id': 'assistant-message-1',
      };

  @override
  Future<Map<String, dynamic>> editMessage({
    required String id,
    required String content,
    required String language,
  }) async =>
      {
        'response': 'Edited response',
        'model_name': 'gemini-3.6-flash',
        'user_message_id': id,
        'assistant_message_id': 'assistant-message-1',
      };

  @override
  Future<void> deleteMessage(String id) async {
    deletedMessageId = id;
  }
}

void main() {
  testWidgets('welcome screen shows requested prompts and opens image mode',
      (tester) async {
    final api = _FakeApiService();
    var imageModeOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          api: api,
          conversationId: '',
          revision: 0,
          language: 'en',
          userName: 'Test User',
          onConversationChanged: (_) {},
          onNewConversation: () {},
          onOpenSettings: () {},
          onOpenVoice: () {},
          onOpenImages: () => imageModeOpened = true,
        ),
      ),
    );

    expect(find.text('How can I help you today?'), findsOneWidget);
    expect(find.text('Plan my day'), findsOneWidget);
    expect(find.text('Explain a difficult idea'), findsOneWidget);
    expect(find.text('Help me debug code'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generate an image'));
    expect(imageModeOpened, isTrue);
    api.close();
  });

  testWidgets('history request opens the existing conversation search',
      (tester) async {
    final api = _FakeApiService();
    var historyRequest = 0;
    late StateSetter rebuild;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return ChatPage(
              api: api,
              conversationId: '',
              revision: 0,
              historyRequest: historyRequest,
              language: 'en',
              userName: 'Test User',
              onConversationChanged: (_) {},
              onNewConversation: () {},
              onOpenSettings: () {},
              onOpenVoice: () {},
            );
          },
        ),
      ),
    );

    rebuild(() => historyRequest++);
    await tester.pumpAndSettle();
    expect(find.text('Conversation history'), findsOneWidget);
    expect(find.text('No conversations found.'), findsOneWidget);
    api.close();
  });

  testWidgets('send submits a message and renders the backend response',
      (tester) async {
    final api = _FakeApiService();
    var savedConversationId = '';

    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          api: api,
          conversationId: '',
          revision: 0,
          language: 'en',
          userName: 'Test User',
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

  testWidgets('renders copy controls for fenced code blocks', (tester) async {
    final api = _FakeApiService(reply: '```python\nprint("hello")\n```');
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          api: api,
          conversationId: '',
          revision: 0,
          language: 'en',
          userName: 'Test User',
          onConversationChanged: (_) {},
          onNewConversation: () {},
          onOpenSettings: () {},
          onOpenVoice: () {},
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).last, 'Show code');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(find.text('python'), findsOneWidget);
    expect(find.text('print("hello")'), findsOneWidget);
    api.close();
  });

  testWidgets('edits and deletes a persisted message', (tester) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          api: api,
          conversationId: '',
          revision: 0,
          language: 'en',
          userName: 'Test User',
          onConversationChanged: (_) {},
          onNewConversation: () {},
          onOpenSettings: () {},
          onOpenVoice: () {},
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).last, 'Original question');
    await tester.tap(find.byTooltip('Send'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    await tester.tap(find.byTooltip('Edit message'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Updated question');
    await tester.tap(find.text('Save and regenerate'));
    await tester.pumpAndSettle();

    expect(find.text('Updated question'), findsOneWidget);
    expect(find.text('Edited response'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete message').first);
    await tester.pumpAndSettle();
    expect(find.text('Updated question'), findsNothing);
    expect(api.deletedMessageId, 'user-message-1');
    api.close();
  });
}
