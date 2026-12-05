import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/core/constants/app_strings.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/main.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/onboarding/onboarding_screen.dart';

void main() {
  testWidgets('KabadiSetu app boots and displays splash screen brand name',
      (WidgetTester tester) async {
    await tester.pumpWidget(const KabadiSetuApp());

    expect(find.text(AppStrings.appName), findsOneWidget);
    expect(find.text(AppStrings.splashTagline), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 3000));
    await tester.pump(const Duration(milliseconds: 500));
  });

  group('Onboarding Screen Responsive & Zero Overflow Tests', () {
    final testViewports = <String, Size>{
      'Small Phone (320x568)': const Size(320, 568),
      'Standard Android (360x640)': const Size(360, 640),
      'Modern Phone (390x844)': const Size(390, 844),
      'Large Phone (430x932)': const Size(430, 932),
      'Tablet (768x1024)': const Size(768, 1024),
      'Chrome Desktop / Laptop (1024x600)': const Size(1024, 600),
      'Chrome Window Resize (800x550)': const Size(800, 550),
      'Chrome Compact Split View (600x500)': const Size(600, 500),
    };

    for (final entry in testViewports.entries) {
      testWidgets('No overflow on ${entry.key}', (WidgetTester tester) async {
        tester.view.physicalSize = entry.value;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        FlutterErrorDetails? capturedError;
        final originalOnError = FlutterError.onError;
        FlutterError.onError = (details) {
          capturedError = details;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const OnboardingScreen(),
          ),
        );
        await tester.pumpAndSettle();

        FlutterError.onError = originalOnError;

        expect(capturedError, isNull,
            reason: 'Layout overflow detected on ${entry.key}: ${capturedError?.exceptionAsString()}');

        expect(find.text(AppStrings.onboarding1Title), findsOneWidget);
        expect(find.text(AppStrings.next), findsOneWidget);

        // Tap Next -> Slide 2
        await tester.tap(find.text(AppStrings.next));
        await tester.pumpAndSettle();
        expect(capturedError, isNull,
            reason: 'Layout overflow on Slide 2 for ${entry.key}');
        expect(find.text(AppStrings.onboarding2Title), findsOneWidget);

        // Tap Next -> Slide 3
        await tester.tap(find.text(AppStrings.next));
        await tester.pumpAndSettle();
        expect(capturedError, isNull,
            reason: 'Layout overflow on Slide 3 for ${entry.key}');
        expect(find.text(AppStrings.onboarding3Title), findsOneWidget);
        expect(find.text(AppStrings.getStarted), findsOneWidget);
      });
    }
  });

  group('Phase 2B: Home Dashboard UI Tests', () {
    testWidgets('Dashboard renders top header, impact card, scanner, quick actions, and recent activity',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const HomeScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Header verification
      expect(find.text('Recycler'), findsOneWidget);
      expect(find.text("Let's make a difference today 🌱"), findsOneWidget);
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);

      // 2. Impact Dashboard Card verification
      expect(find.text('My Eco Impact'), findsOneWidget);
      expect(find.text('12.5 kg'), findsOneWidget);
      expect(find.text('Waste Recycled'), findsOneWidget);
      expect(find.text('8.2 kg'), findsOneWidget);
      expect(find.text('CO₂ Saved'), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      expect(find.text('Reward Points'), findsOneWidget);

      // 3. Primary Action – AI Scanner
      expect(find.text('Identify Your Waste'), findsOneWidget);
      expect(find.text('Scan an item to identify recyclable materials'), findsOneWidget);
      expect(find.text('Scan Waste'), findsOneWidget);

      // 4. Quick Actions (3 Cards)
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Estimate Scrap Value'), findsOneWidget);
      expect(find.text('Know what your waste is worth'), findsOneWidget);
      expect(find.text('Find Recyclers'), findsOneWidget);
      expect(find.text('Connect with recycling partners'), findsOneWidget);
      expect(find.text('Kabadi AI'), findsOneWidget);
      expect(find.text('Ask anything about recycling'), findsOneWidget);

      // 5. Recent Activity
      expect(find.text('Recent Activity'), findsOneWidget);
      expect(find.text('Plastic Bottle – 1.2 kg'), findsOneWidget);
      expect(find.text('Aluminium Can – 0.5 kg'), findsOneWidget);
      expect(find.text('Paper Waste – 2.0 kg'), findsOneWidget);

      // 6. Bottom Navigation (4 items)
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget); // Bottom nav bar destination
      expect(find.text('Recyclers'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);

      // Switch to Scan tab
      await tester.tap(find.byIcon(Icons.camera_alt_outlined));
      await tester.pumpAndSettle();
      expect(find.text('AI Waste Scanner'), findsOneWidget);

      // Switch to Recyclers tab
      await tester.tap(find.byIcon(Icons.storefront_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Verified Recyclers'), findsOneWidget);

      // Switch to Profile tab
      await tester.tap(find.byIcon(Icons.person_outline));
      await tester.pumpAndSettle();
      expect(find.text('My Profile'), findsOneWidget);
    });
  });
}
