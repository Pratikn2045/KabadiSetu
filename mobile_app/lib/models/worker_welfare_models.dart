/// Typed Dart models for Phase 7: Informal Worker Profile, Training, Safety, Welfare & Group Support.
class GroupMembershipSummaryModel {
  final String groupId;
  final String groupName;
  final String memberRole;
  final String status;

  const GroupMembershipSummaryModel({
    required this.groupId,
    required this.groupName,
    required this.memberRole,
    required this.status,
  });

  factory GroupMembershipSummaryModel.fromJson(Map<String, dynamic> json) {
    return GroupMembershipSummaryModel(
      groupId: (json['group_id'] as String?) ?? '',
      groupName: (json['group_name'] as String?) ?? 'Group',
      memberRole: (json['member_role'] as String?) ?? 'member',
      status: (json['status'] as String?) ?? 'active',
    );
  }
}

class WorkerProfileModel {
  final String id;
  final String userId;
  final String role;
  final String displayName;
  final String preferredLanguage;
  final String supportNotificationLanguage;
  final String workerType;
  final int? experienceYears;
  final List<String> workAreas;
  final List<String> workCategories;
  final List<String> skills;
  final String? cooperativeAffiliation;
  final List<GroupMembershipSummaryModel> collectorGroups;
  final bool safetyTrained;
  final DateTime? lastSafetyTrainingAt;
  final int completedCoursesCount;
  final int certificatesCount;
  final String supportStatus;

  const WorkerProfileModel({
    required this.id,
    required this.userId,
    required this.role,
    required this.displayName,
    this.preferredLanguage = 'en',
    this.supportNotificationLanguage = 'en',
    this.workerType = 'independent_collector',
    this.experienceYears,
    this.workAreas = const [],
    this.workCategories = const [],
    this.skills = const [],
    this.cooperativeAffiliation,
    this.collectorGroups = const [],
    this.safetyTrained = false,
    this.lastSafetyTrainingAt,
    this.completedCoursesCount = 0,
    this.certificatesCount = 0,
    this.supportStatus = 'standard',
  });

  factory WorkerProfileModel.fromJson(Map<String, dynamic> json) {
    List<String> strList(dynamic v) =>
        v is List ? v.map((e) => e.toString()).toList() : const [];

    return WorkerProfileModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'kabadiwala',
      displayName: (json['display_name'] as String?) ?? 'Worker',
      preferredLanguage: (json['preferred_language'] as String?) ?? 'en',
      supportNotificationLanguage:
          (json['support_notification_language'] as String?) ?? 'en',
      workerType: (json['worker_type'] as String?) ?? 'independent_collector',
      experienceYears: (json['experience_years'] as num?)?.toInt(),
      workAreas: strList(json['work_areas']),
      workCategories: strList(json['work_categories']),
      skills: strList(json['skills']),
      cooperativeAffiliation: json['cooperative_affiliation'] as String?,
      collectorGroups: json['collector_groups'] is List
          ? (json['collector_groups'] as List)
              .whereType<Map<String, dynamic>>()
              .map(GroupMembershipSummaryModel.fromJson)
              .toList()
          : const [],
      safetyTrained: (json['safety_trained'] as bool?) ?? false,
      lastSafetyTrainingAt: json['last_safety_training_at'] is String
          ? DateTime.tryParse(json['last_safety_training_at'] as String)
          : null,
      completedCoursesCount:
          (json['completed_courses_count'] as num?)?.toInt() ?? 0,
      certificatesCount: (json['certificates_count'] as num?)?.toInt() ?? 0,
      supportStatus: (json['support_status'] as String?) ?? 'standard',
    );
  }
}

class TrainingEnrollmentModel {
  final String id;
  final String courseId;
  final String status;
  final List<String> completedLessonIds;
  final int progressPct;
  final int? quizScorePct;
  final bool quizPassed;
  final int quizAttempts;
  final DateTime? completedAt;

