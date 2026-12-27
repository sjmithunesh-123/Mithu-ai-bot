import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/services/api_service.dart';

void main() {
  const storageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, null);
  });

  test('allows the configured LAN HTTP backend in debug builds', () async {
    await ApiService.saveBaseUrl('http://192.168.31.99:8765');
  });

  test('rejects other remote HTTP backends', () async {
    await expectLater(
      ApiService.saveBaseUrl('http://192.168.31.100:8765'),
      throwsA(isA<ApiException>()),
    );
  });
}
