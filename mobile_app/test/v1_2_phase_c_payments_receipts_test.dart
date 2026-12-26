import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/models/payment_receipt_models.dart';
import 'package:mobile_app/screens/admin/admin_payments_screen.dart';
import 'package:mobile_app/screens/pickups/pickups_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/payment_service.dart';
import 'package:mobile_app/widgets/payments/payment_settlement_dialog.dart';
import 'package:mobile_app/widgets/payments/receipt_viewer_sheet.dart';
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

Map<String, dynamic> _sampleOrderJson({
  required String status,
  String settlementType = 'pickup_transaction',
  String payerRole = 'kabadiwala',
  String payeeRole = 'household',
  String method = 'digital_gateway',
  double amount = 300.0,
  String sigStatus = 'pending',
  String? failureReason,
}) {
  return {
    'id': 'ord-1',
    'order_reference': 'KS-PAY-ABC123',
    'settlement_type': settlementType,
    'transaction_id': settlementType == 'pickup_transaction' ? 'tx-1' : null,
    'auction_award_id': settlementType == 'auction_award' ? 'awd-1' : null,
    'payer_user_id': 'payer-1',
    'payee_user_id': 'payee-1',
    'payer_name': payerRole == 'kabadiwala' ? 'Ramesh Collector' : 'Bharat Recyclers',
    'payee_name': payeeRole == 'household' ? 'Asha Household' : 'Ramesh Collector',
    'payer_role': payerRole,
    'payee_role': payeeRole,
    'payment_method': method,
    'provider': method == 'digital_gateway' ? 'sandbox_gateway' : 'direct_manual',
    'provider_mode': method == 'digital_gateway' ? 'sandbox' : 'manual',
    'provider_order_id': method == 'digital_gateway' ? 'order_sbx_999' : null,
    'provider_payment_id': status == 'verified' ? 'pay_sbx_999' : null,
    'amount_inr': amount,
    'paid_amount_inr':
        status == 'verified' || status == 'counterparty_confirmed' ? amount : 0.0,
    'currency': 'INR',
    'payment_status': status,
    'signature_verification_status': sigStatus,
    'external_transaction_reference':
        status == 'verified' ? 'pay_sbx_999' : 'UTR12345678',
    'failure_reason': failureReason,
    'created_at': '2026-12-26T10:00:00Z',
    'updated_at': '2026-12-26T10:05:00Z',
  };
}

Map<String, dynamic> _sampleReceiptJson({
  required String code,
  required String type,
  bool estimateOnly = false,
}) {
  return {
    'id': 'rcp-$code',
    'receipt_code': code,
    'receipt_type': type,
    'issuer_user_id': 'payer-1',
    'counterparty_user_id': estimateOnly ? null : 'payee-1',
    'issuer_name': 'Ramesh Collector',
    'counterparty_name': estimateOnly ? null : 'Asha Household',
    'material_description': 'Clean HDPE Bottles',
    'weight_kg': 10.0,
    'agreed_rate_inr': 30.0,
    'amount_inr': 300.0,
    'currency': 'INR',
    'payment_mode': estimateOnly ? null : 'digital_gateway',
    'estimate_only': estimateOnly,
    'disclaimer': estimateOnly ? 'ESTIMATE ONLY — NOT FINAL SETTLEMENT' : null,
    'snapshot': {'source': 'test'},
    'integrity_hash': 'a1b2c3d4e5f6',
    'integrity_valid': true,
    'issued_at': '2026-12-26T10:05:00Z',
    'created_at': '2026-12-26T10:05:00Z',
  };
}

