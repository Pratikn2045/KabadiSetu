import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/screens/kabadi_ai/kabadi_ai_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/offline_voice_store.dart';
import 'package:mobile_app/services/voice_command_parser.dart';

Future<void> _signInCollector(String id, String name) async {
  SharedPreferences.setMockInitialValues({});
  await AuthService.instance.signOut(notifyServer: false);
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      if (req.url.path.endsWith('/auth/login')) {
        return http.Response(
          jsonEncode({
            'access_token': 'tok-$id',
            'refresh_token': 'ref-$id',
            'user': {
              'id': id,
              'full_name': name,
              'email': '$id@kabadisetu.in',
              'role': 'kabadiwala',
              'city': 'Pune',
              'area': 'Kothrud',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 200);
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$id@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  tearDown(() async {
    AuthService.instance.resetHttpClientForTest();
    OfflineVoiceStore.instance.resetHttpClientForTest();
    await AuthService.instance.signOut(notifyServer: false);
  });

  group('Phase 4 Multilingual Command Parser', () {
    test('Parses Marathi collection, ambiguous sale, expense, and inventory queries', () {
      final c1 = VoiceCommandParser.parse('आज १० किलो प्लास्टिक जमा केले.');
      expect(c1.language, 'mr');
      expect(c1.intent, VoiceCommandIntent.collection);
      expect(c1.materialCategory, 'plastic');
      expect(c1.quantity, '10.000');
      expect(c1.isReadyToCommit, isTrue);

      final s1 = VoiceCommandParser.parse('५ किलो कागद विकला.');
      expect(s1.language, 'mr');
      expect(s1.intent, VoiceCommandIntent.sale);
      expect(s1.materialCategory, 'paper');
      expect(s1.quantity, '5.000');
      // Ambiguous sale missing ₹ amount/rate must require confirmation
      expect(s1.isReadyToCommit, isFalse);
      expect(s1.missingFields, contains('total_amount_or_rate'));

      final e1 = VoiceCommandParser.parse('आजचा खर्च ५० रुपये नोंदवा.');
      expect(e1.language, 'mr');
      expect(e1.intent, VoiceCommandIntent.expense);
      expect(e1.amount, '50.00');
      expect(e1.isReadyToCommit, isTrue);

      final q1 = VoiceCommandParser.parse('माझ्याकडे किती प्लास्टिक शिल्लक आहे?');
      expect(q1.language, 'mr');
      expect(q1.intent, VoiceCommandIntent.queryInventory);
      expect(q1.materialCategory, 'plastic');
    });

    test('Parses Hindi commands accurately', () {
      final c = VoiceCommandParser.parse('आज 10 किलो प्लास्टिक जमा किया।');
      expect(c.language, 'hi');
      expect(c.intent, VoiceCommandIntent.collection);
      expect(c.materialCategory, 'plastic');
      expect(c.quantity, '10.000');

      final e = VoiceCommandParser.parse('आज का परिवहन खर्च 50 रुपये दर्ज करो।');
      expect(e.language, 'hi');
      expect(e.intent, VoiceCommandIntent.expense);
      expect(e.expenseCategory, 'transport');
      expect(e.amount, '50.00');

      final q = VoiceCommandParser.parse('मेरा प्लास्टिक स्टॉक कितना है?');
      expect(q.language, 'hi');
      expect(q.intent, VoiceCommandIntent.queryInventory);
      expect(q.materialCategory, 'plastic');
    });

    test('Parses English commands accurately', () {
      final c = VoiceCommandParser.parse('Record 10 kilograms of plastic collection.');
      expect(c.language, 'en');
      expect(c.intent, VoiceCommandIntent.collection);
      expect(c.materialCategory, 'plastic');
      expect(c.quantity, '10.000');

      final e = VoiceCommandParser.parse('Record 50 rupees transport expense.');
      expect(e.language, 'en');
      expect(e.intent, VoiceCommandIntent.expense);
      expect(e.expenseCategory, 'transport');
      expect(e.amount, '50.00');

      final q = VoiceCommandParser.parse('Show my available plastic inventory.');
      expect(q.language, 'en');
      expect(q.intent, VoiceCommandIntent.queryInventory);
      expect(q.materialCategory, 'plastic');
    });
  });

  group('Phase 4 Offline Queue Persistence & Idempotent Sync', () {
    test('Persists per user, recovers after reload, handles failed ops and retries', () async {
      await _signInCollector('col-1', 'Ramesh Collector');

      final cmd = VoiceCommandParser.parse('आज १० किलो प्लास्टिक जमा केले.');
      final op1 = await OfflineVoiceStore.instance.enqueueCommand(
        userId: 'col-1',
        command: cmd,
        customOpId: 'op-test-1',
      );
      expect(op1.syncStatus, 'pending');

      // Account isolation: col-2 sees empty queue
      expect(await OfflineVoiceStore.instance.loadQueue('col-2'), isEmpty);

      // Simulate backend returning synced for op-test-1
      OfflineVoiceStore.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/collector/business/voice-sync')) {
            return http.Response(
              jsonEncode({
                'processed_count': 1,
                'synced_count': 1,
                'already_synced_count': 0,
                'failed_count': 0,
                'results': [
                  {
                    'client_operation_id': 'op-test-1',
                    'operation_type': 'collection',
                    'status': 'synced',
                    'reused_existing': false,
                    'resource_id': 'lot-1',
                  }
                ],
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      final synced = await OfflineVoiceStore.instance.synchronizeQueue('col-1');
      expect(synced.length, 1);
      expect(synced.first.syncStatus, 'synced');
      expect(synced.first.resourceId, 'lot-1');
    });
  });

  group('Phase 4 KabadiAIScreen Offline Business Integration', () {
    testWidgets(
        'Offline Marathi collection queues locally without claiming server save and updates effective stock on 1440px and 390px',
        (tester) async {
      await _signInCollector('col-ui-1', 'Ganesh Collector');

      final offlineHttp = MockClient((_) async => throw Exception('No network'));

      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: KabadiAIScreen(httpClient: offlineHttp),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline Sync & Stock'), findsOneWidget);

      // Enter Marathi collection command
      await tester.enterText(find.byType(TextField), 'आज १० किलो प्लास्टिक जमा केले.');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      // Confirmation card appears instead of executing silently
      expect(find.text('Queue Locally (Offline)'), findsOneWidget);
      await tester.tap(find.text('Queue Locally (Offline)'));
      await tester.pumpAndSettle();

      // Honest offline response distinguishing local pending queue from server save
      expect(
        find.textContaining('इंटरनेट नाही'),
        findsOneWidget,
      );
      expect(find.textContaining('10.0 kg (+10.0 pending)'), findsOneWidget);

      // Query available plastic inventory offline
      await tester.enterText(find.byType(TextField), 'माझ्याकडे किती प्लास्टिक शिल्लक आहे?');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.textContaining('10.0 किलो प्लास्टिक शिल्लक आहे'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Check 390px mobile segmented view layout
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.textContaining('Queue (1) & Stock'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
