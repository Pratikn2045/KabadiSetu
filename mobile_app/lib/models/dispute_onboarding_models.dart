/// Models for Unified Complaint & Dispute Centre and Persistent Role-Specific Onboarding (Phase D).
library;

class DisputeEvidenceModel {
  final String id;
  final String disputeId;
  final String? uploadedByUserId;
  final String evidenceKind;
  final String originalFilename;
  final String contentType;
  final int fileSizeBytes;
  final String sha256Hash;
  final String? linkedReceiptCode;
  final String? linkedPaymentOrderRef;
  final String? caption;
  final String downloadUrl;
  final DateTime createdAt;

  const DisputeEvidenceModel({
    required this.id,
    required this.disputeId,
    this.uploadedByUserId,
    required this.evidenceKind,
    required this.originalFilename,
    required this.contentType,
    required this.fileSizeBytes,
    required this.sha256Hash,
    this.linkedReceiptCode,
    this.linkedPaymentOrderRef,
    this.caption,
    required this.downloadUrl,
    required this.createdAt,
  });

  factory DisputeEvidenceModel.fromJson(Map<String, dynamic> json) {
    return DisputeEvidenceModel(
      id: (json['id'] ?? '').toString(),
      disputeId: (json['dispute_id'] ?? '').toString(),
      uploadedByUserId: json['uploaded_by_user_id'] as String?,
      evidenceKind: (json['evidence_kind'] ?? 'image').toString(),
      originalFilename: (json['original_filename'] ?? 'evidence').toString(),
      contentType: (json['content_type'] ?? 'application/octet-stream').toString(),
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt() ?? 0,
      sha256Hash: (json['sha256_hash'] ?? '').toString(),
      linkedReceiptCode: json['linked_receipt_code'] as String?,
      linkedPaymentOrderRef: json['linked_payment_order_ref'] as String?,
      caption: json['caption'] as String?,
      downloadUrl: (json['download_url'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
    );
  }
}

class DisputeEventModel {
  final String id;
  final String disputeId;
  final String? actorUserId;
  final String? actorName;
  final String actorRole;
  final String eventType;
  final String message;
  final bool isInternalAdminOnly;
  final String? evidenceId;
  final DateTime createdAt;

  const DisputeEventModel({
    required this.id,
    required this.disputeId,
    this.actorUserId,
    this.actorName,
    required this.actorRole,
    required this.eventType,
    required this.message,
    this.isInternalAdminOnly = false,
    this.evidenceId,
    required this.createdAt,
  });

  factory DisputeEventModel.fromJson(Map<String, dynamic> json) {
    return DisputeEventModel(
      id: (json['id'] ?? '').toString(),
      disputeId: (json['dispute_id'] ?? '').toString(),
      actorUserId: json['actor_user_id'] as String?,
      actorName: json['actor_name'] as String?,
      actorRole: (json['actor_role'] ?? '').toString(),
      eventType: (json['event_type'] ?? '').toString(),
      message: (json['message'] ?? '').toString(),
      isInternalAdminOnly: (json['is_internal_admin_only'] as bool?) ?? false,
      evidenceId: json['evidence_id'] as String?,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
    );
  }
}

class DisputePaymentContextModel {
  final String? transactionReference;
  final String? paymentStatus;
  final String? paymentMode;
  final String? gatewayOrderReference;
  final String? orderStatus;
  final double? orderAmountInr;
  final List<String> receiptCodes;

  const DisputePaymentContextModel({
    this.transactionReference,
    this.paymentStatus,
    this.paymentMode,
    this.gatewayOrderReference,
    this.orderStatus,
    this.orderAmountInr,
    this.receiptCodes = const [],
  });

  factory DisputePaymentContextModel.fromJson(Map<String, dynamic> json) {
    return DisputePaymentContextModel(
      transactionReference: json['transaction_reference'] as String?,
      paymentStatus: json['payment_status'] as String?,
      paymentMode: json['payment_mode'] as String?,
      gatewayOrderReference: json['gateway_order_reference'] as String?,
      orderStatus: json['order_status'] as String?,
      orderAmountInr: (json['order_amount_inr'] as num?)?.toDouble(),
      receiptCodes: (json['receipt_codes'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class DisputeCaseModel {
  final String id;
  final String caseReference;
  final String openedByUserId;
  final String? openedByName;
  final String openedByRole;
  final String? againstUserId;
  final String? againstUserName;
  final String subjectType;
  final String? subjectId;
  final String disputeCategory;
  final String title;
  final String description;
  final String priority;
  final String status;
  final String? awaitingUserId;
  final String? assignedAdminId;
  final String? adminDecisionCode;
  final String? resolutionSummary;
  final DateTime? resolvedAt;
  final DateTime? closedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DisputePaymentContextModel? paymentContext;
  final List<DisputeEventModel> events;
  final List<DisputeEvidenceModel> evidenceItems;

  const DisputeCaseModel({
    required this.id,
    required this.caseReference,
    required this.openedByUserId,
    this.openedByName,
    required this.openedByRole,
    this.againstUserId,
    this.againstUserName,
    required this.subjectType,
    this.subjectId,
    required this.disputeCategory,
    required this.title,
    required this.description,
    this.priority = 'normal',
    required this.status,
    this.awaitingUserId,
    this.assignedAdminId,
    this.adminDecisionCode,
    this.resolutionSummary,
    this.resolvedAt,
    this.closedAt,
    required this.createdAt,
    required this.updatedAt,
    this.paymentContext,
    this.events = const [],
    this.evidenceItems = const [],
  });

  bool get isClosedOrRejected => status == 'rejected' || status == 'closed';

  factory DisputeCaseModel.fromJson(Map<String, dynamic> json) {
    final rawPay = json['payment_context'];
    final rawEvents = json['events'] as List<dynamic>? ?? const [];
    final rawEvidence = json['evidence_items'] as List<dynamic>? ?? const [];
    return DisputeCaseModel(
      id: (json['id'] ?? '').toString(),
      caseReference: (json['case_reference'] ?? '').toString(),
      openedByUserId: (json['opened_by_user_id'] ?? '').toString(),
      openedByName: json['opened_by_name'] as String?,
      openedByRole: (json['opened_by_role'] ?? '').toString(),
      againstUserId: json['against_user_id'] as String?,
      againstUserName: json['against_user_name'] as String?,
      subjectType: (json['subject_type'] ?? 'account_platform').toString(),
      subjectId: json['subject_id'] as String?,
      disputeCategory: (json['dispute_category'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      priority: (json['priority'] ?? 'normal').toString(),
      status: (json['status'] ?? 'open').toString(),
      awaitingUserId: json['awaiting_user_id'] as String?,
      assignedAdminId: json['assigned_admin_id'] as String?,
      adminDecisionCode: json['admin_decision_code'] as String?,
      resolutionSummary: json['resolution_summary'] as String?,
      resolvedAt: json['resolved_at'] != null
          ? DateTime.tryParse(json['resolved_at'].toString())
          : null,
      closedAt: json['closed_at'] != null
          ? DateTime.tryParse(json['closed_at'].toString())
          : null,
      createdAt:
          DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      updatedAt:
          DateTime.tryParse((json['updated_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      paymentContext: rawPay is Map<String, dynamic>
          ? DisputePaymentContextModel.fromJson(rawPay)
          : null,
      events: rawEvents
          .whereType<Map<String, dynamic>>()
          .map(DisputeEventModel.fromJson)
          .toList(),
      evidenceItems: rawEvidence
          .whereType<Map<String, dynamic>>()
          .map(DisputeEvidenceModel.fromJson)
          .toList(),
    );
  }
}

class AdminDisputeOverviewModel {
  final int totalCases;
  final int openCount;
  final int underReviewCount;
  final int awaitingPartyCount;
  final int resolvedCount;
  final int rejectedCount;
  final int closedCount;
  final List<DisputeCaseModel> cases;

  const AdminDisputeOverviewModel({
    this.totalCases = 0,
    this.openCount = 0,
    this.underReviewCount = 0,
    this.awaitingPartyCount = 0,
    this.resolvedCount = 0,
    this.rejectedCount = 0,
    this.closedCount = 0,
    this.cases = const [],
  });

  factory AdminDisputeOverviewModel.fromJson(Map<String, dynamic> json) {
    final raw = json['cases'] as List<dynamic>? ?? const [];
    return AdminDisputeOverviewModel(
      totalCases: (json['total_cases'] as num?)?.toInt() ?? 0,
      openCount: (json['open_count'] as num?)?.toInt() ?? 0,
      underReviewCount: (json['under_review_count'] as num?)?.toInt() ?? 0,
      awaitingPartyCount: (json['awaiting_party_count'] as num?)?.toInt() ?? 0,
      resolvedCount: (json['resolved_count'] as num?)?.toInt() ?? 0,
      rejectedCount: (json['rejected_count'] as num?)?.toInt() ?? 0,
      closedCount: (json['closed_count'] as num?)?.toInt() ?? 0,
      cases: raw
          .whereType<Map<String, dynamic>>()
          .map(DisputeCaseModel.fromJson)
          .toList(),
    );
  }
}

class OnboardingStepDefModel {
  final String stepKey;
  final int order;
  final String title;
  final String description;
  final String actionLabel;
  final String actionRoute;
  final bool completed;

  const OnboardingStepDefModel({
    required this.stepKey,
    required this.order,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.actionRoute,
    this.completed = false,
  });

  factory OnboardingStepDefModel.fromJson(Map<String, dynamic> json) {
    return OnboardingStepDefModel(
      stepKey: (json['step_key'] ?? '').toString(),
      order: (json['order'] as num?)?.toInt() ?? 1,
      title: (json['title'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      actionLabel: (json['action_label'] ?? 'Explore').toString(),
      actionRoute: (json['action_route'] ?? 'dashboard').toString(),
      completed: (json['completed'] as bool?) ?? false,
    );
  }
}

class RoleOnboardingStateModel {
  final String role;
  final String roleTitle;
  final String? privacyNotice;
  final bool completed;
  final bool skipped;
  final int lastStepIndex;
  final int completedStepsCount;
  final int totalStepsCount;
  final int progressPercentage;
  final DateTime? onboardingCompletedAt;
  final List<OnboardingStepDefModel> steps;

  const RoleOnboardingStateModel({
    required this.role,
    required this.roleTitle,
    this.privacyNotice,
    this.completed = false,
    this.skipped = false,
    this.lastStepIndex = 0,
    this.completedStepsCount = 0,
    this.totalStepsCount = 0,
    this.progressPercentage = 0,
    this.onboardingCompletedAt,
    this.steps = const [],
  });

  factory RoleOnboardingStateModel.fromJson(Map<String, dynamic> json) {
    final rawSteps = json['steps'] as List<dynamic>? ?? const [];
    return RoleOnboardingStateModel(
      role: (json['role'] ?? 'household').toString(),
      roleTitle: (json['role_title'] ?? 'Role Onboarding').toString(),
      privacyNotice: json['privacy_notice'] as String?,
      completed: (json['completed'] as bool?) ?? false,
      skipped: (json['skipped'] as bool?) ?? false,
      lastStepIndex: (json['last_step_index'] as num?)?.toInt() ?? 0,
      completedStepsCount:
          (json['completed_steps_count'] as num?)?.toInt() ?? 0,
      totalStepsCount: (json['total_steps_count'] as num?)?.toInt() ?? 0,
      progressPercentage: (json['progress_percentage'] as num?)?.toInt() ?? 0,
      onboardingCompletedAt: json['onboarding_completed_at'] != null
          ? DateTime.tryParse(json['onboarding_completed_at'].toString())
          : null,
      steps: rawSteps
          .whereType<Map<String, dynamic>>()
          .map(OnboardingStepDefModel.fromJson)
          .toList(),
    );
  }
}