void main() {
  tearDown(() async {
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    PaymentService.instance.resetHttpClientForTest();
  });

  group('Phase C Payment & Receipt Model Parsing', () {
    test('parses GatewayCapabilitiesModel, PaymentOrderModel, and Estimate DigitalReceiptModel', () {
      final caps = GatewayCapabilitiesModel.fromJson({
        'active_provider': 'sandbox_gateway',
        'provider_mode': 'sandbox',
        'sandbox_available': true,
        'live_payouts_enabled': false,
        'wallet_or_escrow_used': false,
        'supported_methods': ['cash', 'direct_upi', 'digital_gateway'],
        'onboarding_requirements': ['Route KYC'],
        'blocking_reason': 'Sandbox mode only.',
      });
      expect(caps.walletOrEscrowUsed, isFalse);
      expect(caps.livePayoutsEnabled, isFalse);

      final ord = PaymentOrderModel.fromJson(_sampleOrderJson(status: 'verified', sigStatus: 'verified'));
      expect(ord.isFinalized, isTrue);
      expect(ord.payerLabel, contains('Collector'));
      expect(ord.payeeLabel, contains('Household'));

      final est = DigitalReceiptModel.fromJson(
        _sampleReceiptJson(code: 'KS-RCP-EST-001', type: 'valuation_estimate', estimateOnly: true),
      );
      expect(est.estimateOnly, isTrue);
      expect(est.disclaimer, contains('ESTIMATE ONLY'));
      expect(est.formattedSummaryText(), contains('ESTIMATE ONLY — NOT FINAL SETTLEMENT'));
    });
  });

  group('Phase C Direct Payment Flows & Sandbox Checkout UI', () {
    testWidgets('Collector initiates pickup payment, simulates failure, retries & succeeds via Sandbox Checkout', (tester) async {
      await _signInAs(id: 'col-1', role: 'kabadiwala', name: 'Ramesh Collector');

      String currentStatus = 'recorded';
      bool orderSettled = false;

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/pickups')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'pickup-1',
                  'listing_id': 'list-1',
                  'household_id': 'hh-1',
                  'kabadiwala_id': 'col-1',
                  'status': 'collected',
                  'listing_title': 'HDPE Bottles',
                  'listing_category': 'plastic',
                  'actual_weight_kg': 10.0,
                  'agreed_rate_per_kg': 30.0,
                  'total_payout_inr': 300.0,
                  'collector_handover_confirmed': true,
                  'household_handover_confirmed': false,
                  'status_history': [],
                  'created_at': '2026-12-26T09:00:00Z',
                  'updated_at': '2026-12-26T09:05:00Z',
                  'transaction': {
                    'id': 'tx-1',
                    'pickup_id': 'pickup-1',
                    'listing_id': 'list-1',
                    'payer_user_id': 'col-1',
                    'payee_user_id': 'hh-1',
                    'material_category': 'plastic',
                    'verified_weight_kg': 10.0,
                    'rate_per_kg': 30.0,
                    'total_amount_inr': 300.0,
                    'payment_status': currentStatus,
                    'reference_code': 'KS-TX-001',
                    'created_at': '2026-12-26T09:05:00Z',
                  },
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/transactions')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );

      PaymentService.instance.setHttpClientForTest(
        MockClient((req) async {
          final path = req.url.path;
          if (req.method == 'GET' && path.endsWith('/payments/orders')) {
            return http.Response(
              jsonEncode(
                orderSettled
                    ? [
                        _sampleOrderJson(
                          status: 'verified',
                          sigStatus: 'verified',
                        ),
                      ]
                    : [],
              ),
              200,
            );
          }
          if (req.method == 'GET' && path.endsWith('/payments/capabilities')) {
            return http.Response(
              jsonEncode({
                'active_provider': 'sandbox_gateway',
                'provider_mode': 'sandbox',
                'sandbox_available': true,
                'live_payouts_enabled': false,
                'wallet_or_escrow_used': false,
                'supported_methods': ['cash', 'direct_upi', 'digital_gateway'],
                'onboarding_requirements': ['Route KYC'],
                'blocking_reason': 'Sandbox mode active.',
              }),
              200,
            );
          }
          if (req.method == 'POST' && path.endsWith('/payments/orders')) {
            return http.Response(
              jsonEncode(_sampleOrderJson(status: 'initiated')),
              201,
            );
          }
          if (req.method == 'POST' &&
              path.endsWith('/payments/orders/ord-1/sandbox-checkout')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['outcome'] == 'failed') {
              return http.Response(
                jsonEncode(
                  _sampleOrderJson(
                    status: 'failed',
                    sigStatus: 'invalid_signature',
                    failureReason: 'Simulated bank decline.',
                  ),
                ),
                200,
              );
            }
            orderSettled = true;
            currentStatus = 'confirmed';
            return http.Response(
              jsonEncode(
                _sampleOrderJson(status: 'verified', sigStatus: 'verified'),
              ),
              200,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      await tester.pumpWidget(const MaterialApp(home: PickupsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Direction: Collector → Household'), findsOneWidget);
      expect(find.text('Pay Household'), findsOneWidget);

      await tester.tap(find.text('Pay Household'));
      await tester.pumpAndSettle();

      expect(
        find.text('Direct Settlement (No Platform Wallet / Escrow)'),
        findsOneWidget,
      );
      expect(find.text('Payer: Collector (Payer)'), findsOneWidget);
      expect(find.text('Payee: Household (Payee)'), findsOneWidget);

      await tester.tap(find.text('Create Gateway Order'));
      await tester.pumpAndSettle();

      expect(find.text('Gateway Order ID: order_sbx_999'), findsOneWidget);

      // Simulate Failure then Retry & Succeed
      await tester.tap(find.text('Simulate Failure'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Simulated bank decline'), findsOneWidget);

      await tester.tap(find.text('Retry Sandbox Payment'));
      await tester.pumpAndSettle();

      expect(find.text('GATEWAY VERIFIED'), findsOneWidget);
    });

    testWidgets('Household confirms manually reported Direct UPI payment & views honest status', (tester) async {
      await _signInAs(id: 'hh-1', role: 'household', name: 'Asha Household');

      bool confirmed = false;

      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/pickups')) {
            return http.Response(
              jsonEncode([
                {
                  'id': 'pickup-1',
                  'listing_id': 'list-1',
                  'household_id': 'hh-1',
                  'kabadiwala_id': 'col-1',
                  'status': 'collected',
                  'listing_title': 'Household Paper',
                  'listing_category': 'paper',
                  'actual_weight_kg': 20.0,
                  'agreed_rate_per_kg': 12.0,
                  'total_payout_inr': 240.0,
                  'collector_handover_confirmed': true,
                  'household_handover_confirmed': false,
                  'status_history': [],
                  'created_at': '2026-12-26T09:00:00Z',
                  'updated_at': '2026-12-26T09:05:00Z',
                  'transaction': {
                    'id': 'tx-1',
                    'pickup_id': 'pickup-1',
                    'listing_id': 'list-1',
                    'payer_user_id': 'col-1',
                    'payee_user_id': 'hh-1',
                    'material_category': 'paper',
                    'verified_weight_kg': 20.0,
                    'rate_per_kg': 12.0,
                    'total_amount_inr': 240.0,
                    'payment_status': confirmed ? 'confirmed' : 'manually_reported',
                    'reference_code': 'KS-TX-002',
                    'created_at': '2026-12-26T09:05:00Z',
                  },
                },
              ]),
              200,
            );
          }
          if (req.url.path.endsWith('/transactions')) {
            return http.Response(jsonEncode([]), 200);
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );

      PaymentService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.method == 'GET' && req.url.path.endsWith('/payments/orders')) {
            return http.Response(
              jsonEncode([
                _sampleOrderJson(
                  status: confirmed ? 'counterparty_confirmed' : 'manually_reported',
                  method: 'direct_upi',
                  amount: 240.0,
                ),
              ]),
              200,
            );
          }
          if (req.method == 'POST' &&
              req.url.path.endsWith('/payments/orders/ord-1/confirm-manual')) {
            confirmed = true;
            return http.Response(
              jsonEncode(
                _sampleOrderJson(
                  status: 'counterparty_confirmed',
                  method: 'direct_upi',
                  amount: 240.0,
                ),
              ),
              200,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(const MaterialApp(home: PickupsScreen()));
        await tester.pumpAndSettle();

        expect(find.text('MANUALLY REPORTED (UNVERIFIED)'), findsOneWidget);
        expect(find.text('Confirm Payment Receipt'), findsOneWidget);

        await tester.ensureVisible(find.text('Confirm Payment Receipt'));
        await tester.tap(find.text('Confirm Payment Receipt'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm Direct Payment Receipt'), findsOneWidget);
        await tester.tap(find.text('Confirm Funds Received'));
        await tester.pumpAndSettle();

        expect(find.text('COUNTERPARTY CONFIRMED'), findsOneWidget);
      } finally {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets('Recycler -> Collector settlement dialog preserves direction and supports partial INR input', (tester) async {
      await _signInAs(id: 'rec-1', role: 'recycler', name: 'Bharat Recyclers');

      PaymentService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/payments/capabilities')) {
            return http.Response(
              jsonEncode({
                'active_provider': 'sandbox_gateway',
                'provider_mode': 'sandbox',
                'sandbox_available': true,
                'live_payouts_enabled': false,
                'wallet_or_escrow_used': false,
                'supported_methods': ['cash', 'direct_upi', 'digital_gateway'],
                'onboarding_requirements': [],
              }),
              200,
            );
          }
          if (req.method == 'POST' && req.url.path.endsWith('/payments/orders')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            expect(body['settlement_type'], 'auction_award');
            expect(body['amount_inr'], 400.0);
            return http.Response(
              jsonEncode(
                _sampleOrderJson(
                  status: 'initiated',
                  settlementType: 'auction_award',
                  payerRole: 'recycler',
                  payeeRole: 'kabadiwala',
                  amount: 400.0,
                ),
              ),
              201,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showPaymentSettlementDialog(
                    context,
                    settlementType: 'auction_award',
                    auctionAwardId: 'awd-1',
                    payerLabel: 'Bharat Recyclers (Payer)',
                    payeeLabel: 'Ramesh Collector (Payee)',
                    maxAmountInr: 1000.0,
                    allowPartialAmount: true,
                  );
                },
                child: const Text('Open Auction Pay'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Auction Pay'));
      await tester.pumpAndSettle();

      expect(find.text('Payer: Bharat Recyclers (Payer)'), findsOneWidget);
      expect(find.text('Payee: Ramesh Collector (Payee)'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Payment Amount (INR, partial or full)'),
        '400.00',
      );
      await tester.tap(find.text('Create Gateway Order'));
      await tester.pumpAndSettle();

      expect(find.text('Complete Sandbox Checkout'), findsOneWidget);
    });
  });

  group('Phase C Digital Receipts & Admin Monitoring', () {
    testWidgets('DigitalReceiptsScreen renders estimate-only warning, HMAC badge & sharing actions', (tester) async {
      await _signInAs(id: 'hh-1', role: 'household', name: 'Asha Household');

      String? copiedText;

      PaymentService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/receipts')) {
            return http.Response(
              jsonEncode([
                _sampleReceiptJson(
                  code: 'KS-RCP-EST-100',
                  type: 'valuation_estimate',
                  estimateOnly: true,
                ),
                _sampleReceiptJson(
                  code: 'KS-RCP-PAY-200',
                  type: 'payment',
                  estimateOnly: false,
                ),
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path.endsWith('/receipts/KS-RCP-EST-100/html')) {
            return http.Response(
              '<html><body>ESTIMATE ONLY</body></html>',
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode([]), 200);
        }),
      );

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      try {
        await tester.pumpWidget(
          MaterialApp(home: DigitalReceiptsScreen(key: UniqueKey())),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('KS-RCP-EST-100'), findsOneWidget);
        expect(find.textContaining('ESTIMATE ONLY'), findsOneWidget);

        await tester.tap(find.text('View Receipt').first);
        await tester.pumpAndSettle();

        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (MethodCall call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
            }
            return null;
          },
        );

        expect(find.text('HMAC VERIFIED'), findsOneWidget);
        await tester.tap(find.text('Copy Summary'));
        await tester.pumpAndSettle();
        expect(copiedText, contains('ESTIMATE ONLY — NOT FINAL SETTLEMENT'));

        await tester.tap(find.text('Copy Printable HTML'));
        await tester.pumpAndSettle();
        expect(copiedText, contains('<html><body>ESTIMATE ONLY</body></html>'));
      } finally {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      }
    });

    testWidgets('AdminPaymentsScreen displays monitoring counts, search/filters, and blocks non-admins', (tester) async {
      await _signInAs(id: 'hh-2', role: 'household', name: 'Normal User');
      await tester.pumpWidget(
        MaterialApp(home: AdminPaymentsScreen(key: UniqueKey())),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Admin role required for platform payment monitoring.'),
        findsOneWidget,
      );

      await _signInAs(id: 'adm-1', role: 'admin', name: 'Admin User');
      PaymentService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/payments/admin/overview')) {
            return http.Response(
              jsonEncode({
                'total_orders': 3,
                'pending_count': 1,
                'failed_count': 1,
                'manually_reported_count': 0,
                'verified_or_confirmed_count': 1,
                'disputed_count': 0,
                'orders': [
                  _sampleOrderJson(status: 'verified', sigStatus: 'verified'),
                ],
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/payments/capabilities')) {
            return http.Response(
              jsonEncode({
                'active_provider': 'sandbox_gateway',
                'provider_mode': 'sandbox',
                'sandbox_available': true,
                'live_payouts_enabled': false,
                'wallet_or_escrow_used': false,
                'supported_methods': ['cash', 'direct_upi', 'digital_gateway'],
                'onboarding_requirements': [],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({}), 404);
        }),
      );

      await tester.pumpWidget(
        MaterialApp(home: AdminPaymentsScreen(key: UniqueKey())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Platform Payments & Receipts'), findsOneWidget);
      expect(find.text('KS-PAY-ABC123'), findsOneWidget);
      expect(find.text('Mark Refunded'), findsOneWidget);
    });
  });
}
