import 'package:flutter/material.dart';

class AppNavigationDrawer extends StatelessWidget {
  const AppNavigationDrawer({
    super.key,
    required this.selectedTab,
    required this.onClose,
    required this.onNewChat,
    required this.onHistory,
    required this.onSelectTab,
    required this.onOpenImages,
    required this.onOpenVision,
    required this.onAbout,
  });

  final int selectedTab;
  final VoidCallback onClose;
  final VoidCallback onNewChat;
  final VoidCallback onHistory;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onOpenImages;
  final VoidCallback onOpenVision;
  final VoidCallback onAbout;

  void _run(VoidCallback action) {
    onClose();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Drawer(
      width: 320,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: colors.primary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'MITHU AI BOT',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: .4,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close navigation',
                    onPressed: onClose,
                    icon: const Icon(Icons.menu_open_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                onPressed: () => _run(onNewChat),
                icon: const Icon(Icons.add_rounded),
                label: const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('New chat'),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  alignment: Alignment.centerLeft,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: OutlinedButton.icon(
                onPressed: () => _run(onHistory),
                icon: const Icon(Icons.search_rounded),
                label: const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Search conversations'),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  alignment: Alignment.centerLeft,
                  foregroundColor: colors.onSurface,
                  side: BorderSide(color: colors.outline.withValues(alpha: .65)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
              child: Text(
                'TOOLS',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurface.withValues(alpha: .55),
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _DestinationTile(
                    icon: Icons.chat_bubble_outline_rounded,
                    label: 'Chat',
                    selected: selectedTab == 0,
                    onTap: () => _run(() => onSelectTab(0)),
                  ),
                  _DestinationTile(
                    icon: Icons.image_outlined,
                    label: 'AI Image Generation',
                    selected: selectedTab == 2,
                    onTap: () => _run(onOpenImages),
                  ),
                  _DestinationTile(
                    icon: Icons.visibility_outlined,
                    label: 'AI Vision',
                    selected: false,
                    onTap: () => _run(onOpenVision),
                  ),
                  _DestinationTile(
                    icon: Icons.graphic_eq_rounded,
                    label: 'Jarvis Voice Assistant',
                    selected: selectedTab == 1,
                    onTap: () => _run(() => onSelectTab(1)),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Divider(height: 1),
                  ),
                  _DestinationTile(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    selected: selectedTab == 3,
                    onTap: () => _run(() => onSelectTab(3)),
                  ),
                  _DestinationTile(
                    icon: Icons.person_outline_rounded,
                    label: 'Guest profile',
                    selected: selectedTab == 4,
                    onTap: () => _run(() => onSelectTab(4)),
                  ),
                  _DestinationTile(
                    icon: Icons.info_outline_rounded,
                    label: 'About MITHU AI',
                    onTap: () => _run(onAbout),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: colors.primary.withValues(alpha: .18),
                    child: Icon(
                      Icons.person_rounded,
                      color: colors.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Guest mode',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'History stays on this device',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colors.onSurface.withValues(alpha: .6),
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        leading: Icon(icon, size: 21),
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
        selected: selected,
        selectedColor: colors.primary,
        selectedTileColor: colors.primary.withValues(alpha: .12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 13),
        minLeadingWidth: 22,
        onTap: onTap,
      ),
    );
  }
}
