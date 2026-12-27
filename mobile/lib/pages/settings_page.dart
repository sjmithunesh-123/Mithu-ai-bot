import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/api_service.dart';
import '../services/voice_assistant_platform.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.api,
    required this.language,
    required this.onConnectionChanged,
    required this.onLanguageChanged,
    required this.onHistoryCleared,
    this.themeMode = ThemeMode.dark,
    this.onThemeModeChanged,
    this.onOpenNavigation,
  });

  final ApiService api;
  final String language;
  final ValueChanged<ApiService> onConnectionChanged;
  final ValueChanged<String> onLanguageChanged;
  final VoidCallback onHistoryCleared;
  final ThemeMode themeMode;
  final Future<void> Function(ThemeMode)? onThemeModeChanged;
  final VoidCallback? onOpenNavigation;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _tts = sharedDeviceTts;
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
    _language = widget.language;
    _loadPreferences();
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api) _loadPreferences();
    if (oldWidget.language != widget.language) _language = widget.language;
  }

  Future<void> _loadPreferences() async {
    try {
      final rate =
          await ApiService.readPreference('voice_speed', fallback: '.48');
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
          .map((voice) =>
              voice.map((key, value) => MapEntry(key.toString(), value)))
          .toList();
      _connected = false;
    } catch (error) {
      if (mounted) _showMessage('Local preferences could not be loaded: $error',
          isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _testConnection() async {
    setState(() => _saving = true);
    try {
      final health = await widget.api.testConnection();
      if (health['status'] != 'ok' || health['guest_access'] != true) {
        throw const ApiException('The backend did not confirm guest access.');
      }
      widget.onConnectionChanged(widget.api);
      if (!mounted) return;
      setState(() => _connected = true);
      _showMessage('Guest backend connection verified.');
    } catch (error) {
      if (mounted) {
        setState(() => _connected = false);
        _showMessage(error.toString(), isError: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _configureBackend() async {
    final controller = TextEditingController(text: widget.api.baseUrl);
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Backend URL'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://api.example.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null) return;
    try {
      await widget.api.configureBaseUrl(url);
      if (mounted) {
        setState(() => _connected = false);
        _showMessage('Backend URL saved on this device.');
      }
    } catch (error) {
      if (mounted) _showMessage(error.toString(), isError: true);
    }
  }

  Future<void> _setLanguage(String? value) async {
    if (value == null) return;
    setState(() => _language = value);
    widget.onLanguageChanged(value);
    try {
      await ApiService.savePreference(ApiService.storageLanguageKey, value);
      _showMessage('Language saved on this device.');
    } catch (error) {
      _showMessage('Language preference could not be saved: $error',
          isError: true);
    }
  }

  Future<void> _setVoice(String? value) async {
    if (value == null) return;
    final pieces = value.split('|');
    if (pieces.length != 2) return;
    final voice = {'name': pieces[0], 'locale': pieces[1]};
    try {
      await _tts.setVoice(voice);
      await ApiService.savePreference(
        ApiService.storageVoiceKey,
        jsonEncode(voice),
      );
      if (mounted) setState(() => _selectedVoice = value);
      _showMessage('Voice preference saved on this device.');
    } catch (error) {
      _showMessage('Voice preference could not be saved: $error',
          isError: true);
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

  Future<void> _setThemeMode(ThemeMode? mode) async {
    if (mode == null || widget.onThemeModeChanged == null) return;
    try {
      await widget.onThemeModeChanged!(mode);
      _showMessage('Appearance preference saved on this device.');
    } catch (error) {
      _showMessage('Appearance preference could not be saved: $error',
          isError: true);
    }
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all local history?'),
        content: const Text(
          'This removes conversations and generated images stored on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.clearHistory();
      widget.onHistoryCleared();
      if (mounted) _showMessage('Local conversation and image history cleared.');
    } catch (error) {
      if (mounted) _showMessage('History could not be cleared: $error',
          isError: true);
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
          leading: widget.onOpenNavigation == null
              ? null
              : IconButton(
                  tooltip: 'Open navigation',
                  onPressed: widget.onOpenNavigation,
                  icon: const Icon(Icons.menu_rounded),
                ),
          title: const Text(
            'Settings',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _guestCard(),
                  const SizedBox(height: 16),
                  _appearanceCard(),
                  const SizedBox(height: 16),
                  _connectionCard(),
                  const SizedBox(height: 16),
                  _voiceCard(),
                  const SizedBox(height: 16),
                  _historyCard(),
                  const SizedBox(height: 16),
                  _aboutCard(),
                ],
              ),
      );

  Widget _guestCard() => Card(
        child: ListTile(
          leading: Icon(
            Icons.person_outline_rounded,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: const Text('Guest mode'),
          subtitle: const Text(
            'No sign-in required. Your history remains on this device.',
          ),
        ),
      );

  Widget _appearanceCard() {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.palette_outlined, color: colors.primary),
                const SizedBox(width: 10),
                const Text(
                  'Appearance',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Choose dark mode, light mode, or follow your device.',
              style: TextStyle(
                color: colors.onSurface.withValues(alpha: .64),
                height: 1.4,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ThemeMode>(
              value: widget.themeMode,
              decoration: const InputDecoration(labelText: 'Theme'),
              items: const [
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                DropdownMenuItem(
                  value: ThemeMode.system,
                  child: Text('Use device setting'),
                ),
              ],
              onChanged:
                  widget.onThemeModeChanged == null ? null : _setThemeMode,
            ),
          ],
        ),
      ),
    );
  }

  Widget _connectionCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cloud_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'AI backend',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Icon(
                    _connected ? Icons.check_circle_rounded : Icons.cloud_off_rounded,
                    color: _connected
                        ? const Color(0xFF72D6B2)
                        : Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: .38),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                widget.api.baseUrl.isEmpty
                    ? 'No backend URL is configured.'
                    : widget.api.baseUrl,
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: .75),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Provider keys stay on the backend. A production HTTPS backend is required for AI features.',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: .55),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _configureBackend,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Configure URL'),
                  ),
                  FilledButton.icon(
                    onPressed: _saving ? null : _testConnection,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.link_rounded),
                    label: Text(_saving ? 'Testing…' : 'Test connection'),
                  ),
                ],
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
            Row(
              children: [
                Icon(
                  Icons.record_voice_over_rounded,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 10),
                const Text(
                  'Voice and language',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 15),
            DropdownButtonFormField<String>(
              value: _language,
              decoration:
                  const InputDecoration(labelText: 'Assistant language'),
              items: const [
                DropdownMenuItem(value: 'en', child: Text('English')),
                DropdownMenuItem(value: 'ta', child: Text('Tamil')),
              ],
              onChanged: _setLanguage,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: selectedExists ? _selectedVoice : null,
              decoration:
                  const InputDecoration(labelText: 'Device speech voice'),
              hint: Text(
                voices.isEmpty ? 'No matching system voices' : 'System default',
              ),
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
                Text(
                  '${(_speechRate * 100).round()}%',
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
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
                  Text(
                    'Local data',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Clear conversations and generated images stored on this device.',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: .62),
                  height: 1.45,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _clearHistory,
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Clear local history'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFF9AA4),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _aboutCard() => Card(
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'MITHU AI BOT',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text('Mobile guest app · Version 1.0.0'),
              const SizedBox(height: 4),
              Text(
                'AI and image-provider usage may have quotas or incur charges according to the backend provider account.',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: .6),
                  height: 1.45,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      );
}
