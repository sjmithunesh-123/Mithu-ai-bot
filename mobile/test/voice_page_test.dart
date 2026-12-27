import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/pages/voice_page.dart';
import 'package:mithu_ai_bot/services/api_service.dart';
import 'package:mithu_ai_bot/services/android_device_control.dart';
import 'package:mithu_ai_bot/services/voice_assistant_platform.dart';

class _FakeApiService extends ApiService {
  _FakeApiService({
    this.reply = 'வணக்கம்! Hello there.',
  }) : super(
          baseUrl: 'https://backend.example',
        );

  final String reply;
  final List<bool> voiceTurns = [];
  final List<Map<String, String>> localTurns = [];
  String? lastMessage;
  String? lastConversationId;

  @override
  Future<Map<String, dynamic>> chat({
    required String message,
    required String conversationId,
    required String language,
    bool voice = false,
    bool regenerate = false,
  }) async {
    lastMessage = message;
    lastConversationId = conversationId;
    voiceTurns.add(voice);
    return {
      'conversation_id': 'conversation-1',
      'response': reply,
      'user_message_id': 'user-1',
      'assistant_message_id': 'assistant-1',
    };
  }

  @override
  Future<Map<String, dynamic>> conversation(String id) async => {
        'messages': [
          {'role': 'user', 'message': 'Earlier question'},
          {'role': 'assistant', 'message': 'Earlier answer'},
        ],
      };

  @override
  Future<String> saveLocalTurn({
    required String conversationId,
    required String prompt,
    required String response,
    required String modelName,
  }) async {
    localTurns.add({
      'prompt': prompt,
      'response': response,
      'model_name': modelName,
    });
    return conversationId.isEmpty
        ? 'device-control-conversation'
        : conversationId;
  }
}

class _FakeDeviceControl implements DeviceControlPlatform {
  final List<AndroidDeviceCommand> commands = [];

  @override
  Future<DeviceControlResult> execute(AndroidDeviceCommand command) async {
    commands.add(command);
    return const DeviceControlResult('ok');
  }
}

class _FakeVoicePlatform implements VoiceAssistantPlatform {
  _FakeVoicePlatform({
    this.permission = MicrophonePermissionState.granted,
    this.requestedPermission = MicrophonePermissionState.granted,
    this.available = true,
    this.listenStarts = true,
  });

  MicrophonePermissionState permission;
  MicrophonePermissionState requestedPermission;
  bool available;
  bool listenStarts;
  int permissionRequests = 0;
  int initializeCalls = 0;
  int listenCalls = 0;
  int stopListeningCalls = 0;
  int cancelListeningCalls = 0;
  int pauseCalls = 0;
  int stopSpeakingCalls = 0;
  int settingsCalls = 0;
  String? localeId;
  String? configuredLocale;
  double? configuredRate;
  VoiceResultCallback? onResult;
  VoiceStatusCallback? onStatus;
  VoiceErrorCallback? onError;
  VoidCallback? onComplete;
  VoiceProgressCallback? onProgress;
  final List<String> spoken = [];

  @override
  Future<MicrophonePermissionState> microphonePermission() async => permission;

  @override
  Future<MicrophonePermissionState> requestMicrophonePermission() async {
    permissionRequests++;
    permission = requestedPermission;
    return requestedPermission;
  }

