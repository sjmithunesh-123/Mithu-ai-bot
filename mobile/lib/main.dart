import 'package:flutter/material.dart';

import 'pages/chat_page.dart';
import 'pages/images_page.dart';
import 'pages/profile_page.dart';
import 'pages/settings_page.dart';
import 'pages/voice_page.dart';
import 'services/api_service.dart';
import 'theme/mithu_theme.dart';
import 'widgets/app_navigation_drawer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MithuApp());
}

class MithuApp extends StatefulWidget {
  const MithuApp({super.key});

  @override
  State<MithuApp> createState() => _MithuAppState();
}

class _MithuAppState extends State<MithuApp> {
  late final Future<void> _ready = _load();
  ApiService? _api;
  String _conversationId = '';
  String _language = 'en';
  int _tab = 0;
  int _conversationRevision = 0;
  int _imageHistoryRevision = 0;
  int _imageModeRequest = 0;
  int _historyRequest = 0;
  String _requestedImageMode = 'generate';
  ThemeMode _themeMode = ThemeMode.dark;
  final Set<int> _visitedTabs = {0};
  final _shellKey = GlobalKey<ScaffoldState>();

  Future<void> _load() async {
    _api = await ApiService.load();
    _language = await ApiService.readPreference(
      ApiService.storageLanguageKey,
      fallback: 'en',
    );
    final storedTheme =
        await ApiService.readPreference('theme_mode', fallback: 'dark');
    _themeMode = switch (storedTheme) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    await _api!.store.conversations();
    await _api!.store.images();
    if (mounted) setState(() {});
  }

  void _updateConnection(ApiService api) {
    if (!identical(_api, api)) _api?.close();
    setState(() => _api = api);
  }

  @override
  void dispose() {
    _api?.close();
    super.dispose();
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    final previous = _themeMode;
    setState(() => _themeMode = mode);
    try {
      await ApiService.savePreference('theme_mode', mode.name);
    } catch (_) {
      if (mounted) setState(() => _themeMode = previous);
      rethrow;
    }
  }

  void _openHistory() {
    setState(() {
      _tab = 0;
      _visitedTabs.add(0);
      _historyRequest++;
    });
  }

  void _openImageMode(String mode) {
    setState(() {
      _requestedImageMode = mode;
      _imageModeRequest++;
      _tab = 2;
      _visitedTabs.add(2);
    });
  }

  void _showAbout() {
    showAboutDialog(
      context: context,
      applicationName: 'MITHU AI BOT',
      applicationVersion: '1.0.0',
      applicationIcon: const Icon(Icons.auto_awesome_rounded),
      children: const [
        Text(
          'Your conversations and generated image history stay on this device. AI features use the configured MITHU backend.',
        ),
      ],
    );
  }

  void _updateConversation(String id) {
    setState(() {
      _conversationId = id;
      _conversationRevision++;
    });
  }

  void _newConversation() {
    setState(() {
      _conversationId = '';
      _conversationRevision++;
      _tab = 0;
      _visitedTabs.add(0);
    });
  }

  void _historyCleared() {
    setState(() {
      _conversationId = '';
      _conversationRevision++;
      _imageHistoryRevision++;
      _tab = 0;
    });
  }

  void _updateLanguage(String language) {
    setState(() {
      _language = language;
      _conversationRevision++;
    });
  }

  void _selectTab(int index) {
    setState(() {
      _tab = index;
      _visitedTabs.add(index);
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'MITHU AI BOT',
        debugShowCheckedModeBanner: false,
        theme: MithuTheme.light,
        darkTheme: MithuTheme.dark,
        themeMode: _themeMode,
        home: FutureBuilder<void>(
          future: _ready,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Local settings or history could not be opened: ${snapshot.error}',
                    ),
                  ),
                ),
              );
            }
            final api = _api!;
            return Scaffold(
              key: _shellKey,
              drawer: AppNavigationDrawer(
                selectedTab: _tab,
                onClose: () => _shellKey.currentState?.closeDrawer(),
                onNewChat: _newConversation,
                onHistory: _openHistory,
                onSelectTab: _selectTab,
                onOpenImages: () => _openImageMode('generate'),
                onOpenVision: () => _openImageMode('vision'),
                onAbout: _showAbout,
              ),
              body: IndexedStack(
                index: _tab,
                children: [
                  _visitedTabs.contains(0)
                      ? ChatPage(
                          api: api,
                          conversationId: _conversationId,
                          revision: _conversationRevision,
                          language: _language,
                          userName: 'there',
                          onConversationChanged: _updateConversation,
                          onNewConversation: _newConversation,
                          onOpenSettings: () => _selectTab(3),
                          onOpenVoice: () => _selectTab(1),
                          onOpenNavigation: () =>
                              _shellKey.currentState?.openDrawer(),
                          onOpenImages: () => _openImageMode('generate'),
                          historyRequest: _historyRequest,
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(1)
                      ? VoicePage(
                          api: api,
                          conversationId: _conversationId,
                          language: _language,
                          onConversationChanged: _updateConversation,
                          onExit: () => _selectTab(0),
                          onOpenNavigation: () =>
                              _shellKey.currentState?.openDrawer(),
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(2)
                      ? ImagesPage(
                          api: api,
                          conversationId: _conversationId,
                          language: _language,
                          historyRevision: _imageHistoryRevision,
                          onConversationChanged: _updateConversation,
                          onOpenNavigation: () =>
                              _shellKey.currentState?.openDrawer(),
                          requestedMode: _requestedImageMode,
                          modeRequest: _imageModeRequest,
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(3)
                      ? SettingsPage(
                          api: api,
                          language: _language,
                          onConnectionChanged: _updateConnection,
                          onLanguageChanged: _updateLanguage,
                          onHistoryCleared: _historyCleared,
                          onOpenNavigation: () =>
                              _shellKey.currentState?.openDrawer(),
                          themeMode: _themeMode,
                          onThemeModeChanged: _setThemeMode,
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(4)
                      ? ProfilePage(
                          onOpenNavigation: () =>
                              _shellKey.currentState?.openDrawer(),
                          onOpenSettings: () => _selectTab(3),
                        )
                      : const SizedBox.shrink(),
                ],
              ),
              bottomNavigationBar: _tab == 1 || _tab == 4
                  ? null
                  : NavigationBar(
                      selectedIndex: _tab,
                      onDestinationSelected: _selectTab,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.chat_bubble_outline_rounded),
                          selectedIcon: Icon(Icons.chat_bubble_rounded),
                          label: 'Chat',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.graphic_eq_rounded),
                          label: 'Voice',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.auto_awesome_rounded),
                          label: 'Images',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.tune_rounded),
                          label: 'Settings',
                        ),
                      ],
                    ),
            );
          },
        ),
      );
}
