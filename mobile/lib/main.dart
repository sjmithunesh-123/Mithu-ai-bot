import 'package:flutter/material.dart';

import 'pages/chat_page.dart';
import 'pages/images_page.dart';
import 'pages/settings_page.dart';
import 'pages/voice_page.dart';
import 'services/api_service.dart';

const _navy = Color(0xFF07101F);
const _panel = Color(0xFF101C31);
const _blue = Color(0xFF45B5FF);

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
  final Set<int> _visitedTabs = {0};

  Future<void> _load() async {
    _api = await ApiService.load();
    _language = await ApiService.readPreference(
      ApiService.storageLanguageKey,
      fallback: 'en',
    );
    if (!mounted) return;
    setState(() {});
  }

  void _updateConnection(ApiService api) {
    _api?.close();
    setState(() => _api = api);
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
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: _navy,
          colorScheme: const ColorScheme.dark(
            primary: _blue,
            secondary: Color(0xFF75D4FF),
            surface: _panel,
            error: Color(0xFFFF7885),
          ),
          useMaterial3: true,
          fontFamily: 'Roboto',
          appBarTheme: const AppBarTheme(
            backgroundColor: _navy,
            surfaceTintColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          cardTheme: CardThemeData(
            color: _panel,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: Colors.white.withOpacity(.07)),
            ),
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white.withOpacity(.045),
            hintStyle: TextStyle(color: Colors.white.withOpacity(.42)),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: Colors.white.withOpacity(.08)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: Colors.white.withOpacity(.08)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: _blue, width: 1.2),
            ),
          ),
        ),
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
                    child: Text('Secure settings could not be opened: ${snapshot.error}'),
                  ),
                ),
              );
            }
            final api = _api!;
            return Scaffold(
              body: IndexedStack(
                index: _tab,
                children: [
                  _visitedTabs.contains(0)
                      ? ChatPage(
                          api: api,
                          conversationId: _conversationId,
                          revision: _conversationRevision,
                          language: _language,
                          onConversationChanged: _updateConversation,
                          onNewConversation: _newConversation,
                          onOpenSettings: () => _selectTab(3),
                          onOpenVoice: () => _selectTab(1),
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(1)
                      ? VoicePage(
                          api: api,
                          conversationId: _conversationId,
                          language: _language,
                          onConversationChanged: _updateConversation,
                          onExit: () => _selectTab(0),
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(2)
                      ? ImagesPage(
                          api: api,
                          conversationId: _conversationId,
                          language: _language,
                          historyRevision: _imageHistoryRevision,
                          onConversationChanged: _updateConversation,
                        )
                      : const SizedBox.shrink(),
                  _visitedTabs.contains(3)
                      ? SettingsPage(
                          api: api,
                          language: _language,
                          onConnectionChanged: _updateConnection,
                          onLanguageChanged: _updateLanguage,
                          onHistoryCleared: _historyCleared,
                        )
                      : const SizedBox.shrink(),
                ],
              ),
              bottomNavigationBar: _tab == 1
                  ? null
                  : NavigationBar(
                      selectedIndex: _tab,
                      onDestinationSelected: _selectTab,
                      backgroundColor: const Color(0xFF0B1527),
                      indicatorColor: _blue.withOpacity(.16),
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
