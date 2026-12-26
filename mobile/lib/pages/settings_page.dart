import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../services/api_service.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.api,
    required this.language,
    required this.onConnectionChanged,
    required this.onLanguageChanged,
    required this.onHistoryCleared,
  });

  final ApiService api;
  final String language;
  final ValueChanged<ApiService> onConnectionChanged;
  final ValueChanged<String> onLanguageChanged;
  final VoidCallback onHistoryCleared;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _tts = FlutterTts();
  List<Map<String, dynamic>> _voices = [];
  String _language = 'en';
  String _selectedVoice = '';
  double _speechRate = .48;
  bool _saving = false;
  bool _loading = true;
  bool _connected = false;

  @override
  void initState() {
    super.initState();
    _url.text = widget.api.baseUrl;
    _token.text = widget.api.token;
    _language = widget.language;
    _loadPreferences();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) {
      _url.text = widget.api.baseUrl;
      _token.text = widget.api.token;
    }
    if (oldWidget.language != widget.language) {
      _language = widget.language;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    try {
      final rate = await ApiService.readPreference('voice_speed', fallback: '.48');
      final voice = await ApiService.readPreference(ApiService.storageVoiceKey);
      if (voice.isNotEmpty) {
        final parsed = jsonDecode(voice) as Map<String, dynamic>;
        _selectedVoice =
            '${parsed['name'] as String? ?? ''}|${parsed['locale'] as String? ?? ''}';
      }
      _speechRate = double.tryParse(rate) ?? .48;
      final available = await _tts.getVoices;
      _voices = (available as List<dynamic>? ?? const [])
          .whereType<Map<dynamic, dynamic>>()
          .map((voice) => voice.map((key, value) => MapEntry(key.toString(), value)))
          .toList();
      if (widget.api.isConfigured) {
        final settings = await widget.api.settings();
        _language = settings['language'] as String? ?? _language;
        _connected = true;
        await ApiService.savePreference(ApiService.storageLanguageKey, _language);
        widget.onLanguageChanged(_language);
      }
    } catch (error) {
      if (mounted && widget.api.isConfigured) {
        _showMessage('Backend settings could not be loaded: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveConnection() async {
    setState(() => _saving = true);
    try {
      await ApiService.saveConnection(_url.text, _token.text);
      final api = await ApiService.load();
      widget.onConnectionChanged(api);
      final settings = await api.settings();
      final language = settings['language'] as String? ?? _language;
      await ApiService.savePreference(ApiService.storageLanguageKey, language);
      if (!mounted) return;
      setState(() {
        _connected = true;
        _language = language;
      });
      widget.onLanguageChanged(language);
      _showMessage('Secure backend connection verified.');
    } catch (error) {
      if (mounted) {
        setState(() => _connected = false);
        _showMessage(error.toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setLanguage(String? value) async {
    if (value == null) return;
    setState(() => _language = value);
    widget.onLanguageChanged(value);
    try {
      await ApiService.savePreference(ApiService.storageLanguageKey, value);
    } catch (error) {
      _showMessage('Language preference could not be saved: $error', isError: true);
      return;
    }
    if (_connected) {
      try {
        await widget.api.saveSettings(value);
      } catch (error) {
        _showMessage('Saved on this device, but the server preference failed: $error', isError: true);
        return;
      }
    }
    _showMessage(_connected ? 'Language preference saved.' : 'Language saved on this device.');
  }

  Future<void> _setVoice(String? value) async {
    if (value == null) return;
    final pieces = value.split('|');
    if (pieces.length != 2) return;
    final voice = {'name': pieces[0], 'locale': pieces[1]};
    try {
      await _tts.setVoice(voice);
      await ApiService.savePreference(ApiService.storageVoiceKey, jsonEncode(voice));
      if (mounted) setState(() => _selectedVoice = value);
      _showMessage('Device voice saved.');
    } catch (error) {
      _showMessage('Device voice could not be saved: $error', isError: true);
    }
  }

  Future<void> _setSpeechRate(double rate) async {
    setState(() => _speechRate = rate);
    try {
      await _tts.setSpeechRate(rate);
      await ApiService.savePreference('voice_speed', rate.toStringAsFixed(2));
    } catch (error) {
      _showMessage('Speech speed could not be saved: $error', isError: true);
    }
  }

  Future<void> _clearHistory() async {
    if (!_connected) {
      _showMessage('Connect to the backend before clearing history.', isError: true);
      return;
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all history?'),
        content: const Text('This removes every conversation and generated-image history on this backend. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF8B3040)),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await widget.api.clearHistory();
      widget.onHistoryCleared();
      _showMessage('Conversation and image history cleared.');
    } catch (error) {
      _showMessage(error.toString(), isError: true);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFF7A2736) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _connectionCard(),
                  const SizedBox(height: 16),
                  _voiceCard(),
                  const SizedBox(height: 16),
                  _historyCard(),
                  const SizedBox(height: 16),
                  _aboutCard(),
                  const SizedBox(height: 16),
                  Text(
                    'Provider API keys stay on the Python backend. This app stores only the backend URL and access token in Android secure storage.',
                    style: TextStyle(color: Colors.white.withOpacity(.55), height: 1.45, fontSize: 12),
                  ),
                ],
              ),
      );

  Widget _connectionCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.security_rounded, color: Color(0xFF75D4FF)),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('Backend connection', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  ),
                  Icon(
                    _connected ? Icons.check_circle_rounded : Icons.cloud_off_rounded,
                    color: _connected ? const Color(0xFF72D6B2) : Colors.white38,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Backend URL',
                  hintText: 'https://your-server.example.com',
                ),
              ),
              const SizedBox(height: 11),
              TextField(
                controller: _token,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Backend access token',
                  hintText: 'Configured on the Python server',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Use HTTPS outside local development. Never enter Gemini, OpenAI, or image-provider keys here.',
                style: TextStyle(color: Colors.white.withOpacity(.55), fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _saveConnection,
                  icon: _saving
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.link_rounded),
                  label: Text(_saving ? 'Connecting…' : 'Save and test connection'),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _voiceCard() {
    final localePrefix = _language == 'ta' ? 'ta' : 'en';
    final voices = _voices.where((voice) {
      final locale = voice['locale']?.toString().toLowerCase() ?? '';
      return locale.startsWith(localePrefix);
    }).toList();
    final selectedExists = voices.any(
      (voice) => '${voice['name']}|${voice['locale']}' == _selectedVoice,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.record_voice_over_rounded, color: Color(0xFF75D4FF)),
                SizedBox(width: 10),
                Text('Voice and language', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              value: _language,
              decoration: const InputDecoration(labelText: 'Assistant language'),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ta', child: Text('Tamil')),
              ],
              onChanged: _setLanguage,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: selectedExists ? _selectedVoice : null,
              decoration: const InputDecoration(labelText: 'Device speech voice'),
              hint: Text(voices.isEmpty ? 'No matching system voices' : 'System default'),
              items: voices
                  .map(
                    (voice) => DropdownMenuItem(
                      value: '${voice['name']}|${voice['locale']}',
                      child: Text(
                        '${voice['name']} (${voice['locale']})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: voices.isEmpty ? null : _setVoice,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                const Expanded(child: Text('Speech speed')),
                Text('${(_speechRate * 100).round()}%', style: const TextStyle(color: Color(0xFF9CCFF1))),
              ],
            ),
            Slider(
              value: _speechRate.clamp(.25, 1.0).toDouble(),
              min: .25,
              max: 1.0,
              divisions: 15,
              onChanged: _setSpeechRate,
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.delete_sweep_outlined, color: Color(0xFFFF9AA4)),
                  SizedBox(width: 10),
                  Text('Data and memory', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Conversation and image history are stored on your configured Python backend and shared with the desktop when both use the same data folder.',
                style: TextStyle(color: Colors.white.withOpacity(.62), height: 1.45, fontSize: 12),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Clear all conversation and image history'),
                style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFF9AA4)),
              ),
            ],
          ),
        ),
      );

  Widget _aboutCard() => const Card(
        child: Padding(
          padding: EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('MITHU AI BOT', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              SizedBox(height: 6),
              Text('Mobile companion · Version 1.0.0'),
              SizedBox(height: 4),
              Text(
                'AI responses and image generation use the providers configured by the backend. Provider usage may incur separate charges.',
                style: TextStyle(color: Colors.white60, height: 1.45, fontSize: 12),
              ),
            ],
          ),
        ),
      );
}