  @override
  Future<bool> initializeSpeech({
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) async {
    initializeCalls++;
    this.onStatus = onStatus;
    this.onError = onError;
    return available;
  }

  @override
  Future<bool> listen({
    required String localeId,
    required VoiceResultCallback onResult,
  }) async {
    listenCalls++;
    this.localeId = localeId;
    this.onResult = onResult;
    return listenStarts;
  }

  @override
  Future<void> stopListening() async {
    stopListeningCalls++;
  }

  @override
  Future<void> cancelListening() async {
    cancelListeningCalls++;
  }

  @override
  Future<void> configureSpeech({
    required String locale,
    required double rate,
    Map<String, String>? voice,
  }) async {
    configuredLocale = locale;
    configuredRate = rate;
  }

  @override
  void setCompletionHandler(VoidCallback callback) => onComplete = callback;

  @override
  void setProgressHandler(VoiceProgressCallback callback) =>
      onProgress = callback;

  @override
  Future<void> speak(String text) async {
    spoken.add(text);
  }

  @override
  Future<void> pauseSpeaking() async {
    pauseCalls++;
  }

  @override
  Future<void> stopSpeaking() async {
    stopSpeakingCalls++;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsCalls++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, null);
  });

  Future<void> pumpVoicePage(
    WidgetTester tester, {
    required _FakeApiService api,
    required _FakeVoicePlatform platform,
    String language = 'en',
    String conversationId = '',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VoicePage(
          api: api,
          conversationId: conversationId,
          language: language,
          platform: platform,
          onConversationChanged: (_) {},
          onExit: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('voice turn uses on-device locale and existing chat history',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    var conversationId = '';

    await tester.pumpWidget(
      MaterialApp(
        home: VoicePage(
          api: api,
          conversationId: '',
          language: 'ta',
          platform: platform,
          onConversationChanged: (id) => conversationId = id,
          onExit: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(platform.permissionRequests, 0);
    expect(platform.configuredLocale, 'ta-IN');
    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(platform.localeId, 'ta_IN');
    expect(platform.listenCalls, 1);
    expect(platform.permissionRequests, 0);

    platform.onResult!('வணக்கம்', true);
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.lastMessage, 'வணக்கம்');
    expect(api.voiceTurns, [true]);
    expect(conversationId, 'conversation-1');
    expect(platform.spoken, ['வணக்கம்! Hello there.']);
    expect(find.text('Earlier question'), findsNothing);
    expect(find.byTooltip('Pause speaking'), findsOneWidget);

    platform.onProgress!(6);
    await tester.tap(find.byTooltip('Pause speaking'));
    await tester.pump();
    expect(platform.pauseCalls, 1);
    await tester.tap(find.byTooltip('Resume speaking'));
    await tester.pump();
    expect(platform.spoken.last, api.reply.substring(6));
    await tester.tap(find.byTooltip('Stop speaking'));
    await tester.pump();
    expect(platform.stopSpeakingCalls, 1);
    await tester.tap(find.byTooltip('Replay response'));
    await tester.pump();
    expect(platform.spoken.last, api.reply);
    api.close();
  });

  testWidgets('denied microphone still allows typed chat', (tester) async {
    final api = _FakeApiService(reply: 'Typed answer');
    final platform = _FakeVoicePlatform(
      permission: MicrophonePermissionState.denied,
      requestedPermission: MicrophonePermissionState.denied,
    );
    await pumpVoicePage(tester, api: api, platform: platform);

    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump();
    expect(platform.permissionRequests, 1);
    expect(platform.listenCalls, 0);
    expect(find.text('Microphone permission is required for voice input.'),
        findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Use text instead');
    await tester.pump();
    await tester.tap(find.byTooltip('Send text message'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.lastMessage, 'Use text instead');
    expect(api.voiceTurns, [false]);
    expect(platform.spoken, ['Typed answer']);
    api.close();
  });

  testWidgets('permanently denied permission opens settings without retrying',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform(
      permission: MicrophonePermissionState.permanentlyDenied,
      requestedPermission: MicrophonePermissionState.permanentlyDenied,
    );
    await pumpVoicePage(tester, api: api, platform: platform);

    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump();

    expect(platform.permissionRequests, 0);
    expect(platform.listenCalls, 0);
    await tester.ensureVisible(find.text('Open app settings'));
    await tester.tap(find.text('Open app settings'));
    await tester.pump();
    expect(platform.settingsCalls, 1);
    api.close();
  });

  testWidgets(
      'English voice uses Indian English and unavailable speech is clear',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform(available: false);
    await pumpVoicePage(tester, api: api, platform: platform);

    expect(platform.configuredLocale, 'en-IN');
    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(platform.localeId, isNull);
    expect(
      find.text(
        'On-device speech recognition is unavailable. You can still type below.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
    api.close();
  });

  testWidgets('English transcript uses the public guest voice chat route',
      (tester) async {
    final api = _FakeApiService(reply: 'Hello! How can I help?');
    final platform = _FakeVoicePlatform();
    await pumpVoicePage(tester, api: api, platform: platform);

    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(platform.localeId, 'en_IN');

    platform.onResult!('Hello MITHU', true);
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.lastMessage, 'Hello MITHU');
    expect(api.voiceTurns, [true]);
    expect(platform.spoken, ['Hello! How can I help?']);
    api.close();
  });

  testWidgets('speech output follows the language of the response text',
      (tester) async {
    final api = _FakeApiService(reply: 'வணக்கம்');
    final platform = _FakeVoicePlatform();
    await pumpVoicePage(tester, api: api, platform: platform, language: 'en');

    await tester.enterText(find.byType(TextField), 'Say hello in Tamil');
    await tester.pump();
    await tester.tap(find.byTooltip('Send text message'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(platform.configuredLocale, 'ta-IN');
    expect(platform.spoken, ['வணக்கம்']);
    api.close();
  });

  testWidgets('loads previous conversation messages', (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    await pumpVoicePage(
      tester,
      api: api,
      platform: platform,
      conversationId: 'conversation-1',
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Earlier question'), findsOneWidget);
    expect(find.text('Earlier answer'), findsOneWidget);
    api.close();
  });

  testWidgets('speech service start failure leaves text fallback available',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform(listenStarts: false);
    await pumpVoicePage(tester, api: api, platform: platform);

    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(platform.listenCalls, 1);
    expect(
      find.text(
        'On-device recognition could not start. Type your message below or check the device speech service.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
    api.close();
  });

  testWidgets('cancels listening when the app backgrounds', (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    await pumpVoicePage(tester, api: api, platform: platform);

    await tester.tap(find.bySemanticsLabel('Start listening'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(platform.listenCalls, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(platform.cancelListeningCalls, 1);
    expect(find.text('Tap the microphone to talk'), findsOneWidget);
    api.close();
  });

  testWidgets('device commands bypass chat API and are saved locally',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    final deviceControl = _FakeDeviceControl();
    var conversationId = '';

    await tester.pumpWidget(
      MaterialApp(
        home: VoicePage(
          api: api,
          conversationId: '',
          language: 'en',
          platform: platform,
          deviceControl: deviceControl,
          onConversationChanged: (id) => conversationId = id,
          onExit: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'open YouTube');
    await tester.pump();
    await tester
        .ensureVisible(find.byKey(const ValueKey('voice-send-message')));
    await tester.tap(find.byKey(const ValueKey('voice-send-message')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(deviceControl.commands.single.target, 'youtube');
    expect(api.lastMessage, isNull);
    expect(conversationId, 'device-control-conversation');
    expect(platform.spoken, ['Opening YouTube.']);
    expect(api.localTurns.single['prompt'], 'open YouTube');
    expect(api.localTurns.single['model_name'], 'android-device-control');
    api.close();
  });

  testWidgets('call action is not executed until user confirms',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    final deviceControl = _FakeDeviceControl();

    await tester.pumpWidget(
      MaterialApp(
        home: VoicePage(
          api: api,
          conversationId: '',
          language: 'en',
          platform: platform,
          deviceControl: deviceControl,
          onConversationChanged: (_) {},
          onExit: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'call 5551234567');
    await tester.pump();
    await tester
        .ensureVisible(find.byKey(const ValueKey('voice-send-message')));
    await tester.tap(find.byKey(const ValueKey('voice-send-message')));
    await tester.pump(const Duration(milliseconds: 100));

    expect(deviceControl.commands, isEmpty);
    expect(
      find.text(
        'This opens the dialer with 5551234567. It will not place a call.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(deviceControl.commands.single.type, AndroidDeviceCommandType.call);
    expect(api.lastMessage, isNull);
    api.close();
  });

  testWidgets('cancelling a call confirmation never executes the action',
      (tester) async {
    final api = _FakeApiService();
    final platform = _FakeVoicePlatform();
    final deviceControl = _FakeDeviceControl();

    await tester.pumpWidget(
      MaterialApp(
        home: VoicePage(
          api: api,
          conversationId: '',
          language: 'en',
          platform: platform,
          deviceControl: deviceControl,
          onConversationChanged: (_) {},
          onExit: () {},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), 'call 5551234567');
    await tester.pump();
    await tester
        .ensureVisible(find.byKey(const ValueKey('voice-send-message')));
    await tester.tap(find.byKey(const ValueKey('voice-send-message')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(deviceControl.commands, isEmpty);
    expect(platform.spoken, ['Cancelled. No action was taken.']);
    api.close();
  });
}
