import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart' as permissions;
import 'package:speech_to_text/speech_to_text.dart' as stt;

enum MicrophonePermissionState {
  granted,
  denied,
  permanentlyDenied,
  restricted,
}

typedef VoiceResultCallback = void Function(String text, bool isFinal);
typedef VoiceStatusCallback = void Function(String status);
typedef VoiceErrorCallback = void Function(String message);
typedef VoiceProgressCallback = void Function(int end);

final FlutterTts sharedDeviceTts = FlutterTts();

abstract interface class VoiceAssistantPlatform {
  Future<MicrophonePermissionState> microphonePermission();
  Future<MicrophonePermissionState> requestMicrophonePermission();
  Future<bool> initializeSpeech({
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  });
  Future<bool> listen({
    required String localeId,
    required VoiceResultCallback onResult,
  });
  Future<void> stopListening();
  Future<void> cancelListening();
  Future<void> configureSpeech({
    required String locale,
    required double rate,
    Map<String, String>? voice,
  });
  void setCompletionHandler(VoidCallback callback);
  void setProgressHandler(VoiceProgressCallback callback);
  Future<void> speak(String text);
  Future<void> pauseSpeaking();
  Future<void> stopSpeaking();
  Future<bool> openAppSettings();
}

class DeviceVoiceAssistantPlatform implements VoiceAssistantPlatform {
  DeviceVoiceAssistantPlatform({
    stt.SpeechToText? speech,
    FlutterTts? tts,
  })  : _speech = speech ?? stt.SpeechToText(),
        _tts = tts ?? sharedDeviceTts;

  final stt.SpeechToText _speech;
  final FlutterTts _tts;

  MicrophonePermissionState _mapPermission(
    permissions.PermissionStatus status,
  ) {
    if (status.isGranted) return MicrophonePermissionState.granted;
    if (status.isPermanentlyDenied) {
      return MicrophonePermissionState.permanentlyDenied;
    }
    if (status.isRestricted) return MicrophonePermissionState.restricted;
    return MicrophonePermissionState.denied;
  }

  @override
  Future<MicrophonePermissionState> microphonePermission() async =>
      _mapPermission(await permissions.Permission.microphone.status);

  @override
  Future<MicrophonePermissionState> requestMicrophonePermission() async =>
      _mapPermission(await permissions.Permission.microphone.request());

  @override
  Future<bool> initializeSpeech({
    required VoiceStatusCallback onStatus,
    required VoiceErrorCallback onError,
  }) =>
      _speech.initialize(
        onStatus: onStatus,
        onError: (error) => onError(error.errorMsg),
      );

  @override
  Future<bool> listen({
    required String localeId,
    required VoiceResultCallback onResult,
  }) async {
    await _speech.listen(
      listenOptions: stt.SpeechListenOptions(
        localeId: localeId,
        listenFor: const Duration(seconds: 45),
        pauseFor: const Duration(seconds: 4),
        partialResults: true,
        cancelOnError: true,
        onDevice: true,
        contextualPhrases: const ['MITHU', 'JARVIS', 'Gemini'],
      ),
      onResult: (result) =>
          onResult(result.recognizedWords, result.finalResult),
    );
    return _speech.isListening;
  }

  @override
  Future<void> stopListening() => _speech.stop();

  @override
  Future<void> cancelListening() => _speech.cancel();

  @override
  Future<void> configureSpeech({
    required String locale,
    required double rate,
    Map<String, String>? voice,
  }) async {
    final status = await _tts.setLanguage(locale);
    if (status == 0 || status == false) {
      if (locale == 'en-IN') {
        final fallbackStatus = await _tts.setLanguage('en-US');
        if (fallbackStatus == 0 || fallbackStatus == false) {
          throw StateError('No English speech voice is installed.');
        }
      } else {
        throw StateError('No Tamil speech voice is installed.');
      }
    }
    await _tts.setSpeechRate(rate.clamp(.25, 1.0).toDouble());
    if (voice != null) {
      final voiceStatus = await _tts.setVoice(voice);
      if (voiceStatus == 0 || voiceStatus == false) {
        await _tts.clearVoice();
      }
    }
  }

  @override
  void setCompletionHandler(VoidCallback callback) =>
      _tts.setCompletionHandler(callback);

  @override
  void setProgressHandler(VoiceProgressCallback callback) {
    _tts.setProgressHandler((_, __, end, ___) => callback(end));
  }

  @override
  Future<void> speak(String text) async {
    await _tts.speak(text);
  }

  @override
  Future<void> pauseSpeaking() async {
    await _tts.pause();
  }

  @override
  Future<void> stopSpeaking() async {
    await _tts.stop();
  }

  @override
  Future<bool> openAppSettings() => permissions.openAppSettings();
}
