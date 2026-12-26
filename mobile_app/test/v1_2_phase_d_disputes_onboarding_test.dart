import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/models/dispute_onboarding_models.dart';
import 'package:mobile_app/screens/disputes/dispute_centre_screen.dart';
import 'package:mobile_app/screens/onboarding/role_onboarding_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/dispute_onboarding_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _signInAs({
  required String id,
  required String role,
  required String name,
}) async {
  SharedPreferences.setMockInitialValues({});
  AuthService.instance.setHttpClientForTest(
    MockClient((req) async {
      return http.Response(
        jsonEncode({
          'access_token': 'tok-$id',
          'refresh_token': 'ref-$id',
          'user': {
            'id': id,
            'full_name': name,
            'email': '$id@example.com',
            'role': role,
            'city': 'Pune',
            'area': 'Kothrud',
          },
        }),
        200,
      );
    }),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$id@example.com',
    password: 'KabadiPassphrase2026!',
  );
}

Map<String, dynamic> _sampleDisputeJson({
  String id = 'dsp-1',
  String ref = 'KS-DSP-001',
  String status = 'open',
  bool includeAdminNote = false,
  String? resolutionSummary,
  bool includeEvidence = false,
}) {
  return {
    'id': id,
    'case_reference': ref,
    'opened_by_user_id': 'hh-1',
    'opened_by_name': 'Asha Household',
    'opened_by_role': 'household',
    'against_user_id': 'col-1',
    'against_user_name': 'Ramesh Collector',
    'subject_type': 'transaction',
    'subject_id': 'tx-1',
    'dispute_category': 'payment_not_received',
    'title': 'UPI payment not received',
    'description': 'Collector claimed UTR8899 but bank account not credited.',
    'priority': 'high',
    'status': status,
    'resolution_summary': resolutionSummary,
    'admin_decision_code': resolutionSummary != null ? 'SETTLED' : null,
    'created_at': '2026-12-26T09:00:00Z',
    'updated_at': '2026-12-26T09:30:00Z',
    'payment_context': {
      'transaction_reference': 'KS-TX-001',
      'payment_status': 'manually_reported',
      'payment_mode': 'direct_upi',
      'gateway_order_reference': 'KS-PAY-001',
      'order_status': 'manually_reported',
      'order_amount_inr': 350.0,
      'receipt_codes': ['KS-RCP-PAY-001'],
    },
    'events': [
      {
        'id': 'ev-1',
        'dispute_id': id,
        'actor_user_id': 'hh-1',
        'actor_name': 'Asha Household',
        'actor_role': 'household',
        'event_type': 'opened',
        'message': 'Collector claimed UTR8899 but bank account not credited.',
        'is_internal_admin_only': false,
        'created_at': '2026-12-26T09:00:00Z',
      },
      if (includeAdminNote)
        {
          'id': 'ev-adm',
          'dispute_id': id,
          'actor_user_id': 'adm-1',
          'actor_name': 'Governance Admin',
          'actor_role': 'admin',
          'event_type': 'admin_note',
          'message': 'INTERNAL CHECK: Verify UTR timestamp.',
          'is_internal_admin_only': true,
          'created_at': '2026-12-26T09:10:00Z',
        },
    ],
    'evidence_items': includeEvidence
        ? [
            {
              'id': 'evi-1',
              'dispute_id': id,
              'uploaded_by_user_id': 'hh-1',
              'evidence_kind': 'payment_proof',
              'original_filename': 'proof_statement.txt',
              'content_type': 'text/plain',
              'file_size_bytes': 128,
              'sha256_hash': 'deadbeef',
              'download_url': '/api/v1/disputes/$id/evidence/evi-1',
              'created_at': '2026-12-26T09:15:00Z',
            },
          ]
        : [],
  };
}

