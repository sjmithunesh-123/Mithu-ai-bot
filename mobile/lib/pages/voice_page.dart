import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../services/api_service.dart';
import '../widgets/robot_avatar.dart';

class VoicePage extends StatefulWidget {
  const VoicePage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.language,
    required this.onConversationChanged,
    required this.onExit,
  });

  final ApiService api;
  final String conversationId;
  final String language;
  final ValueChanged<String> onConversationChanged;
  final VoidCallback onExit;

  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  RobotState _state = RobotState.idle;
  String _transcript = '';
  String _reply = '';
  String? _error;
  bool _available = false;
  bool _muted = false;
  bool _handlingFinal = false;
  Timer? _resetTimer;

  @override
  void initState() {
    super.initState();
    _initializeTts();
    _tts.setCompletionHandler(_onSpeechComplete);
  }

  @override
  void didUpdateWidget(covariant VoicePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) _initializeTts();
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    _speech.stop();
    _tts.stop();
    super.dispose();
  }

  Future<void> _initializeSpeech() async {
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (mounted && status == 'notListening' && _state == RobotState.listening) {
            setState(() => _state = RobotState.idle);
          }
        },
        onError: (error) {
          if (!mounted || _handlingFinal) return;
          setState(() {
            _error = error.errorMsg;
            _state = RobotState.error;
          });
        },
      );
      if (mounted) setState(() => _available = available);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Speech recognition is unavailable: $error';
          _state = RobotState.error;
        });
      }
    }
  }

  Future<void> _initializeTts() async {
    try {
      await _tts.setLanguage(widget.language == 'ta' ? 'ta-IN' : 'en-US');
      final rate = await ApiService.readPreference('voice_speed', fallback: '.48');
      await _tts.setSpeechRate(double.tryParse(rate) ?? .48);
      final savedVoice = await ApiService.readPreference(ApiService.storageVoiceKey);
      if (savedVoice.isEmpty) return;
      try {
        final voice = jsonDecode(savedVoice) as Map<String, dynamic>;
        final locale = voice['locale'] as String? ?? '';
        final languagePrefix = widget.language == 'ta' ? 'ta' : 'en';
        if (locale.toLowerCase().startsWith(languagePrefix)) {
          await _tts.setVoice({
            'name': voice['name'] as String? ?? '',
            'locale': locale,
          });
        }
      } on FormatException {
        await ApiService.savePreference(ApiService.storageVoiceKey, '');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'Device speech is unavailable: $error';
          _state = RobotState.error;
        });
      }
    }
  }

  void _onSpeechComplete() {
    if (!mounted || _state != RobotState.speaking) return;
    setState(() => _state = RobotState.happy);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _state == RobotState.happy) {
        setState(() => _state = RobotState.idle);
      }
    });
  }

  Future<void> _toggleListening() async {
    if (_state == RobotState.speaking) {
      await _stopSpeaking();
      return;
    }
    if (_state == RobotState.listening) {
      try {
        await _speech.stop();
        if (mounted) setState(() => _state = RobotState.idle);
      } catch (error) {
        if (mounted) _showError('Could not stop speech recognition: $error');
      }
      return;
    }
    try {
      final permission = await Permission.microphone.request();
      if (!mounted) return;
      if (!permission.isGranted) {
        _showError('Microphone permission is required for voice chat.');
        return;
      }
      if (!_available) {
        await _initializeSpeech();
        if (!mounted) return;
        if (!_available) {
          _showError('Speech recognition is unavailable on this device.');
          return;
        }
      }
      _resetTimer?.cancel();
      setState(() {
        _error = null;
        _transcript = '';
        _state = RobotState.listening;
        _handlingFinal = false;
      });
      await _speech.listen(
        localeId: widget.language == 'ta' ? 'ta_IN' : 'en_US',
        listenFor: const Duration(seconds: 35),
        onResult: (result) {
          if (!mounted) return;
          setState(() => _transcript = result.recognizedWords);
          if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
            _sendVoiceTurn(result.recognizedWords.trim());
          }
        },
      );
    } catch (error) {
      if (mounted) _showError('Could not start speech recognition: $error');
    }
  }

  Future<void> _sendVoiceTurn(String transcript) async {
    if (_handlingFinal) return;
    _handlingFinal = true;
    try {
      await _speech.stop();
      if (!mounted) return;
      setState(() {
        _transcript = transcript;
        _state = RobotState.thinking;
      });
      final result = await widget.api.chat(
        message: transcript,
        conversationId: widget.conversationId,
        language: widget.language,
        voice: true,
      );
      if (!mounted) return;
      final response = result['response'] as String? ?? '';
      widget.onConversationChanged(result['conversation_id'] as String? ?? '');
      setState(() {
        _reply = response;
        _state = _muted ? RobotState.happy : RobotState.speaking;
        _error = null;
      });
      if (!_muted) await _tts.speak(response);
      if (_muted) _onSpeechComplete();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _state = RobotState.error;
        });
      }
    } finally {
      _handlingFinal = false;
    }
  }

  Future<void> _stopSpeaking() async {
    try {
      await _tts.stop();
      if (mounted) setState(() => _state = RobotState.idle);
    } catch (error) {
      if (mounted) _showError('Could not stop speech output: $error');
    }
  }

  Future<void> _replay() async {
    if (_reply.isEmpty || _muted) return;
    try {
      setState(() => _state = RobotState.speaking);
      await _tts.speak(_reply);
    } catch (error) {
      _showError('Could not replay the response: $error');
    }
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    if (_muted && _state == RobotState.speaking) await _stopSpeaking();
  }

  Future<void> _exit() async {
    try {
      await _speech.stop();
      await _tts.stop();
    } catch (error) {
      if (mounted) _showError('Could not stop voice services: $error');
    }
    if (!mounted) return;
    setState(() => _state = RobotState.idle);
    widget.onExit();
  }

  void _showError(String message) {
    setState(() {
      _error = message;
      _state = RobotState.error;
    });
  }

  String get _status {
    if (_error != null) return 'Something needs attention';
    switch (_state) {
      case RobotState.listening:
        return "I'm listening…";
      case RobotState.thinking:
        return 'Thinking…';
      case RobotState.speaking:
        return 'Speaking';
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
          if (!didPop) _exit();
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
              style: TextStyle(fontSize: 13, letterSpacing: 1.7, fontWeight: FontWeight.w700),
            ),
            centerTitle: true,
            actions: [
              IconButton(
                tooltip: _muted ? 'Unmute voice' : 'Mute voice',
                onPressed: _toggleMute,
                icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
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
                        constraints: BoxConstraints(minHeight: constraints.maxHeight - 28),
                        child: Column(
                          children: [
                            Container(
                              height: math.min(constraints.maxHeight * .49, 340.0).toDouble(),
                              constraints: const BoxConstraints(minHeight: 220),
                              child: RobotAvatar(state: _state),
                            ),
                            Text(
                              'MITHU',
                              style: TextStyle(
                                color: Colors.white.withOpacity(.92),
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
                                      ? const Color(0xFFFF8994)
                                      : const Color(0xFF8ECFFF),
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(height: 17),
                            SizedBox(
                              height: 40,
                              child: _Waveform(active: _state == RobotState.listening || _state == RobotState.speaking),
                            ),
                            if (_transcript.isNotEmpty) ...[
                              const SizedBox(height: 15),
                              _transcriptCard('YOU SAID', _transcript),
                            ],
                            if (_reply.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _transcriptCard('MITHU', _reply),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFFFF9AA4), height: 1.4),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_reply.isNotEmpty && _state != RobotState.speaking)
                        IconButton.outlined(
                          tooltip: 'Replay response',
                          onPressed: _muted ? null : _replay,
                          icon: const Icon(Icons.replay_rounded),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(54, 54),
                            foregroundColor: const Color(0xFF75D4FF),
                          ),
                        ),
                      if (_reply.isNotEmpty && _state != RobotState.speaking)
                        const SizedBox(width: 14),
                      if (_state == RobotState.speaking)
                        IconButton.outlined(
                          tooltip: 'Stop speaking',
                          onPressed: _stopSpeaking,
                          icon: const Icon(Icons.stop_rounded),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(54, 54),
                            foregroundColor: const Color(0xFFFF8994),
                          ),
                        ),
                      if (_state == RobotState.speaking) const SizedBox(width: 24),
                      GestureDetector(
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
                                color: const Color(0xFF27A6FF).withOpacity(
                                  _state == RobotState.listening ? .38 : .16,
                                ),
                                blurRadius: 24,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                          child: Icon(
                            _state == RobotState.listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                            size: 34,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _transcriptCard(String title, String value) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF101C31),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(.07)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFF75D4FF),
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
