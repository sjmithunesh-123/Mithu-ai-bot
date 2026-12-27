import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mithu_ai_bot/pages/profile_page.dart';
import 'package:mithu_ai_bot/widgets/app_navigation_drawer.dart';

void main() {
  testWidgets('navigation drawer routes image generation and AI vision',
      (tester) async {
    final scaffoldKey = GlobalKey<ScaffoldState>();
    var imageOpens = 0;
    var visionOpens = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          key: scaffoldKey,
          drawer: AppNavigationDrawer(
            selectedTab: 0,
            onClose: () => scaffoldKey.currentState?.closeDrawer(),
            onNewChat: () {},
            onHistory: () {},
            onSelectTab: (_) {},
            onOpenImages: () => imageOpens++,
            onOpenVision: () => visionOpens++,
            onAbout: () {},
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );

    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI Vision'));
    await tester.pumpAndSettle();
    expect(visionOpens, 1);
    expect(imageOpens, 0);

    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI Image Generation'));
    await tester.pumpAndSettle();
    expect(imageOpens, 1);
  });

  testWidgets('profile explains local guest mode',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ProfilePage(
          onOpenNavigation: () {},
          onOpenSettings: () {},
        ),
      ),
    );

    expect(find.text('Using MITHU AI BOT as a guest'), findsOneWidget);
    expect(find.textContaining('stored only on this device'), findsOneWidget);
  });
}