Map<String, dynamic> _sampleOnboardingJson({
  required String role,
  required String roleTitle,
  required int total,
  int doneCount = 0,
  int lastIndex = 0,
  bool completed = false,
  String? privacyNotice,
}) {
  return {
    'role': role,
    'role_title': roleTitle,
    'privacy_notice': privacyNotice,
    'completed': completed,
    'skipped': false,
    'last_step_index': lastIndex,
    'completed_steps_count': doneCount,
    'total_steps_count': total,
    'progress_percentage': total == 0 ? 100 : ((doneCount / total) * 100).round(),
    'onboarding_completed_at': completed ? '2026-12-26T10:00:00Z' : null,
    'steps': List.generate(total, (i) {
      return {
        'step_key': '${role}_step_${i + 1}',
        'order': i + 1,
        'title': '$roleTitle Step ${i + 1}',
        'description': 'Detailed walkthrough guidance for step ${i + 1}.',
        'action_label': 'Open Feature',
        'action_route': 'dashboard',
        'completed': completed || i < doneCount,
      };
    }),
  };
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    DisputeOnboardingService.instance.resetHttpClientForTest();
  });

  group('Phase D Models & Role Categories', () {
    test('parses DisputeCaseModel, AdminDisputeOverviewModel & RoleOnboardingStateModel', () {
      final dsp = DisputeCaseModel.fromJson(
        _sampleDisputeJson(status: 'resolved', resolutionSummary: 'Fixed cleanly'),
      );
      expect(dsp.caseReference, 'KS-DSP-001');
      expect(dsp.paymentContext?.orderAmountInr, 350.0);
      expect(dsp.resolutionSummary, 'Fixed cleanly');

      final adm = AdminDisputeOverviewModel.fromJson({
        'total_cases': 4,
        'open_count': 1,
        'under_review_count': 1,
        'awaiting_party_count': 1,
        'resolved_count': 1,
        'rejected_count': 0,
        'closed_count': 0,
        'cases': [_sampleDisputeJson()],
      });
      expect(adm.totalCases, 4);
      expect(adm.cases.length, 1);

      final onb = RoleOnboardingStateModel.fromJson(
        _sampleOnboardingJson(
          role: 'recycler',
          roleTitle: 'Recycler Facility Onboarding',
          total: 12,
          doneCount: 4,
          lastIndex: 4,
          privacyNotice: 'Collector-mediated only.',
        ),
      );
      expect(onb.totalStepsCount, 12);
      expect(onb.completedStepsCount, 4);
      expect(onb.lastStepIndex, 4);
      expect(onb.privacyNotice, contains('Collector-mediated'));
    });
  });

  group('Phase D Dispute Centre UI Workflows', () {
    testWidgets('Household creates dispute, views settlement context, uploads proof & responds cleanly', (tester) async {
      await _signInAs(id: 'hh-1', role: 'household', name: 'Asha Household');

      bool hasEvidence = false;
      bool createdNew = false;

      DisputeOnboardingService.instance.setHttpClientForTest(
        MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'GET' && path.endsWith('/disputes')) {
            return http.Response(
              jsonEncode(
                createdNew
                    ? [_sampleDisputeJson(includeEvidence: hasEvidence)]
                    : [],
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'POST' && path.endsWith('/disputes')) {
            createdNew = true;
            return http.Response(
              jsonEncode(_sampleDisputeJson()),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'GET' && path.endsWith('/disputes/dsp-1')) {
            return http.Response(
              jsonEncode(_sampleDisputeJson(includeEvidence: hasEvidence)),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'POST' && path.endsWith('/disputes/dsp-1/evidence')) {
            hasEvidence = true;
            return http.Response(
              jsonEncode({
                'id': 'evi-1',
                'dispute_id': 'dsp-1',
                'uploaded_by_user_id': 'hh-1',
                'evidence_kind': 'payment_proof',
                'original_filename': 'proof_statement.txt',
                'content_type': 'text/plain',
                'file_size_bytes': 128,
                'sha256_hash': 'deadbeef',
                'download_url': '/api/v1/disputes/dsp-1/evidence/evi-1',
                'created_at': '2026-12-26T09:15:00Z',
              }),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'POST' && path.endsWith('/disputes/dsp-1/responses')) {
            return http.Response(
              jsonEncode(_sampleDisputeJson(includeEvidence: hasEvidence)),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(const MaterialApp(home: DisputeCentreScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Complaint & Dispute Centre'), findsOneWidget);
        await tester.tap(find.text('Raise New Complaint'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Summary Title'),
          'UPI payment missing',
        );
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Detailed Description (timeline, amounts, issue)',
          ),
          'Collector claimed UPI UTR8899 but bank balance unchanged.',
        );
        await tester.tap(find.text('Submit Case'));
        await tester.pumpAndSettle();

        expect(find.text('KS-DSP-001'), findsOneWidget);

        // Open Dispute Detail
        await tester.tap(find.text('KS-DSP-001'));
        await tester.pumpAndSettle();

        expect(
          find.text('Linked Settlement Status (Read-Only)'),
          findsOneWidget,
        );
        // Non-admin never sees Admin governance buttons
        expect(find.text('Resolve Case'), findsNothing);
        expect(find.text('Assign to Me'), findsNothing);

        // Attach proof statement
        await tester.tap(find.text('Attach Proof Statement'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(
            TextField,
            'Supporting Proof Statement / UTR Note',
          ),
          'Bank statement confirms zero credit.',
        );
        await tester.tap(find.text('Upload Proof'));
        await tester.pumpAndSettle();

        expect(find.textContaining('proof_statement.txt'), findsOneWidget);
      } finally {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets('Admin manages dispute queue, views internal notes & resolves case cleanly', (tester) async {
      await _signInAs(id: 'adm-1', role: 'admin', name: 'Governance Admin');

      String currentStatus = 'open';
      String? resolutionSummary;

      DisputeOnboardingService.instance.setHttpClientForTest(
        MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'GET' && path.endsWith('/disputes/admin/overview')) {
            return http.Response(
              jsonEncode({
                'total_cases': 1,
                'open_count': currentStatus == 'open' ? 1 : 0,
                'under_review_count': currentStatus == 'under_review' ? 1 : 0,
                'awaiting_party_count': 0,
                'resolved_count': currentStatus == 'resolved' ? 1 : 0,
                'rejected_count': 0,
                'closed_count': 0,
                'cases': [
                  _sampleDisputeJson(
                    status: currentStatus,
                    includeAdminNote: true,
                    resolutionSummary: resolutionSummary,
                  ),
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'GET' && path.endsWith('/disputes/dsp-1')) {
            return http.Response(
              jsonEncode(
                _sampleDisputeJson(
                  status: currentStatus,
                  includeAdminNote: true,
                  resolutionSummary: resolutionSummary,
                ),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'POST' && path.endsWith('/disputes/dsp-1/admin/action')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            currentStatus = body['status'] as String;
            resolutionSummary = body['resolution_summary'] as String?;
            return http.Response(
              jsonEncode(
                _sampleDisputeJson(
                  status: currentStatus,
                  includeAdminNote: true,
                  resolutionSummary: resolutionSummary,
                ),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(const MaterialApp(home: DisputeCentreScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Admin Dispute Resolution'), findsOneWidget);
        expect(find.text('KS-DSP-001'), findsOneWidget);

        await tester.tap(find.text('KS-DSP-001'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('INTERNAL ADMIN NOTE'),
          findsOneWidget,
        );
        expect(find.text('Resolve Case'), findsOneWidget);

        await tester.tap(find.text('Resolve Case'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextField, 'Resolution Summary / Note'),
          'Parties confirmed payout discrepancy fixed.',
        );
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Parties confirmed payout discrepancy fixed.'),
          findsOneWidget,
        );
      } finally {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });

  group('Phase D Role-Specific Persistent Onboarding UI', () {
    testWidgets('resumes Recycler 12-step onboarding with mediation privacy notice and persists step completion on mobile & desktop', (tester) async {
      await _signInAs(id: 'rec-1', role: 'recycler', name: 'GreenCycle Plant');

      int doneCount = 4;
      int lastIdx = 4;
      bool completed = false;

      DisputeOnboardingService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.method == 'GET' && req.url.path.endsWith('/auth/onboarding')) {
            return http.Response(
              jsonEncode(
                _sampleOnboardingJson(
                  role: 'recycler',
                  roleTitle: 'Recycler Facility Onboarding',
                  total: 12,
                  doneCount: doneCount,
                  lastIndex: lastIdx,
                  completed: completed,
                  privacyNotice:
                      'Recycler procurement is strictly Collector-mediated.',
                ),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.method == 'PATCH' && req.url.path.endsWith('/auth/onboarding')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['mark_completed'] == true) {
              completed = true;
              doneCount = 12;
            } else if (body['step_completed'] == true) {
              doneCount = 5;
              lastIdx = (body['last_step_index'] as num?)?.toInt() ?? 5;
            }
            return http.Response(
              jsonEncode(
                _sampleOnboardingJson(
                  role: 'recycler',
                  roleTitle: 'Recycler Facility Onboarding',
                  total: 12,
                  doneCount: doneCount,
                  lastIndex: lastIdx,
                  completed: completed,
                  privacyNotice:
                      'Recycler procurement is strictly Collector-mediated.',
                ),
              ),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      // Mobile 390x844
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(
          const MaterialApp(home: RoleOnboardingScreen()),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Recycler Facility Onboarding (4/12 steps)'),
          findsOneWidget,
        );
        expect(find.text('Step 5 of 12'), findsOneWidget);
        expect(
          find.textContaining('strictly Collector-mediated'),
          findsOneWidget,
        );

        await tester.tap(find.text('Complete & Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Step 6 of 12'), findsOneWidget);

        // Switch to desktop 1280x900 and mark all complete
        tester.view.physicalSize = const Size(1280, 900);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Mark All Complete'));
        await tester.pumpAndSettle();
        expect(find.text('COMPLETED'), findsOneWidget);
      } finally {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });
  });
}
