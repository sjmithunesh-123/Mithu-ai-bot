import 'package:flutter/services.dart';

enum AndroidDeviceCommandType {
  openApp,
  openSettings,
  call,
  message,
  setAlarm,
  volumeUp,
  volumeDown,
}

class AndroidDeviceCommand {
  const AndroidDeviceCommand({
    required this.type,
    required this.label,
    this.target,
    this.phoneNumber,
    this.message,
    this.hour,
    this.minute,
  });

  final AndroidDeviceCommandType type;
  final String label;
  final String? target;
  final String? phoneNumber;
  final String? message;
  final int? hour;
  final int? minute;

  bool get requiresConfirmation =>
      type == AndroidDeviceCommandType.call ||
      type == AndroidDeviceCommandType.message ||
      type == AndroidDeviceCommandType.setAlarm;
}

class AndroidDeviceCommandParser {
  static const _apps = <String, (String, List<String>)>{
    'whatsapp': ('WhatsApp', ['whatsapp', 'வாட்ஸ்அப்', 'வாட்சப்']),
    'youtube': ('YouTube', ['youtube', 'யூடியூப்']),
    'chrome': ('Chrome', ['chrome', 'குரோம்']),
    'camera': ('Camera', ['camera', 'கேமரா']),
    'maps': ('Maps', ['maps', 'google maps', 'மேப்ஸ்', 'வரைபடம்']),
    'phone': ('Phone', ['phone', 'dialer', 'தொலைபேசி', 'போன்']),
  };

  static const _settings = <String, (String, List<String>)>{
    'wifi': ('Wi-Fi settings', ['wifi', 'wi-fi', 'வைஃபை']),
    'bluetooth': ('Bluetooth settings', ['bluetooth', 'ப்ளூடூத்']),
    'display': ('Display settings', ['display settings', 'திரை அமைப்பு']),
    'sound': ('Sound settings', ['sound settings', 'ஒலி அமைப்பு']),
    'location': ('Location settings', ['location settings', 'இட அமைப்பு']),
    'app': ('App settings', ['app settings', 'application settings']),
    'main': ('Android Settings', ['settings', 'அமைப்புகள்']),
  };

  static const _openWords = [
    'open',
    'launch',
    'start',
    'show',
    'go to',
    'திற',
    'திறக்க',
    'ஓப்பன்',
    'காட்டு',
    'போ',
    'open pannu',
    'open pannunga',
    'thira',
    'thirakka',
    'kaatu',
  ];

  static AndroidDeviceCommand? parse(String input) {
    final text = _normalize(input);
    if (text.isEmpty) return null;

    final message = _parseMessage(text);
    if (message != null) return message;

    final call = _parseCall(text);
    if (call != null) return call;

    final alarm = _parseAlarm(text);
    if (alarm != null) return alarm;

    final volume = _parseVolume(text);
    if (volume != null) return volume;

    if (_containsOpenWord(text)) {
      for (final entry in _apps.entries) {
        if (entry.value.$2.any(text.contains)) {
          return AndroidDeviceCommand(
            type: AndroidDeviceCommandType.openApp,
            target: entry.key,
            label: entry.value.$1,
          );
        }
      }
      for (final entry in _settings.entries) {
        if (entry.value.$2.any(text.contains)) {
          return AndroidDeviceCommand(
            type: AndroidDeviceCommandType.openSettings,
            target: entry.key,
            label: entry.value.$1,
          );
        }
      }
    }
    return null;
  }

  static AndroidDeviceCommand? _parseCall(String text) {
    final match = RegExp(
      r'^(?:please\s+)?(?:call|dial|phone|கால்|அழை|டயல்)\s+(.+)$',
    ).firstMatch(text);
    if (match == null) return null;
    final number = _phoneNumber(match.group(1)!);
    if (number == null) return null;
    return AndroidDeviceCommand(
      type: AndroidDeviceCommandType.call,
      label: 'Call $number',
      phoneNumber: number,
    );
  }

  static AndroidDeviceCommand? _parseMessage(String text) {
    final match = RegExp(
      r'^(?:send\s+(?:a\s+)?(?:message|sms)|text|sms|message|'
      r'செய்தி|மெசேஜ்)\s+(\+?[0-9][0-9\s().-]{4,20})\s+(.+)$',
    ).firstMatch(text);
    if (match == null) return null;
    final number = _phoneNumber(match.group(1)!);
    final message = match.group(2)!.trim();
    if (number == null || message.isEmpty || message.length > 500) {
      return null;
    }
    return AndroidDeviceCommand(
      type: AndroidDeviceCommandType.message,
      label: 'Message $number',
      phoneNumber: number,
      message: message,
    );
  }

  static AndroidDeviceCommand? _parseAlarm(String text) {
    final hasAlarm = text.contains('alarm') || text.contains('அலாரம்');
    final hasSetAction = RegExp(
      r'\b(set|create|தயார்|வை|போடு)\b|அலாரம்\s*(?:வை|போடு)',
    ).hasMatch(text);
    if (!hasAlarm || !hasSetAction) return null;

    final time = RegExp(
      r'(\d{1,2})(?::(\d{2})|\s+(\d{2}))?\s*(am|pm)?\b',
    ).firstMatch(text);
    if (time == null) return null;
    var hour = int.parse(time.group(1)!);
    final minute = int.parse(time.group(2) ?? time.group(3) ?? '0');
    final meridiem = time.group(4);
    if (minute > 59) return null;
    if (meridiem != null) {
      if (hour < 1 || hour > 12) return null;
      hour = hour % 12 + (meridiem == 'pm' ? 12 : 0);
    } else if (hour > 23) {
      return null;
    }
    return AndroidDeviceCommand(
      type: AndroidDeviceCommandType.setAlarm,
      label: 'Set alarm',
      hour: hour,
      minute: minute,
    );
  }

