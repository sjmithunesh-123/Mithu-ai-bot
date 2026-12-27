import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/android_device_control.dart';
import '../services/voice_assistant_platform.dart';
import '../widgets/robot_avatar.dart';

class VoicePage extends StatefulWidget {
  const VoicePage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.language,
    required this.onConversationChanged,
    required this.onExit,
    this.platform,
    this.deviceControl,
    this.onOpenNavigation,
  });

  final ApiService api;
  final String conversationId;
  final String language;
  final ValueChanged<String> onConversationChanged;
  final VoidCallback onExit;
  final VoiceAssistantPlatform? platform;
  final DeviceControlPlatform? deviceControl;
  final VoidCallback? onOpenNavigation;

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> with WidgetsBindingObserver {
  late final VoiceAssistantPlatform _platform =
      widget.platform ?? DeviceVoiceAssistantPlatform();
  late final DeviceControlPlatform _deviceControl =
      widget.deviceControl ?? AndroidDeviceControlPlatform();
  final TextEditingController _draft = TextEditingController();
  RobotState _state = RobotState.idle;
  String _transcript = '';
  String _reply = '';
  String? _error;
  String? _ttsError;
  bool _available = false;
  bool _muted = false;
  bool _paused = false;
  bool _handlingFinal = false;
  MicrophonePermissionState? _permissionState;
  Future<bool>? _speechInitialization;
  double _speechRate = .48;
  Map<String, String>? _voice;
  String? _configuredTtsLocale;
  List<Map<String, String>> _messages = [];
  int _historyGeneration = 0;
  int _speechOffset = 0;
  int _speechBaseOffset = 0;
  Timer? _resetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _platform.setCompletionHandler(_onSpeechComplete);
    _platform.setProgressHandler(_onSpeechProgress);
    unawaited(_initializeTts());
    unawaited(_refreshMicrophoneStatus());
    unawaited(_loadConversation());
  }

  @override
  void didUpdateWidget(covariant VoicePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) unawaited(_initializeTts());
    if (oldWidget.conversationId != widget.conversationId ||
        oldWidget.api != widget.api) {
      unawaited(_loadConversation());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _resetTimer?.cancel();
    _draft.dispose();
    unawaited(_disposePlatform());
    super.dispose();
  }

  Future<void> _disposePlatform() async {
    if (_state == RobotState.listening) {
      try {
        await _platform.cancelListening();
      } on Exception catch (error) {
        debugPrint('Could not cancel speech recognition on dispose: $error');
      }
    }
    if (_state == RobotState.speaking || _state == RobotState.paused) {
      try {
        await _platform.stopSpeaking();
      } on Exception catch (error) {
        debugPrint('Could not stop speech output on dispose: $error');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.inactive &&
        state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached) {
      return;
    }
    unawaited(_stopForBackground());
    if (mounted) {
      setState(() {
        _state = RobotState.idle;
        _paused = false;
      });
    }
  }

  Future<void> _stopForBackground() async {
    try {
      if (_state == RobotState.listening) await _platform.cancelListening();
      if (_state == RobotState.speaking || _state == RobotState.paused) {
        await _platform.stopSpeaking();
      }
    } on Exception catch (error) {
      debugPrint('Could not stop voice services in the background: $error');
      if (mounted) _showError('Voice services could not be stopped: $error');
    }
  }

  Future<void> _refreshMicrophoneStatus() async {
    try {
      final status = await _platform.microphonePermission();
      if (mounted) setState(() => _permissionState = status);
    } catch (error) {
      if (mounted) _showError('Microphone status is unavailable: $error');
    }
  }

  Future<void> _initializeSpeech() async {
    if (_available) return;
    final activeInitialization = _speechInitialization;
    if (activeInitialization != null) {
      await activeInitialization;
      return;
    }
    final initialization = _platform.initializeSpeech(
      onStatus: (status) {
        if (mounted &&
            status == 'notListening' &&
            _state == RobotState.listening) {
          setState(() => _state = RobotState.idle);
        }
      },
      onError: (message) {
        if (!mounted || _handlingFinal) return;
        _showError(message);
      },
    );
    _speechInitialization = initialization;
    try {
      final available = await initialization;
      if (mounted) setState(() => _available = available);
      if (!available) {
        _showError(
          'On-device speech recognition is unavailable. You can still type below.',
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        _showError('Speech recognition is unavailable: $error');
      }
    } finally {
      if (identical(_speechInitialization, initialization)) {
        _speechInitialization = null;
      }
    }
  }

  Future<void> _initializeTts() async {
    try {
      final rate =
          await ApiService.readPreference('voice_speed', fallback: '.48');
      _speechRate = (double.tryParse(rate) ?? .48).clamp(.25, 1.0).toDouble();
      final savedVoice =
          await ApiService.readPreference(ApiService.storageVoiceKey);
      final voiceLocale = widget.language == 'ta' ? 'ta' : 'en';
      Map<String, String>? voice;
      if (savedVoice.isNotEmpty) {
        try {
          final stored = jsonDecode(savedVoice) as Map<String, dynamic>;
          final locale = stored['locale'] as String? ?? '';
          if (locale.toLowerCase().startsWith(voiceLocale)) {
            voice = {
              'name': stored['name'] as String? ?? '',
              'locale': locale,
            };
          }
        } on FormatException {
          await ApiService.savePreference(ApiService.storageVoiceKey, '');
        } on TypeError {
          await ApiService.savePreference(ApiService.storageVoiceKey, '');
        }
      }
      await _platform.configureSpeech(
        locale: _preferredTtsLocale,
        rate: _speechRate,
        voice: voice,
      );
      if (!mounted) return;
      setState(() {
        _voice = voice;
        _configuredTtsLocale = _preferredTtsLocale;
        _ttsError = null;
      });
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _ttsError = 'Device speech output is unavailable: $error';
        });
      }
    }
  }

  Future<void> _loadConversation() async {
    final generation = ++_historyGeneration;
    if (widget.conversationId.isEmpty) {
      if (mounted) setState(() => _messages = []);
      return;
    }
    try {
      final data = await widget.api.conversation(widget.conversationId);
      if (!mounted || generation != _historyGeneration) return;
      final messages = (data['messages'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((message) => {
                'role': message['role']?.toString() ?? 'assistant',
                'message':
                    (message['message'] ?? message['content'] ?? '').toString(),
              })
          .where((message) => message['message']!.isNotEmpty)
          .toList();
      setState(() => _messages = messages);
    } on Exception catch (error) {
      if (mounted && generation == _historyGeneration) {
        _showError('Conversation history could not be loaded: $error');
      }
    }
  }

  Future<bool> _ensureMicrophonePermission() async {
    try {
      var status = await _platform.microphonePermission();
      if (status == MicrophonePermissionState.denied) {
        status = await _platform.requestMicrophonePermission();
      }
      if (!mounted) return false;
      setState(() => _permissionState = status);
      if (status == MicrophonePermissionState.granted) return true;

      final permanentlyDenied =
          status == MicrophonePermissionState.permanentlyDenied;
      _showError(
        status == MicrophonePermissionState.restricted
            ? 'Microphone access is restricted on this device.'
            : 'Microphone permission is required for voice input.',
      );
      if (permanentlyDenied) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Enable microphone access in Android app settings.',
            ),
            action: SnackBarAction(
              label: 'Open settings',
              onPressed: () async {
                try {
                  await _platform.openAppSettings();
                } catch (error) {
                  if (mounted)
                    _showError('Could not open app settings: $error');
                }
              },
            ),
          ),
        );
      }
      return false;
    } on Exception catch (error) {
      if (mounted)
        _showError('Microphone permission could not be checked: $error');
      return false;
    }
  }

  Future<void> _toggleListening() async {
    if (_state == RobotState.speaking || _state == RobotState.paused) {
      await _stopSpeaking();
      return;
    }
    if (_state == RobotState.listening) {
      try {
        await _platform.stopListening();
        if (mounted && _state == RobotState.listening) {
          setState(() => _state = RobotState.idle);
        }
      } on Exception catch (error) {
        if (mounted) _showError('Could not stop speech recognition: $error');
      }
      return;
    }
    if (_state == RobotState.thinking || !await _ensureMicrophonePermission()) {
      return;
    }
    _resetTimer?.cancel();
    setState(() {
      _error = null;
      _transcript = '';
      _draft.clear();
      _state = RobotState.listening;
      _handlingFinal = false;
    });
    await _initializeSpeech();
    if (!mounted) return;
    if (!_available) return;
    try {
      final started = await _platform.listen(
        localeId: widget.language == 'ta' ? 'ta_IN' : 'en_IN',
        onResult: (text, isFinal) {
          if (!mounted) return;
          setState(() {
            _transcript = text;
            _draft.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            );
          });
          if (isFinal && text.trim().isNotEmpty) {
            unawaited(_sendTurn(text.trim(), fromVoice: true));
          }
        },
      );
      if (!started && mounted && _state == RobotState.listening) {
        _showError(
          'On-device recognition could not start. Type your message below or check the device speech service.',
        );
      }
    } on Exception catch (error) {
      if (mounted) {
        _showError(
          'On-device speech recognition is unavailable: $error. You can type below.',
        );
      }
    }
  }

  Future<void> _sendDraft() async {
    await _sendTurn(_draft.text.trim(), fromVoice: false);
  }

  Future<void> _sendTurn(String text, {required bool fromVoice}) async {
    if (_handlingFinal ||
        _state == RobotState.thinking ||
        text.trim().isEmpty) {
      return;
    }
    _handlingFinal = true;
    final message = text.trim();
    try {
      if (_state == RobotState.listening) await _platform.stopListening();
      if (!mounted) return;
      setState(() {
        _transcript = fromVoice ? message : '';
        _error = null;
        _state = RobotState.thinking;
      });
      final deviceCommand = AndroidDeviceCommandParser.parse(message);
      if (deviceCommand != null) {
        await _performDeviceCommand(message, deviceCommand);
        return;
      }
      final result = await widget.api.chat(
        message: message,
        conversationId: widget.conversationId,
        language: widget.language,
        voice: fromVoice,
      );
      if (!mounted) return;
      final response = result['response'] as String? ?? '';
      final conversationId =
          result['conversation_id'] as String? ?? widget.conversationId;
      setState(() {
        _draft.clear();
        _reply = response;
        _messages = [
          ..._messages,
          {'role': 'user', 'message': message},
          if (response.isNotEmpty) {'role': 'assistant', 'message': response},
        ];
      });
      if (conversationId.isNotEmpty) {
        widget.onConversationChanged(conversationId);
      }
      if (response.isEmpty) {
        setState(() => _state = RobotState.happy);
      } else if (_muted || _ttsError != null) {
        setState(() => _state = RobotState.happy);
      } else {
        await _speakReply();
      }
    } on Exception catch (error) {
      if (mounted) {
        _draft.text = message;
        _showError(error.toString());
      }
    } finally {
      _handlingFinal = false;
    }
  }

  Future<void> _performDeviceCommand(
    String prompt,
    AndroidDeviceCommand command,
  ) async {
    var result = const DeviceControlResult('ok');
    if (command.requiresConfirmation) {
      final confirmed = await _confirmDeviceCommand(command);
      if (!confirmed) {
        result = const DeviceControlResult('cancelled');
      }
    }
    if (result.succeeded && result.code != 'cancelled') {
      result = await _deviceControl.execute(command);
    }
    final response = _deviceCommandResponse(command, result.code);
    final conversationId = await widget.api.saveLocalTurn(
      conversationId: widget.conversationId,
      prompt: prompt,
      response: response,
      modelName: 'android-device-control',
    );
    if (!mounted) return;
    setState(() {
      _draft.clear();
      _reply = response;
      _messages = [
        ..._messages,
        {'role': 'user', 'message': prompt},
        {'role': 'assistant', 'message': response},
      ];
    });
    if (conversationId.isNotEmpty) {
      widget.onConversationChanged(conversationId);
    }
    if (_muted || _ttsError != null) {
      setState(() => _state = RobotState.happy);
    } else {
      await _speakReply();
    }
  }

  Future<bool> _confirmDeviceCommand(AndroidDeviceCommand command) async {
    final tamil = widget.language == 'ta';
    final alarmTime = '${command.hour?.toString().padLeft(2, '0')}:'
        '${command.minute?.toString().padLeft(2, '0')}';
    final detail = switch (command.type) {
      AndroidDeviceCommandType.call => tamil
          ? '${command.phoneNumber} எண்ணுடன் டயலர் திறக்கும். அழைப்பு தானாகச் செய்யப்படாது.'
          : 'This opens the dialer with ${command.phoneNumber}. It will not place a call.',
      AndroidDeviceCommandType.message => tamil
          ? '${command.phoneNumber} எண்ணுக்கு இந்தச் செய்தி வரைவாகத் திறக்கும்; அனுப்பப்படாது:\n${command.message}'
          : 'This opens the message composer for ${command.phoneNumber} with this draft. It will not send:\n${command.message}',
      AndroidDeviceCommandType.setAlarm => tamil
          ? '$alarmTime நேரத்திற்கான அலாரம் கடிகார செயலியில் திறக்கும். சேமிப்பதற்கு முன் சரிபார்க்கவும்.'
          : 'This opens the clock app to review and save the $alarmTime alarm.',
      _ => command.label,
    };
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(
                tamil ? 'செயலை உறுதிப்படுத்தவும்' : 'Confirm device action'),
            content: Text(detail),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(tamil ? 'ரத்து' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(tamil ? 'தொடரவும்' : 'Continue'),
              ),
            ],
          ),
        ) ??
        false;
  }

  String _deviceCommandResponse(
    AndroidDeviceCommand command,
    String resultCode,
  ) {
    if (resultCode == 'cancelled') {
      return widget.language == 'ta'
          ? 'செயல் ரத்து செய்யப்பட்டது. எதுவும் செய்யப்படவில்லை.'
          : 'Cancelled. No action was taken.';
    }
    if (resultCode != 'ok') {
      if (resultCode == 'not_installed') {
        return widget.language == 'ta'
            ? '${command.label} இந்த சாதனத்தில் நிறுவப்படவில்லை.'
            : '${command.label} is not installed on this device.';
      }
      return widget.language == 'ta'
          ? 'இந்தச் செயலை Android அனுமதிக்கவில்லை அல்லது கையாளக்கூடிய செயலி இல்லை.'
          : 'Android blocked this action or no compatible app is available.';
    }
    if (widget.language == 'ta') {
      return switch (command.type) {
        AndroidDeviceCommandType.openApp =>
          '${command.label} திறக்கப்படுகிறது.',
        AndroidDeviceCommandType.openSettings =>
          '${command.label} திறக்கப்படுகிறது. மாற்றங்களை Android அமைப்புகளில் நீங்களே செய்யலாம்.',
        AndroidDeviceCommandType.call =>
          'டயலர் திறக்கப்பட்டது. அழைப்பைத் தொடங்க எண்ணைச் சரிபார்த்து நீங்களே அழுத்தவும்.',
        AndroidDeviceCommandType.message =>
          'செய்தி வரைவு திறக்கப்பட்டது. அனுப்ப Send பொத்தானை நீங்களே அழுத்தவும்.',
        AndroidDeviceCommandType.setAlarm =>
          'கடிகார செயலி திறக்கப்பட்டது. அலாரத்தைச் சரிபார்த்து சேமிக்கவும்.',
        AndroidDeviceCommandType.volumeUp =>
          'மீடியா ஒலி ஒரு படி அதிகரிக்கப்பட்டது.',
        AndroidDeviceCommandType.volumeDown =>
          'மீடியா ஒலி ஒரு படி குறைக்கப்பட்டது.',
      };
    }
    return switch (command.type) {
      AndroidDeviceCommandType.openApp => 'Opening ${command.label}.',
      AndroidDeviceCommandType.openSettings =>
        'Opening ${command.label}. Make any changes yourself in Android settings.',
      AndroidDeviceCommandType.call =>
        'The dialer is open. Review the number and tap Call yourself.',
      AndroidDeviceCommandType.message =>
        'The message draft is open. Tap Send yourself when ready.',
      AndroidDeviceCommandType.setAlarm =>
        'The clock app is open. Review and save the alarm there.',
      AndroidDeviceCommandType.volumeUp => 'Media volume increased one step.',
      AndroidDeviceCommandType.volumeDown => 'Media volume decreased one step.',
    };
  }

  void _onSpeechProgress(int end) {
    if (!mounted) return;
    _speechOffset = (_speechBaseOffset + end).clamp(0, _reply.length);
  }

  void _onSpeechComplete() {
    if (!mounted || _state != RobotState.speaking) return;
    setState(() {
      _state = RobotState.happy;
      _paused = false;
      _speechOffset = 0;
    });
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _state == RobotState.happy) {
        setState(() => _state = RobotState.idle);
      }
    });
  }

  Future<void> _speakReply({bool resume = false}) async {
    final start = resume ? _speechOffset.clamp(0, _reply.length) : 0;
    final remaining = _reply.substring(start).trimLeft();
    if (remaining.isEmpty) {
      _onSpeechComplete();
      return;
    }
    _speechBaseOffset = start;
    _paused = false;
    setState(() => _state = RobotState.speaking);
    try {
      final locale = _responseTtsLocale(_reply);
      if (_configuredTtsLocale != locale) {
        final voiceLocale = _voice?['locale']?.toLowerCase() ?? '';
        final voice =
            voiceLocale.startsWith(locale.substring(0, 2)) ? _voice : null;
        await _platform.configureSpeech(
          locale: locale,
          rate: _speechRate,
          voice: voice,
        );
        _configuredTtsLocale = locale;
        _ttsError = null;
      }
      await _platform.speak(remaining);
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _ttsError = 'Device speech output failed: $error';
          _state = RobotState.happy;
        });
      }
    }
  }

  String get _preferredTtsLocale => widget.language == 'ta' ? 'ta-IN' : 'en-IN';

  String _responseTtsLocale(String text) =>
      RegExp(r'[\u0B80-\u0BFF]').hasMatch(text) ? 'ta-IN' : 'en-IN';

  Future<void> _togglePause() async {
    try {
      if (_state == RobotState.speaking) {
        await _platform.pauseSpeaking();
        if (mounted) {
          setState(() {
            _paused = true;
            _state = RobotState.paused;
          });
        }
      } else if (_state == RobotState.paused) {
        await _speakReply(resume: true);
      }
    } on Exception catch (error) {
      if (mounted) _showError('Speech playback could not be paused: $error');
    }
  }

  Future<void> _stopSpeaking() async {
    try {
      await _platform.stopSpeaking();
      if (mounted) {
        setState(() {
          _state = RobotState.happy;
          _paused = false;
          _speechOffset = 0;
        });
      }
    } on Exception catch (error) {
      if (mounted) _showError('Could not stop speech output: $error');
    }
  }

  Future<void> _replay() async {
    if (_reply.isEmpty || _muted) return;
    _speechOffset = 0;
    await _speakReply();
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    if (_muted &&
        (_state == RobotState.speaking || _state == RobotState.paused)) {
      await _stopSpeaking();
    }
  }

  Future<void> _exit() async {
    try {
      await _platform.cancelListening();
      await _platform.stopSpeaking();
    } on Exception catch (error) {
      if (mounted) _showError('Could not stop voice services: $error');
    }
    if (!mounted) return;
    setState(() {
      _state = RobotState.idle;
      _paused = false;
    });
    widget.onExit();
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _state = RobotState.error;
    });
  }

  String get _microphoneLabel {
    switch (_permissionState) {
      case MicrophonePermissionState.granted:
        return 'Microphone ready · audio stays on-device where supported';
      case MicrophonePermissionState.denied:
        return 'Microphone permission will be requested when you tap the mic';
      case MicrophonePermissionState.permanentlyDenied:
        return 'Microphone permission is disabled in Android settings';
      case MicrophonePermissionState.restricted:
        return 'Microphone access is restricted by this device';
      case null:
        return 'Microphone has not been activated';
    }
  }

  Widget _conversationHistory() {
    if (_messages.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final messages = _messages.length > 8
        ? _messages.sublist(_messages.length - 8)
        : _messages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'RECENT CONVERSATION',
            style: TextStyle(
              color: colors.primary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final message in messages)
          Align(
            alignment: message['role'] == 'user'
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 340),
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: message['role'] == 'user'
                    ? colors.primaryContainer
                    : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(13),
              ),
              child: SelectableText(message['message'] ?? ''),
            ),
          ),
      ],
    );
  }

  Widget _textFallback() => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _draft,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendDraft(),
              decoration: const InputDecoration(
                hintText: 'Type a message instead…',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const ValueKey('voice-send-message'),
            tooltip: 'Send text message',
            onPressed: _draft.text.trim().isEmpty ? null : _sendDraft,
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ],
      );

  Widget _microphoneButton() => Semantics(
        button: true,
        label: switch (_state) {
          RobotState.listening => 'Stop listening',
          RobotState.speaking || RobotState.paused => 'Stop speaking',
          RobotState.thinking => 'Processing voice message',
          _ => 'Start listening',
        },
        child: GestureDetector(
          onTap: _state == RobotState.thinking ? null : _toggleListening,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _state == RobotState.listening
                  ? const Color(0xFF188DDA)
                  : const Color(0xFF0D2C49),
              border: Border.all(color: const Color(0xFF56BFFF), width: 2),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF27A6FF).withValues(
                    alpha: _state == RobotState.listening ? .38 : .16,
                  ),
                  blurRadius: 24,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: Center(
              child: _state == RobotState.thinking
                  ? const SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : Icon(
                      _state == RobotState.listening
                          ? Icons.stop_rounded
                          : Icons.mic_none_rounded,
                      size: 34,
                      color: Colors.white,
                    ),
            ),
          ),
        ),
      );

  Widget _playbackButton({
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) =>
      IconButton.outlined(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon),
        style: IconButton.styleFrom(
          minimumSize: const Size(54, 54),
          foregroundColor: const Color(0xFF75D4FF),
        ),
      );

  String get _status {
    if (_error != null) return 'Something needs attention';
    switch (_state) {
      case RobotState.listening:
        return "I'm listening…";
      case RobotState.thinking:
        return 'Thinking…';
      case RobotState.speaking:
        return 'Speaking';
      case RobotState.paused:
        return 'Speech paused';
      case RobotState.happy:
        return 'Ready for another question';
      case RobotState.error:
        return 'Voice assistant unavailable';
      case RobotState.idle:
        return 'Tap the microphone to talk';
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_exit());
        },
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Exit voice assistant',
              onPressed: _exit,
              icon: const Icon(Icons.close_rounded),
            ),
            title: const Text(
              'VOICE COMPANION',
              style: TextStyle(
                  fontSize: 13,
                  letterSpacing: 1.7,
                  fontWeight: FontWeight.w700),
            ),
            centerTitle: true,
            actions: [
              if (widget.onOpenNavigation != null)
                IconButton(
                  tooltip: 'Open navigation',
                  onPressed: widget.onOpenNavigation,
                  icon: const Icon(Icons.menu_rounded),
                ),
              IconButton(
                tooltip: _muted ? 'Unmute voice' : 'Mute voice',
                onPressed: () => unawaited(_toggleMute()),
                icon: Icon(_muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            minHeight: constraints.maxHeight - 28),
                        child: Column(
                          children: [
                            Container(
                              height: math
                                  .min(constraints.maxHeight * .38, 280.0)
                                  .toDouble(),
                              constraints: const BoxConstraints(minHeight: 175),
                              child: RobotAvatar(state: _state),
                            ),
                            Text(
                              'MITHU',
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 3.5,
                              ),
                            ),
                            const SizedBox(height: 8),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Text(
                                _status,
                                key: ValueKey(_status),
                                style: TextStyle(
                                  color: _state == RobotState.error
                                      ? Theme.of(context).colorScheme.error
                                      : Theme.of(context).colorScheme.primary,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(height: 17),
                            SizedBox(
                              height: 40,
                              child: _Waveform(
                                active: _state == RobotState.listening ||
                                    _state == RobotState.speaking,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              _microphoneLabel,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: .55),
                                fontSize: 12,
                              ),
                            ),
                            if (_ttsError != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _ttsError!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFFFB66D),
                                  height: 1.4,
                                ),
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    color: Color(0xFFFF9AA4), height: 1.4),
                              ),
                            ],
                            if (_permissionState ==
                                MicrophonePermissionState
                                    .permanentlyDenied) ...[
                              const SizedBox(height: 6),
                              TextButton.icon(
                                onPressed: () async {
                                  try {
                                    await _platform.openAppSettings();
                                  } on Exception catch (error) {
                                    if (mounted) {
                                      _showError(
                                        'Could not open app settings: $error',
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.settings_outlined),
                                label: const Text('Open app settings'),
                              ),
                            ],
                            if (_state == RobotState.listening &&
                                _transcript.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              _transcriptCard('LIVE TRANSCRIPT', _transcript),
                            ],
                            if (_messages.isNotEmpty) ...[
                              const SizedBox(height: 18),
                              _conversationHistory(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _textFallback(),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_reply.isNotEmpty &&
                              !_muted &&
                              _state != RobotState.speaking &&
                              _state != RobotState.paused &&
                              _state != RobotState.listening)
                            _playbackButton(
                              tooltip: 'Replay response',
                              icon: Icons.replay_rounded,
                              onPressed: () => unawaited(_replay()),
                            ),
                          if (_reply.isNotEmpty &&
                              !_muted &&
                              _state != RobotState.listening)
                            const SizedBox(width: 12),
                          if (_state == RobotState.speaking ||
                              _state == RobotState.paused) ...[
                            _playbackButton(
                              tooltip: _paused
                                  ? 'Resume speaking'
                                  : 'Pause speaking',
                              icon: _paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                              onPressed: () => unawaited(_togglePause()),
                            ),
                            const SizedBox(width: 12),
                            _playbackButton(
                              tooltip: 'Stop speaking',
                              icon: Icons.stop_rounded,
                              onPressed: () => unawaited(_stopSpeaking()),
                            ),
                            const SizedBox(width: 12),
                          ],
                          _microphoneButton(),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _transcriptCard(String title, String value) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outline.withValues(alpha: .55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: colors.primary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(value, style: const TextStyle(height: 1.45)),
        ],
      ),
    );
  }
}

