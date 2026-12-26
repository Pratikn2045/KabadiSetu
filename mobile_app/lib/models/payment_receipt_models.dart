/// Models for Direct Payer-to-Payee Payments & Immutable Digital Receipts (Phase C).
library;

class GatewayCapabilitiesModel {
  final String activeProvider;
  final String providerMode;
  final bool sandboxAvailable;
  final bool livePayoutsEnabled;
  final bool walletOrEscrowUsed;
  final List<String> supportedMethods;
  final List<String> onboardingRequirements;
  final String? blockingReason;

  const GatewayCapabilitiesModel({
    required this.activeProvider,
    required this.providerMode,
    this.sandboxAvailable = true,
    this.livePayoutsEnabled = false,
    this.walletOrEscrowUsed = false,
    this.supportedMethods = const ['cash', 'direct_upi', 'digital_gateway'],
    this.onboardingRequirements = const [],
    this.blockingReason,
  });

  factory GatewayCapabilitiesModel.fromJson(Map<String, dynamic> json) {
    return GatewayCapabilitiesModel(
      activeProvider: (json['active_provider'] ?? 'sandbox_gateway').toString(),
      providerMode: (json['provider_mode'] ?? 'sandbox').toString(),
      sandboxAvailable: (json['sandbox_available'] as bool?) ?? true,
      livePayoutsEnabled: (json['live_payouts_enabled'] as bool?) ?? false,
      walletOrEscrowUsed: (json['wallet_or_escrow_used'] as bool?) ?? false,
      supportedMethods: (json['supported_methods'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      onboardingRequirements:
          (json['onboarding_requirements'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
      blockingReason: json['blocking_reason'] as String?,
    );
  }
}

class PaymentOrderModel {
  final String id;
  final String orderReference;
  final String settlementType; // pickup_transaction | auction_award
  final String? transactionId;
  final String? auctionAwardId;
  final String? payerUserId;
  final String? payeeUserId;
  final String? payerName;
  final String? payeeName;
  final String payerRole;
  final String payeeRole;
  final String paymentMethod; // cash | direct_upi | digital_gateway
  final String provider;
  final String providerMode;
  final String? providerOrderId;
  final String? providerPaymentId;
  final double amountInr;
  final double paidAmountInr;
  final String currency;
  final String paymentStatus;
  final String signatureVerificationStatus;
  final String? externalTransactionReference;
  final String? payerClaimedReference;
  final bool isPartial;
  final bool disputeFlag;
  final String? failureReason;
  final String? notes;
  final Map<String, dynamic> checkoutPayload;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? initiatedAt;
  final DateTime? verifiedAt;
  final DateTime? counterpartyConfirmedAt;

  const PaymentOrderModel({
    required this.id,
    required this.orderReference,
    required this.settlementType,
    this.transactionId,
    this.auctionAwardId,
    this.payerUserId,
    this.payeeUserId,
    this.payerName,
    this.payeeName,
    required this.payerRole,
    required this.payeeRole,
    required this.paymentMethod,
    required this.provider,
    required this.providerMode,
    this.providerOrderId,
    this.providerPaymentId,
    required this.amountInr,
    required this.paidAmountInr,
    this.currency = 'INR',
    required this.paymentStatus,
    this.signatureVerificationStatus = 'not_applicable',
    this.externalTransactionReference,
    this.payerClaimedReference,
    this.isPartial = false,
    this.disputeFlag = false,
    this.failureReason,
    this.notes,
    this.checkoutPayload = const {},
    required this.createdAt,
    required this.updatedAt,
    this.initiatedAt,
    this.verifiedAt,
    this.counterpartyConfirmedAt,
  });

  bool get isSandbox => providerMode == 'sandbox';
  bool get isFinalized =>
      paymentStatus == 'verified' ||
      paymentStatus == 'paid' ||
      paymentStatus == 'counterparty_confirmed';
  bool get isFailed => paymentStatus == 'failed';
  bool get isPendingConfirmation => paymentStatus == 'manually_reported';
  bool get isPendingGateway =>
      paymentStatus == 'initiated' || paymentStatus == 'pending';

  String get payerLabel =>
      payerName != null && payerName!.isNotEmpty
          ? '$payerName (${_roleDisplay(payerRole)})'
          : _roleDisplay(payerRole);

  String get payeeLabel =>
      payeeName != null && payeeName!.isNotEmpty
          ? '$payeeName (${_roleDisplay(payeeRole)})'
          : _roleDisplay(payeeRole);

  static String _roleDisplay(String role) => switch (role) {
        'kabadiwala' => 'Collector',
        'household' => 'Household',
        'recycler' => 'Recycler',
        'admin' => 'Admin',
        _ => role,
      };

  factory PaymentOrderModel.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['checkout_payload'];
    return PaymentOrderModel(
      id: (json['id'] ?? '').toString(),
      orderReference: (json['order_reference'] ?? '').toString(),
      settlementType: (json['settlement_type'] ?? 'pickup_transaction').toString(),
      transactionId: json['transaction_id'] as String?,
      auctionAwardId: json['auction_award_id'] as String?,
      payerUserId: json['payer_user_id'] as String?,
      payeeUserId: json['payee_user_id'] as String?,
      payerName: json['payer_name'] as String?,
      payeeName: json['payee_name'] as String?,
      payerRole: (json['payer_role'] ?? '').toString(),
      payeeRole: (json['payee_role'] ?? '').toString(),
      paymentMethod: (json['payment_method'] ?? 'cash').toString(),
      provider: (json['provider'] ?? 'direct_manual').toString(),
      providerMode: (json['provider_mode'] ?? 'manual').toString(),
      providerOrderId: json['provider_order_id'] as String?,
      providerPaymentId: json['provider_payment_id'] as String?,
      amountInr: ((json['amount_inr'] as num?) ?? 0).toDouble(),
      paidAmountInr: ((json['paid_amount_inr'] as num?) ?? 0).toDouble(),
      currency: (json['currency'] ?? 'INR').toString(),
      paymentStatus: (json['payment_status'] ?? 'created').toString(),
      signatureVerificationStatus:
          (json['signature_verification_status'] ?? 'not_applicable')
              .toString(),
      externalTransactionReference:
          json['external_transaction_reference'] as String?,
      payerClaimedReference: json['payer_claimed_reference'] as String?,
      isPartial: (json['is_partial'] as bool?) ?? false,
      disputeFlag: (json['dispute_flag'] as bool?) ?? false,
      failureReason: json['failure_reason'] as String?,
      notes: json['notes'] as String?,
      checkoutPayload: rawPayload is Map<String, dynamic>
          ? rawPayload
          : const {},
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      initiatedAt: json['initiated_at'] != null
          ? DateTime.tryParse(json['initiated_at'].toString())
          : null,
      verifiedAt: json['verified_at'] != null
          ? DateTime.tryParse(json['verified_at'].toString())
          : null,
      counterpartyConfirmedAt: json['counterparty_confirmed_at'] != null
          ? DateTime.tryParse(json['counterparty_confirmed_at'].toString())
          : null,
    );
  }
}

class AdminPaymentOverviewModel {
  final int totalOrders;
  final int pendingCount;
  final int failedCount;
  final int manuallyReportedCount;
  final int verifiedOrConfirmedCount;
  final int disputedCount;
  final List<PaymentOrderModel> orders;

  const AdminPaymentOverviewModel({
    this.totalOrders = 0,
    this.pendingCount = 0,
    this.failedCount = 0,
    this.manuallyReportedCount = 0,
    this.verifiedOrConfirmedCount = 0,
    this.disputedCount = 0,
    this.orders = const [],
  });

  factory AdminPaymentOverviewModel.fromJson(Map<String, dynamic> json) {
    final raw = json['orders'] as List<dynamic>? ?? const [];
    return AdminPaymentOverviewModel(
      totalOrders: (json['total_orders'] as num?)?.toInt() ?? 0,
      pendingCount: (json['pending_count'] as num?)?.toInt() ?? 0,
      failedCount: (json['failed_count'] as num?)?.toInt() ?? 0,
      manuallyReportedCount:
          (json['manually_reported_count'] as num?)?.toInt() ?? 0,
      verifiedOrConfirmedCount:
          (json['verified_or_confirmed_count'] as num?)?.toInt() ?? 0,
      disputedCount: (json['disputed_count'] as num?)?.toInt() ?? 0,
      orders: raw
          .whereType<Map<String, dynamic>>()
          .map(PaymentOrderModel.fromJson)
          .toList(),
    );
  }
}

class DigitalReceiptModel {
  final String id;
  final String receiptCode;
  final String receiptType; // pickup | weighment | valuation_estimate | payment
  final String? issuerUserId;
  final String? counterpartyUserId;
  final String? issuerName;
  final String? counterpartyName;
  final String? pickupId;
  final String? transactionId;
  final String? auctionAwardId;
  final String? paymentOrderId;
  final String? gatewayPaymentReference;
  final String materialDescription;
  final double? weightKg;
  final double? agreedRateInr;
  final double? amountInr;
  final String currency;
  final String? paymentMode;
  final bool estimateOnly;
  final String? disclaimer;
  final Map<String, dynamic> snapshot;
  final String integrityHash;
  final bool integrityValid;
  final DateTime issuedAt;
  final DateTime createdAt;

  const DigitalReceiptModel({
    required this.id,
    required this.receiptCode,
    required this.receiptType,
    this.issuerUserId,
    this.counterpartyUserId,
    this.issuerName,
    this.counterpartyName,
    this.pickupId,
    this.transactionId,
    this.auctionAwardId,
    this.paymentOrderId,
    this.gatewayPaymentReference,
    required this.materialDescription,
    this.weightKg,
    this.agreedRateInr,
    this.amountInr,
    this.currency = 'INR',
    this.paymentMode,
    this.estimateOnly = false,
    this.disclaimer,
    this.snapshot = const {},
    required this.integrityHash,
    this.integrityValid = true,
    required this.issuedAt,
    required this.createdAt,
  });

  String get typeLabel => switch (receiptType) {
        'pickup' => 'Pickup Receipt',
        'weighment' => 'Weighment Receipt',
        'valuation_estimate' => 'Valuation Estimate',
        'payment' => 'Payment Receipt',
        _ => receiptType,
      };

  String formattedSummaryText() {
    final buf = StringBuffer()
      ..writeln('KabadiSetu $typeLabel')
      ..writeln('Receipt Code: $receiptCode')
      ..writeln('Material: $materialDescription');
    if (estimateOnly) {
      buf.writeln(
        'NOTICE: ${disclaimer ?? "ESTIMATE ONLY — NOT FINAL SETTLEMENT"}',
      );
    }
    if (issuerName != null) buf.writeln('Issuer / Payer: $issuerName');
    if (counterpartyName != null) {
      buf.writeln('Counterparty / Payee: $counterpartyName');
    }
    if (weightKg != null) {
      buf.writeln('Weight: ${weightKg!.toStringAsFixed(3)} kg');
    }
    if (agreedRateInr != null) {
      buf.writeln('Rate: INR ${agreedRateInr!.toStringAsFixed(2)}/kg');
    }
    if (amountInr != null) {
      buf.writeln('Amount: $currency ${amountInr!.toStringAsFixed(2)}');
    }
    if (paymentMode != null) buf.writeln('Payment Mode: $paymentMode');
    if (gatewayPaymentReference != null) {
      buf.writeln('Reference: $gatewayPaymentReference');
    }
    buf.writeln('Issued At: ${issuedAt.toUtc().toIso8601String()}');
    buf.writeln(
      'Integrity Check: ${integrityValid ? "SERVER HMAC VERIFIED" : "MISMATCH"}',
    );
    return buf.toString().trim();
  }

  factory DigitalReceiptModel.fromJson(Map<String, dynamic> json) {
    final rawSnap = json['snapshot'];
    return DigitalReceiptModel(
      id: (json['id'] ?? '').toString(),
      receiptCode: (json['receipt_code'] ?? '').toString(),
      receiptType: (json['receipt_type'] ?? 'payment').toString(),
      issuerUserId: json['issuer_user_id'] as String?,
      counterpartyUserId: json['counterparty_user_id'] as String?,
      issuerName: json['issuer_name'] as String?,
      counterpartyName: json['counterparty_name'] as String?,
      pickupId: json['pickup_id'] as String?,
      transactionId: json['transaction_id'] as String?,
      auctionAwardId: json['auction_award_id'] as String?,
      paymentOrderId: json['payment_order_id'] as String?,
      gatewayPaymentReference: json['gateway_payment_reference'] as String?,
      materialDescription: (json['material_description'] ?? '').toString(),
      weightKg: (json['weight_kg'] as num?)?.toDouble(),
      agreedRateInr: (json['agreed_rate_inr'] as num?)?.toDouble(),
      amountInr: (json['amount_inr'] as num?)?.toDouble(),
      currency: (json['currency'] ?? 'INR').toString(),
      paymentMode: json['payment_mode'] as String?,
      estimateOnly: (json['estimate_only'] as bool?) ?? false,
      disclaimer: json['disclaimer'] as String?,
      snapshot: rawSnap is Map<String, dynamic> ? rawSnap : const {},
      integrityHash: (json['integrity_hash'] ?? '').toString(),
      integrityValid: (json['integrity_valid'] as bool?) ?? false,
      issuedAt:
          DateTime.tryParse((json['issued_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
    );
  }
}