  static AndroidDeviceCommand? _parseVolume(String text) {
    final up = RegExp(
      r'\b(?:volume|sound)\s+(?:up|increase|higher)\b|'
      r'\b(?:increase|raise)\s+(?:the\s+)?(?:volume|sound)\b|'
      r'சத்தம்\s*(?:அதிகம்|அதிகப்படுத்து)|'
      r'volume\s+(?:increase|up)\s+(?:pannu|panunga)',
    ).hasMatch(text);
    if (up) {
      return const AndroidDeviceCommand(
        type: AndroidDeviceCommandType.volumeUp,
        label: 'Increase volume',
      );
    }
    final down = RegExp(
      r'\b(?:volume|sound)\s+(?:down|decrease|lower)\b|'
      r'\b(?:decrease|lower|reduce)\s+(?:the\s+)?(?:volume|sound)\b|'
      r'சத்தம்\s*(?:குறை|குறைக்க)|'
      r'volume\s+(?:decrease|down)\s+(?:pannu|panunga)',
    ).hasMatch(text);
    if (down) {
      return const AndroidDeviceCommand(
        type: AndroidDeviceCommandType.volumeDown,
        label: 'Decrease volume',
      );
    }
    return null;
  }

  static String? _phoneNumber(String value) {
    final normalized = _normalizeDigits(value);
    final number = normalized.replaceAll(RegExp(r'[\s().-]'), '');
    if (!RegExp(r'^\+?[0-9]{5,15}$').hasMatch(number)) return null;
    return number;
  }

  static String _normalize(String value) => _normalizeDigits(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[,.!?;]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _normalizeDigits(String value) {
    final result = StringBuffer();
    for (final rune in value.runes) {
      if (rune >= 0x0BE6 && rune <= 0x0BEF) {
        result.write(rune - 0x0BE6);
      } else {
        result.writeCharCode(rune);
      }
    }
    return result.toString();
  }

  static bool _containsOpenWord(String text) {
    if (_openWords.any(text.contains)) return true;
    return RegExp(r'\b(open|launch|start|show|go to)\b').hasMatch(text);
  }
}

class DeviceControlResult {
  const DeviceControlResult(this.code);

  final String code;
  bool get succeeded => code == 'ok';
}

abstract interface class DeviceControlPlatform {
  Future<DeviceControlResult> execute(AndroidDeviceCommand command);
}

class AndroidDeviceControlPlatform implements DeviceControlPlatform {
  AndroidDeviceControlPlatform({
    MethodChannel channel = const MethodChannel('com.mithu.ai/device_control'),
  }) : _channel = channel;

  final MethodChannel _channel;

  @override
  Future<DeviceControlResult> execute(AndroidDeviceCommand command) async {
    try {
      switch (command.type) {
        case AndroidDeviceCommandType.openApp:
          final installed = await _channel.invokeMethod<bool>(
            'isAppInstalled',
            {'app': command.target},
          );
          if (installed != true)
            return const DeviceControlResult('not_installed');
          final opened = await _channel.invokeMethod<bool>(
            'openApp',
            {'app': command.target},
          );
          return DeviceControlResult(opened == true ? 'ok' : 'open_failed');
        case AndroidDeviceCommandType.openSettings:
          final opened = await _channel.invokeMethod<bool>(
            'openSettings',
            {'setting': command.target},
          );
          return DeviceControlResult(opened == true ? 'ok' : 'open_failed');
        case AndroidDeviceCommandType.call:
          final opened = await _channel.invokeMethod<bool>(
            'openDialer',
            {'phoneNumber': command.phoneNumber},
          );
          return DeviceControlResult(opened == true ? 'ok' : 'unavailable');
        case AndroidDeviceCommandType.message:
          final opened = await _channel.invokeMethod<bool>(
            'composeMessage',
            {
              'phoneNumber': command.phoneNumber,
              'message': command.message,
            },
          );
          return DeviceControlResult(opened == true ? 'ok' : 'unavailable');
        case AndroidDeviceCommandType.setAlarm:
          final opened = await _channel.invokeMethod<bool>(
            'setAlarm',
            {'hour': command.hour, 'minute': command.minute},
          );
          return DeviceControlResult(opened == true ? 'ok' : 'unavailable');
        case AndroidDeviceCommandType.volumeUp:
          final adjusted = await _channel.invokeMethod<bool>(
            'adjustVolume',
            {'direction': 'up'},
          );
          return DeviceControlResult(adjusted == true ? 'ok' : 'blocked');
        case AndroidDeviceCommandType.volumeDown:
          final adjusted = await _channel.invokeMethod<bool>(
            'adjustVolume',
            {'direction': 'down'},
          );
          return DeviceControlResult(adjusted == true ? 'ok' : 'blocked');
      }
    } on PlatformException catch (error) {
      return DeviceControlResult(error.code);
    } on MissingPluginException {
      return const DeviceControlResult('unsupported');
    }
  }
}