  const TrainingEnrollmentModel({
    required this.id,
    required this.courseId,
    required this.status,
    this.completedLessonIds = const [],
    this.progressPct = 0,
    this.quizScorePct,
    this.quizPassed = false,
    this.quizAttempts = 0,
    this.completedAt,
  });

  factory TrainingEnrollmentModel.fromJson(Map<String, dynamic> json) {
    return TrainingEnrollmentModel(
      id: (json['id'] as String?) ?? '',
      courseId: (json['course_id'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'enrolled',
      completedLessonIds: json['completed_lesson_ids'] is List
          ? (json['completed_lesson_ids'] as List)
              .map((e) => e.toString())
              .toList()
          : const [],
      progressPct: (json['progress_pct'] as num?)?.toInt() ?? 0,
      quizScorePct: (json['quiz_score_pct'] as num?)?.toInt(),
      quizPassed: (json['quiz_passed'] as bool?) ?? false,
      quizAttempts: (json['quiz_attempts'] as num?)?.toInt() ?? 0,
      completedAt: json['completed_at'] is String
          ? DateTime.tryParse(json['completed_at'] as String)
          : null,
    );
  }
}

class TrainingLessonModel {
  final String id;
  final int orderIndex;
  final String lessonType;
  final String titleEn;
  final String? titleHi;
  final String? titleMr;
  final String contentEn;
  final String? contentHi;
  final String? contentMr;
  final String? mediaReference;

  const TrainingLessonModel({
    required this.id,
    required this.orderIndex,
    required this.lessonType,
    required this.titleEn,
    this.titleHi,
    this.titleMr,
    required this.contentEn,
    this.contentHi,
    this.contentMr,
    this.mediaReference,
  });

  String titleFor(String lang) => switch (lang) {
        'hi' => (titleHi != null && titleHi!.isNotEmpty) ? titleHi! : titleEn,
        'mr' => (titleMr != null && titleMr!.isNotEmpty) ? titleMr! : titleEn,
        _ => titleEn,
      };

  String contentFor(String lang) => switch (lang) {
        'hi' =>
          (contentHi != null && contentHi!.isNotEmpty) ? contentHi! : contentEn,
        'mr' =>
          (contentMr != null && contentMr!.isNotEmpty) ? contentMr! : contentEn,
        _ => contentEn,
      };

  factory TrainingLessonModel.fromJson(Map<String, dynamic> json) {
    return TrainingLessonModel(
      id: (json['id'] as String?) ?? '',
      orderIndex: (json['order_index'] as num?)?.toInt() ?? 0,
      lessonType: (json['lesson_type'] as String?) ?? 'text',
      titleEn: (json['title_en'] as String?) ?? '',
      titleHi: json['title_hi'] as String?,
      titleMr: json['title_mr'] as String?,
      contentEn: (json['content_en'] as String?) ?? '',
      contentHi: json['content_hi'] as String?,
      contentMr: json['content_mr'] as String?,
      mediaReference: json['media_reference'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'order_index': orderIndex,
        'lesson_type': lessonType,
        'title_en': titleEn,
        'title_hi': titleHi,
        'title_mr': titleMr,
        'content_en': contentEn,
        'content_hi': contentHi,
        'content_mr': contentMr,
        'media_reference': mediaReference,
      };
}

class QuizQuestionPublicModel {
  final String questionId;
  final String promptEn;
  final String? promptHi;
  final String? promptMr;
  final List<String> optionsEn;
  final List<String>? optionsHi;
  final List<String>? optionsMr;

  const QuizQuestionPublicModel({
    required this.questionId,
    required this.promptEn,
    this.promptHi,
    this.promptMr,
    this.optionsEn = const [],
    this.optionsHi,
    this.optionsMr,
  });

  String promptFor(String lang) => switch (lang) {
        'hi' =>
          (promptHi != null && promptHi!.isNotEmpty) ? promptHi! : promptEn,
        'mr' =>
          (promptMr != null && promptMr!.isNotEmpty) ? promptMr! : promptEn,
        _ => promptEn,
      };

  List<String> optionsFor(String lang) => switch (lang) {
        'hi' => (optionsHi != null && optionsHi!.isNotEmpty)
            ? optionsHi!
            : optionsEn,
        'mr' => (optionsMr != null && optionsMr!.isNotEmpty)
            ? optionsMr!
            : optionsEn,
        _ => optionsEn,
      };

  factory QuizQuestionPublicModel.fromJson(Map<String, dynamic> json) {
    List<String>? optStrList(dynamic v) =>
        v is List ? v.map((e) => e.toString()).toList() : null;
    return QuizQuestionPublicModel(
      questionId: (json['question_id'] as String?) ?? '',
      promptEn: (json['prompt_en'] as String?) ?? '',
      promptHi: json['prompt_hi'] as String?,
      promptMr: json['prompt_mr'] as String?,
      optionsEn: optStrList(json['options_en']) ?? const [],
      optionsHi: optStrList(json['options_hi']),
      optionsMr: optStrList(json['options_mr']),
    );
  }

  Map<String, dynamic> toJson() => {
        'question_id': questionId,
        'prompt_en': promptEn,
        'prompt_hi': promptHi,
        'prompt_mr': promptMr,
        'options_en': optionsEn,
        'options_hi': optionsHi,
        'options_mr': optionsMr,
      };
}

class TrainingCourseSummaryModel {
  final String id;
  final String slug;
  final String category;
  final String level;
  final String audienceRole;
  final String titleEn;
  final String? titleHi;
  final String? titleMr;
  final String summaryEn;
  final String? summaryHi;
  final String? summaryMr;
  final List<String> objectives;
  final int estimatedMinutes;
  final int passScorePct;
  final bool offlineCacheable;
  final int lessonsCount;
  final int quizCount;
  final TrainingEnrollmentModel? enrollment;

  const TrainingCourseSummaryModel({
    required this.id,
    required this.slug,
    required this.category,
    required this.level,
    this.audienceRole = 'all_workers',
    required this.titleEn,
    this.titleHi,
    this.titleMr,
    required this.summaryEn,
    this.summaryHi,
    this.summaryMr,
    this.objectives = const [],
    this.estimatedMinutes = 15,
    this.passScorePct = 70,
    this.offlineCacheable = true,
    this.lessonsCount = 0,
    this.quizCount = 0,
    this.enrollment,
  });

  String titleFor(String lang) => switch (lang) {
        'hi' => (titleHi != null && titleHi!.isNotEmpty) ? titleHi! : titleEn,
        'mr' => (titleMr != null && titleMr!.isNotEmpty) ? titleMr! : titleEn,
        _ => titleEn,
      };

  String summaryFor(String lang) => switch (lang) {
        'hi' =>
          (summaryHi != null && summaryHi!.isNotEmpty) ? summaryHi! : summaryEn,
        'mr' =>
          (summaryMr != null && summaryMr!.isNotEmpty) ? summaryMr! : summaryEn,
        _ => summaryEn,
      };

  factory TrainingCourseSummaryModel.fromJson(Map<String, dynamic> json) {
    return TrainingCourseSummaryModel(
      id: (json['id'] as String?) ?? '',
      slug: (json['slug'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'waste_segregation',
      level: (json['level'] as String?) ?? 'beginner',
      audienceRole: (json['audience_role'] as String?) ?? 'all_workers',
      titleEn: (json['title_en'] as String?) ?? '',
      titleHi: json['title_hi'] as String?,
      titleMr: json['title_mr'] as String?,
      summaryEn: (json['summary_en'] as String?) ?? '',
      summaryHi: json['summary_hi'] as String?,
      summaryMr: json['summary_mr'] as String?,
      objectives: json['objectives'] is List
          ? (json['objectives'] as List).map((e) => e.toString()).toList()
          : const [],
      estimatedMinutes: (json['estimated_minutes'] as num?)?.toInt() ?? 15,
      passScorePct: (json['pass_score_pct'] as num?)?.toInt() ?? 70,
      offlineCacheable: (json['offline_cacheable'] as bool?) ?? true,
      lessonsCount: (json['lessons_count'] as num?)?.toInt() ?? 0,
      quizCount: (json['quiz_count'] as num?)?.toInt() ?? 0,
      enrollment: json['enrollment'] is Map<String, dynamic>
          ? TrainingEnrollmentModel.fromJson(
              json['enrollment'] as Map<String, dynamic>,
            )
          : null,
    );
  }
}

class TrainingCourseDetailModel extends TrainingCourseSummaryModel {
  final List<TrainingLessonModel> lessons;
  final List<QuizQuestionPublicModel> quizQuestions;

  const TrainingCourseDetailModel({
    required super.id,
    required super.slug,
    required super.category,
    required super.level,
    super.audienceRole,
    required super.titleEn,
    super.titleHi,
    super.titleMr,
    required super.summaryEn,
    super.summaryHi,
    super.summaryMr,
    super.objectives,
    super.estimatedMinutes,
    super.passScorePct,
    super.offlineCacheable,
    super.lessonsCount,
    super.quizCount,
    super.enrollment,
    this.lessons = const [],
    this.quizQuestions = const [],
  });

  factory TrainingCourseDetailModel.fromJson(Map<String, dynamic> json) {
    final s = TrainingCourseSummaryModel.fromJson(json);
    return TrainingCourseDetailModel(
      id: s.id,
      slug: s.slug,
      category: s.category,
      level: s.level,
      audienceRole: s.audienceRole,
      titleEn: s.titleEn,
      titleHi: s.titleHi,
      titleMr: s.titleMr,
      summaryEn: s.summaryEn,
      summaryHi: s.summaryHi,
      summaryMr: s.summaryMr,
      objectives: s.objectives,
      estimatedMinutes: s.estimatedMinutes,
      passScorePct: s.passScorePct,
      offlineCacheable: s.offlineCacheable,
      lessonsCount: s.lessonsCount,
      quizCount: s.quizCount,
      enrollment: s.enrollment,
      lessons: json['lessons'] is List
          ? (json['lessons'] as List)
              .whereType<Map<String, dynamic>>()
              .map(TrainingLessonModel.fromJson)
              .toList()
          : const [],
      quizQuestions: json['quiz_questions'] is List
          ? (json['quiz_questions'] as List)
              .whereType<Map<String, dynamic>>()
              .map(QuizQuestionPublicModel.fromJson)
              .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'slug': slug,
        'category': category,
        'level': level,
        'audience_role': audienceRole,
        'title_en': titleEn,
        'title_hi': titleHi,
        'title_mr': titleMr,
        'summary_en': summaryEn,
        'summary_hi': summaryHi,
        'summary_mr': summaryMr,
        'objectives': objectives,
        'estimated_minutes': estimatedMinutes,
        'pass_score_pct': passScorePct,
        'offline_cacheable': offlineCacheable,
        'lessons_count': lessonsCount,
        'quiz_count': quizCount,
        'lessons': lessons.map((l) => l.toJson()).toList(),
        'quiz_questions': quizQuestions.map((q) => q.toJson()).toList(),
      };
}

class TrainingCertificateModel {
  final String id;
  final String certificateCode;
  final String courseId;
  final String courseTitleEn;
  final String holderName;
  final int scorePct;
  final DateTime issuedAt;

  const TrainingCertificateModel({
    required this.id,
    required this.certificateCode,
    required this.courseId,
    required this.courseTitleEn,
    required this.holderName,
    required this.scorePct,
    required this.issuedAt,
  });

  factory TrainingCertificateModel.fromJson(Map<String, dynamic> json) {
    return TrainingCertificateModel(
      id: (json['id'] as String?) ?? '',
      certificateCode: (json['certificate_code'] as String?) ?? '',
      courseId: (json['course_id'] as String?) ?? '',
      courseTitleEn: (json['course_title_en'] as String?) ?? '',
      holderName: (json['holder_name'] as String?) ?? '',
      scorePct: (json['score_pct'] as num?)?.toInt() ?? 0,
      issuedAt: DateTime.tryParse((json['issued_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

class QuizSubmitResultModel {
  final TrainingEnrollmentModel enrollment;
  final int scorePct;
  final bool passed;
  final int passScorePct;
  final bool allLessonsCompleted;
  final TrainingCertificateModel? certificate;
  final String message;

  const QuizSubmitResultModel({
    required this.enrollment,
    required this.scorePct,
    required this.passed,
    required this.passScorePct,
    required this.allLessonsCompleted,
    this.certificate,
    required this.message,
  });

  factory QuizSubmitResultModel.fromJson(Map<String, dynamic> json) {
    return QuizSubmitResultModel(
      enrollment: TrainingEnrollmentModel.fromJson(
        (json['enrollment'] as Map<String, dynamic>?) ?? const {},
      ),
      scorePct: (json['score_pct'] as num?)?.toInt() ?? 0,
      passed: (json['passed'] as bool?) ?? false,
      passScorePct: (json['pass_score_pct'] as num?)?.toInt() ?? 70,
      allLessonsCompleted: (json['all_lessons_completed'] as bool?) ?? false,
      certificate: json['certificate'] is Map<String, dynamic>
          ? TrainingCertificateModel.fromJson(
              json['certificate'] as Map<String, dynamic>,
            )
          : null,
      message: (json['message'] as String?) ?? '',
    );
  }
}

class SafetyGuideModel {
  final String id;
  final String category;
  final String titleEn;
  final String? titleHi;
  final String? titleMr;
  final String bodyEn;
  final String? bodyHi;
  final String? bodyMr;
  final List<String> ppeItems;
  final String emergencyNoticeEn;
  final String? emergencyNoticeHi;
  final String? emergencyNoticeMr;

  const SafetyGuideModel({
    required this.id,
    required this.category,
    required this.titleEn,
    this.titleHi,
    this.titleMr,
    required this.bodyEn,
    this.bodyHi,
    this.bodyMr,
    this.ppeItems = const [],
    required this.emergencyNoticeEn,
    this.emergencyNoticeHi,
    this.emergencyNoticeMr,
  });

  String titleFor(String lang) => switch (lang) {
        'hi' => (titleHi != null && titleHi!.isNotEmpty) ? titleHi! : titleEn,
        'mr' => (titleMr != null && titleMr!.isNotEmpty) ? titleMr! : titleEn,
        _ => titleEn,
      };

  String bodyFor(String lang) => switch (lang) {
        'hi' => (bodyHi != null && bodyHi!.isNotEmpty) ? bodyHi! : bodyEn,
        'mr' => (bodyMr != null && bodyMr!.isNotEmpty) ? bodyMr! : bodyEn,
        _ => bodyEn,
      };

  String noticeFor(String lang) => switch (lang) {
        'hi' => (emergencyNoticeHi != null && emergencyNoticeHi!.isNotEmpty)
            ? emergencyNoticeHi!
            : emergencyNoticeEn,
        'mr' => (emergencyNoticeMr != null && emergencyNoticeMr!.isNotEmpty)
            ? emergencyNoticeMr!
            : emergencyNoticeEn,
        _ => emergencyNoticeEn,
      };

  factory SafetyGuideModel.fromJson(Map<String, dynamic> json) {
    return SafetyGuideModel(
      id: (json['id'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'ppe',
      titleEn: (json['title_en'] as String?) ?? '',
      titleHi: json['title_hi'] as String?,
      titleMr: json['title_mr'] as String?,
      bodyEn: (json['body_en'] as String?) ?? '',
      bodyHi: json['body_hi'] as String?,
      bodyMr: json['body_mr'] as String?,
      ppeItems: json['ppe_items'] is List
          ? (json['ppe_items'] as List).map((e) => e.toString()).toList()
          : const [],
      emergencyNoticeEn: (json['emergency_notice_en'] as String?) ?? '',
      emergencyNoticeHi: json['emergency_notice_hi'] as String?,
      emergencyNoticeMr: json['emergency_notice_mr'] as String?,
    );
  }
}

class SafetyChecklistModel {
  final String id;
  final String checkDate;
  final bool glovesAvailable;
  final bool protectiveFootwear;
  final bool maskAvailable;
  final bool sharpObjectsChecked;
  final bool batteriesEwasteSeparated;
  final bool hazardousMaterialsIsolated;
  final bool safeStorageTransport;
  final int completedItemsCount;
  final int totalItemsCount;
  final String? notes;

  const SafetyChecklistModel({
    required this.id,
    required this.checkDate,
    this.glovesAvailable = false,
    this.protectiveFootwear = false,
    this.maskAvailable = false,
    this.sharpObjectsChecked = false,
    this.batteriesEwasteSeparated = false,
    this.hazardousMaterialsIsolated = false,
    this.safeStorageTransport = false,
    this.completedItemsCount = 0,
    this.totalItemsCount = 7,
    this.notes,
  });

  factory SafetyChecklistModel.fromJson(Map<String, dynamic> json) {
    return SafetyChecklistModel(
      id: (json['id'] as String?) ?? '',
      checkDate: (json['check_date'] as String?) ?? '',
      glovesAvailable: (json['gloves_available'] as bool?) ?? false,
      protectiveFootwear: (json['protective_footwear'] as bool?) ?? false,
      maskAvailable: (json['mask_available'] as bool?) ?? false,
      sharpObjectsChecked: (json['sharp_objects_checked'] as bool?) ?? false,
      batteriesEwasteSeparated:
          (json['batteries_ewaste_separated'] as bool?) ?? false,
      hazardousMaterialsIsolated:
          (json['hazardous_materials_isolated'] as bool?) ?? false,
      safeStorageTransport:
          (json['safe_storage_transport'] as bool?) ?? false,
      completedItemsCount:
          (json['completed_items_count'] as num?)?.toInt() ?? 0,
      totalItemsCount: (json['total_items_count'] as num?)?.toInt() ?? 7,
      notes: json['notes'] as String?,
    );
  }
}

class SafetyIncidentModel {
  final String id;
  final String hazardCategory;
  final String reportType;
  final DateTime occurredAt;
  final String? approxWorkArea;
  final String description;
  final bool hasEvidence;
  final String status;
  final String? adminReviewNotes;
  final String emergencyDisclaimer;

  const SafetyIncidentModel({
    required this.id,
    required this.hazardCategory,
    required this.reportType,
    required this.occurredAt,
    this.approxWorkArea,
    required this.description,
    this.hasEvidence = false,
    required this.status,
    this.adminReviewNotes,
    this.emergencyDisclaimer = '',
  });

  factory SafetyIncidentModel.fromJson(Map<String, dynamic> json) {
    return SafetyIncidentModel(
      id: (json['id'] as String?) ?? '',
      hazardCategory: (json['hazard_category'] as String?) ?? 'other',
      reportType: (json['report_type'] as String?) ?? 'near_miss',
      occurredAt: DateTime.tryParse((json['occurred_at'] as String?) ?? '') ??
          DateTime.now(),
      approxWorkArea: json['approx_work_area'] as String?,
      description: (json['description'] as String?) ?? '',
      hasEvidence: (json['has_evidence'] as bool?) ?? false,
      status: (json['status'] as String?) ?? 'reported',
      adminReviewNotes: json['admin_review_notes'] as String?,
      emergencyDisclaimer: (json['emergency_disclaimer'] as String?) ?? '',
    );
  }
}

class WelfareSchemeModel {
  final String id;
  final String schemeName;
  final String issuingAuthority;
  final String category;
  final String description;
  final String stateApplicability;
  final String intendedBeneficiaries;
  final String eligibilitySummary;
  final List<String> requiredDocuments;
  final String? officialApplicationUrl;
  final String officialInfoUrl;
  final String sourceAuthority;
  final DateTime? sourceVerificationDate;
  final String? expiryDate;
  final String status;
  final bool isExpired;
  final bool isVerified;
  final String? warningBanner;
  final String relevanceAdvisory;
  final bool isSaved;

  const WelfareSchemeModel({
    required this.id,
    required this.schemeName,
    required this.issuingAuthority,
    required this.category,
    required this.description,
    required this.stateApplicability,
    required this.intendedBeneficiaries,
    required this.eligibilitySummary,
    this.requiredDocuments = const [],
    this.officialApplicationUrl,
    required this.officialInfoUrl,
    required this.sourceAuthority,
    this.sourceVerificationDate,
    this.expiryDate,
    required this.status,
    this.isExpired = false,
    this.isVerified = false,
    this.warningBanner,
    this.relevanceAdvisory = '',
    this.isSaved = false,
  });

  factory WelfareSchemeModel.fromJson(Map<String, dynamic> json) {
    return WelfareSchemeModel(
      id: (json['id'] as String?) ?? '',
      schemeName: (json['scheme_name'] as String?) ?? '',
      issuingAuthority: (json['issuing_authority'] as String?) ?? '',
      category: (json['category'] as String?) ?? 'worker_identity',
      description: (json['description'] as String?) ?? '',
      stateApplicability: (json['state_applicability'] as String?) ?? 'India',
      intendedBeneficiaries: (json['intended_beneficiaries'] as String?) ?? '',
      eligibilitySummary: (json['eligibility_summary'] as String?) ?? '',
      requiredDocuments: json['required_documents'] is List
          ? (json['required_documents'] as List)
              .map((e) => e.toString())
              .toList()
          : const [],
      officialApplicationUrl: json['official_application_url'] as String?,
      officialInfoUrl: (json['official_info_url'] as String?) ?? '',
      sourceAuthority: (json['source_authority'] as String?) ?? '',
      sourceVerificationDate: json['source_verification_date'] is String
          ? DateTime.tryParse(json['source_verification_date'] as String)
          : null,
      expiryDate: json['expiry_date'] as String?,
      status: (json['status'] as String?) ?? 'verification_required',
      isExpired: (json['is_expired'] as bool?) ?? false,
      isVerified: (json['is_verified'] as bool?) ?? false,
      warningBanner: json['warning_banner'] as String?,
      relevanceAdvisory: (json['relevance_advisory'] as String?) ?? '',
      isSaved: (json['is_saved'] as bool?) ?? false,
    );
  }
}

class WorkerSupportRequestModel {
  final String id;
  final String userId;
  final String requestCategory;
  final String? relatedSchemeId;
  final String preferredLanguage;
  final String subject;
  final String description;
  final String status;
  final String? assignedContact;
  final String? referralDetail;
  final String? resolutionSummary;
  final String? userVisibleNotes;
  final String? workerName;
  final String? internalAdminNotes;
  final DateTime updatedAt;

  const WorkerSupportRequestModel({
    required this.id,
    required this.userId,
    required this.requestCategory,
    this.relatedSchemeId,
    this.preferredLanguage = 'en',
    required this.subject,
    required this.description,
    required this.status,
    this.assignedContact,
    this.referralDetail,
    this.resolutionSummary,
    this.userVisibleNotes,
    this.workerName,
    this.internalAdminNotes,
    required this.updatedAt,
  });

  factory WorkerSupportRequestModel.fromJson(Map<String, dynamic> json) {
    return WorkerSupportRequestModel(
      id: (json['id'] as String?) ?? '',
      userId: (json['user_id'] as String?) ?? '',
      requestCategory: (json['request_category'] as String?) ?? 'approved_other',
      relatedSchemeId: json['related_scheme_id'] as String?,
      preferredLanguage: (json['preferred_language'] as String?) ?? 'en',
      subject: (json['subject'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'submitted',
      assignedContact: json['assigned_contact'] as String?,
      referralDetail: json['referral_detail'] as String?,
      resolutionSummary: json['resolution_summary'] as String?,
      userVisibleNotes: json['user_visible_notes'] as String?,
      workerName: json['worker_name'] as String?,
      internalAdminNotes: json['internal_admin_notes'] as String?,
      updatedAt: DateTime.tryParse((json['updated_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

class GroupInitiativeModel {
  final String id;
  final String groupId;
  final String? groupName;
  final String? courseId;
  final String initiativeType;
  final String title;
  final String? description;
  final DateTime? scheduledFor;
  final bool adminReviewed;
  final int attendanceCount;
  final bool attendedByMe;

  const GroupInitiativeModel({
    required this.id,
    required this.groupId,
    this.groupName,
    this.courseId,
    required this.initiativeType,
    required this.title,
    this.description,
    this.scheduledFor,
    this.adminReviewed = false,
    this.attendanceCount = 0,
    this.attendedByMe = false,
  });

  factory GroupInitiativeModel.fromJson(Map<String, dynamic> json) {
    return GroupInitiativeModel(
      id: (json['id'] as String?) ?? '',
      groupId: (json['group_id'] as String?) ?? '',
      groupName: json['group_name'] as String?,
      courseId: json['course_id'] as String?,
      initiativeType: (json['initiative_type'] as String?) ?? 'group_training',
      title: (json['title'] as String?) ?? '',
      description: json['description'] as String?,
      scheduledFor: json['scheduled_for'] is String
          ? DateTime.tryParse(json['scheduled_for'] as String)
          : null,
      adminReviewed: (json['admin_reviewed'] as bool?) ?? false,
      attendanceCount: (json['attendance_count'] as num?)?.toInt() ?? 0,
      attendedByMe: (json['attended_by_me'] as bool?) ?? false,
    );
  }
}

class ProgrammeAnalyticsModel {
  final int enrolledWorkersCount;
  final int totalEnrollments;
  final int completedEnrollments;
  final double completionRatePct;
  final int certificatesIssued;
  final int safetyChecklistsLogged;
  final int safetyTrainedWorkers;
  final int reportedIncidentsCount;
  final int verifiedActiveSchemesCount;
  final int savedSchemesCount;
  final int groupInitiativesCount;
  final Map<String, int> supportRequestsByStatus;

  const ProgrammeAnalyticsModel({
    this.enrolledWorkersCount = 0,
    this.totalEnrollments = 0,
    this.completedEnrollments = 0,
    this.completionRatePct = 0.0,
    this.certificatesIssued = 0,
    this.safetyChecklistsLogged = 0,
    this.safetyTrainedWorkers = 0,
    this.reportedIncidentsCount = 0,
    this.verifiedActiveSchemesCount = 0,
    this.savedSchemesCount = 0,
    this.groupInitiativesCount = 0,
    this.supportRequestsByStatus = const {},
  });

  factory ProgrammeAnalyticsModel.fromJson(Map<String, dynamic> json) {
    final rawSupport = json['support_requests_by_status'];
    final supportMap = <String, int>{};
    if (rawSupport is Map) {
      rawSupport.forEach((k, v) {
        if (v is num) supportMap[k.toString()] = v.toInt();
      });
    }
    return ProgrammeAnalyticsModel(
      enrolledWorkersCount:
          (json['enrolled_workers_count'] as num?)?.toInt() ?? 0,
      totalEnrollments: (json['total_enrollments'] as num?)?.toInt() ?? 0,
      completedEnrollments:
          (json['completed_enrollments'] as num?)?.toInt() ?? 0,
      completionRatePct:
          (json['completion_rate_pct'] as num?)?.toDouble() ?? 0.0,
      certificatesIssued: (json['certificates_issued'] as num?)?.toInt() ?? 0,
      safetyChecklistsLogged:
          (json['safety_checklists_logged'] as num?)?.toInt() ?? 0,
      safetyTrainedWorkers:
          (json['safety_trained_workers'] as num?)?.toInt() ?? 0,
      reportedIncidentsCount:
          (json['reported_incidents_count'] as num?)?.toInt() ?? 0,
      verifiedActiveSchemesCount:
          (json['verified_active_schemes_count'] as num?)?.toInt() ?? 0,
      savedSchemesCount: (json['saved_schemes_count'] as num?)?.toInt() ?? 0,
      groupInitiativesCount:
          (json['group_initiatives_count'] as num?)?.toInt() ?? 0,
      supportRequestsByStatus: supportMap,
    );
  }
}
