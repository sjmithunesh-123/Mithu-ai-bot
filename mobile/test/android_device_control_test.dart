import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/services/android_device_control.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.mithu.ai/device_control');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('recognizes supported apps in English, Tamil, and Tanglish', () {
    final commands = [
      AndroidDeviceCommandParser.parse('Open YouTube'),
      AndroidDeviceCommandParser.parse('வாட்ஸ்அப் திற'),
      AndroidDeviceCommandParser.parse('Chrome open pannu'),
      AndroidDeviceCommandParser.parse('கேமரா திறக்கவும்'),
    ];

    expect(commands.map((command) => command?.target), [
      'youtube',
      'whatsapp',
      'chrome',
      'camera',
    ]);
  });

  test('only opens settings shortcuts, never toggles system settings', () {
    expect(
      AndroidDeviceCommandParser.parse('open Wi-Fi settings')?.target,
      'wifi',
    );
    expect(
      AndroidDeviceCommandParser.parse('Bluetooth on pannu'),
      isNull,
    );
  });

  test('call and message commands require confirmation and valid numbers', () {
    final call = AndroidDeviceCommandParser.parse('call +1 (555) 123-4567');
    final message = AndroidDeviceCommandParser.parse(
      'message 5551234567 வணக்கம்',
    );

    expect(call?.type, AndroidDeviceCommandType.call);
    expect(call?.phoneNumber, '+15551234567');
    expect(call?.requiresConfirmation, isTrue);
    expect(message?.type, AndroidDeviceCommandType.message);
    expect(message?.message, 'வணக்கம்');
    expect(message?.requiresConfirmation, isTrue);
    expect(AndroidDeviceCommandParser.parse('call Mom'), isNull);
    expect(AndroidDeviceCommandParser.parse('message 123 hi'), isNull);
  });

  test('parses explicit alarms and bounded volume steps', () {
    final alarm = AndroidDeviceCommandParser.parse('set alarm for 6:30 PM');
    final tamilAlarm = AndroidDeviceCommandParser.parse('அலாரம் வை ௬:௩௦');

    expect(alarm?.hour, 18);
    expect(alarm?.minute, 30);
    expect(alarm?.requiresConfirmation, isTrue);
    expect(tamilAlarm?.hour, 6);
    expect(tamilAlarm?.minute, 30);
    expect(
      AndroidDeviceCommandParser.parse('volume increase pannu')?.type,
      AndroidDeviceCommandType.volumeUp,
    );
    expect(
      AndroidDeviceCommandParser.parse('சத்தம் குறைக்கவும்')?.type,
      AndroidDeviceCommandType.volumeDown,
    );
    expect(AndroidDeviceCommandParser.parse('run rm -rf /'), isNull);
  });

  test('checks installation before launching an allowlisted app', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final command = AndroidDeviceCommandParser.parse('open WhatsApp')!;

    final result =
        await AndroidDeviceControlPlatform(channel: channel).execute(command);

    expect(result.succeeded, isTrue);
    expect(calls.map((call) => call.method), [
      'isAppInstalled',
      'openApp',
    ]);
    expect(calls.first.arguments, {'app': 'whatsapp'});
  });

  test('reports an unavailable app without attempting to launch it', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return false;
    });
    final command = AndroidDeviceCommandParser.parse('open Chrome')!;

    final result =
        await AndroidDeviceControlPlatform(channel: channel).execute(command);

    expect(result.code, 'not_installed');
    expect(calls.map((call) => call.method), ['isAppInstalled']);
  });
}
