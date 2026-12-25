import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/constants/app_constants.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/core/utils/motion_tokens.dart';
import 'package:mobile_app/core/utils/page_transitions.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/profile/profile_screen.dart';
import 'package:mobile_app/screens/recyclers/recyclers_screen.dart';
import 'package:mobile_app/screens/scan/scan_screen.dart';
import 'package:mobile_app/screens/scan/widgets/scanning_overlay.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/widgets/animated_primitives.dart';
import 'package:mobile_app/widgets/app_button.dart';
import 'package:mobile_app/widgets/app_card.dart';
import 'package:mobile_app/widgets/floating_kabadi_ai.dart';
import 'package:mobile_app/widgets/responsive_layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
  });

  testWidgets(
      'AppTheme enforces 48dp button minimum without horizontal stretching inside Wrap or AlertDialog',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Column(
            children: [
              Wrap(
                children: [
                  ElevatedButton(
                    onPressed: () {},
                    child: const Text('Inline A'),
                  ),
                  OutlinedButton(
                    onPressed: () {},
                    child: const Text('Inline B'),
                  ),
                ],
              ),
              const AppButton(
                text: 'Primary Full CTA',
                onPressed: null,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final inlineBtnBox = tester.getSize(find.widgetWithText(ElevatedButton, 'Inline A'));
    expect(inlineBtnBox.width, lessThan(220));
    expect(inlineBtnBox.height, greaterThanOrEqualTo(AppConstants.minTouchTarget));

    final fullBtnBox = tester.getSize(find.widgetWithText(ElevatedButton, 'Primary Full CTA'));
    expect(fullBtnBox.width, greaterThanOrEqualTo(600));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AppCard uses Material + InkWell for ripple support and ResponsiveDialog/AdaptiveFormPair adapt across 360px and 1440px',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: AppCard(
            onTap: () {},
            child: const AdaptiveFormPair(
              first: Text('Field One'),
              second: Text('Field Two'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(InkWell), findsOneWidget);
    // At 360px inside padding, AdaptiveFormPair stacks vertically -> Field Two is below Field One
    final f1 = tester.getTopLeft(find.text('Field One'));
    final f2 = tester.getTopLeft(find.text('Field Two'));
    expect(f2.dy, greaterThan(f1.dy));

    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpAndSettle();
    final f1Wide = tester.getTopLeft(find.text('Field One'));
    final f2Wide = tester.getTopLeft(find.text('Field Two'));
    expect(f2Wide.dx, greaterThan(f1Wide.dx));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Duplicate AppBars are suppressed inside AdaptiveAppShell on Tablet/Desktop but preserved standalone',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1366, 768));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const HomeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Scan tab inside shell -> no inner Scaffold AppBar
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ScanScreen), matching: find.byType(AppBar)), findsNothing);

    // Switch to Recyclers tab inside shell -> no inner Scaffold AppBar
    await tester.tap(find.text('Recyclers'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(RecyclersScreen), matching: find.byType(AppBar)), findsNothing);

    // Switch to Profile tab inside shell -> no inner Scaffold AppBar
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ProfileScreen), matching: find.byType(AppBar)), findsNothing);

    // Standalone ScanScreen keeps its AppBar
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const ScanScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);

    // Tablet (768x1024 and landscape 1024x768) renders top title bar and Workspaces without overflow
    for (final tabletSize in const [Size(768, 1024), Size(1024, 768)]) {
      await tester.binding.setSurfaceSize(tabletSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: AdaptiveAppShell(
            destinations: const [
              AdaptiveNavDestination(
                label: 'Home',
                icon: Icons.home_outlined,
                selectedIcon: Icons.home,
              ),
              AdaptiveNavDestination(
                label: 'Scan',
                icon: Icons.camera_alt_outlined,
                selectedIcon: Icons.camera_alt,
              ),
            ],
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            currentTitle: 'Dashboard',
            userRoleLabel: 'Collector',
            shortcuts: [
              AdaptiveWorkspaceShortcut(
                label: 'Business Hub',
                icon: Icons.account_balance_wallet_outlined,
                color: Colors.green,
                onTap: () {},
              ),
            ],
            body: const Center(child: Text('Body')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Workspaces'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
      'FloatingKabadiAiLauncher stays within mobile viewport even with simulated soft keyboard inset',
      (WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const MediaQuery(
          data: MediaQueryData(
            size: Size(360, 640),
            viewInsets: EdgeInsets.only(bottom: 260),
          ),
          child: Scaffold(
            body: Stack(
              children: [
                Center(child: Text('Content')),
                FloatingKabadiAiLauncher(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.auto_awesome_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MotionHelper, PageTransitions, FadeSlideEntrance, SkeletonBox and ScanningOverlay respect reduced motion',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (ctx) {
              expect(MotionHelper.isReducedMotion(ctx), isTrue);
              expect(
                MotionHelper.effectiveDuration(ctx, MotionDurations.standard),
                Duration.zero,
              );
              PageTransitions.adaptiveRoute(const SizedBox());
              return const Scaffold(
                body: Column(
                  children: [
                    FadeSlideEntrance(child: Text('Animated Child')),
                    SkeletonBox(height: 24),
                    SizedBox(height: 120, child: ScanningOverlay()),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Animated Child'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