class _Waveform extends StatefulWidget {
  const _Waveform({required this.active});

  final bool active;

  @override
  State<_Waveform> createState() => _WaveformState();
}

class _WaveformState extends State<_Waveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 680),
  );

  @override
  void didUpdateWidget(covariant _Waveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) {
      _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => CustomPaint(
          painter: _WavePainter(_controller.value, widget.active),
          child: const SizedBox.expand(),
        ),
      );
}

class _WavePainter extends CustomPainter {
  const _WavePainter(this.phase, this.active);

  final double phase;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 27;
    final barWidth = 3.0;
    final gap = 5.0;
    final total = count * barWidth + (count - 1) * gap;
    final start = (size.width - total) / 2;
    final paint = Paint()
      ..color = active ? const Color(0xFF58C7FF) : const Color(0xFF38536C)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barWidth;
    for (var index = 0; index < count; index++) {
      final envelope = math.sin((index + 1) / (count + 1) * math.pi);
      final wave = active
          ? (.25 + .75 * math.sin((index * .68) + phase * math.pi * 2).abs())
          : .16;
      final height = 5 + 29 * envelope * wave;
      final x = start + index * (barWidth + gap) + barWidth / 2;
      canvas.drawLine(
        Offset(x, (size.height - height) / 2),
        Offset(x, (size.height + height) / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.active != active;
}
