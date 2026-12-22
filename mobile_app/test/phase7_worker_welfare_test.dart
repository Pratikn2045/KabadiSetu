import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_app/core/theme/app_theme.dart';
import 'package:mobile_app/models/worker_welfare_models.dart';
import 'package:mobile_app/screens/admin/admin_worker_programme_tab.dart';
import 'package:mobile_app/screens/home/home_screen.dart';
import 'package:mobile_app/screens/worker_welfare/worker_hub_screen.dart';
import 'package:mobile_app/services/auth_service.dart';
import 'package:mobile_app/services/ecosystem_service.dart';
import 'package:mobile_app/services/worker_welfare_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWelfareClient implements WorkerWelfareClient {
  bool checklistSubmitted = false;
  final Set<String> cached = {};
  Map<String, dynamic>? updatedProfilePayload;

  static const _sampleCourseDetail = TrainingCourseDetailModel(
    id: 'course-1',
    slug: 'ppe-and-safe-scrap-handling',
    category: 'ppe',
    level: 'beginner',
    titleEn: 'PPE & Safe Handling',
    titleHi: 'पीपीई और सुरक्षित हैंडलिंग',
    titleMr: 'पीपीई व सुरक्षित हाताळणी',
    summaryEn: 'Wear gloves and shoes while sorting.',
    summaryHi: 'दस्ताने और जूते पहनें।',
    summaryMr: 'हातमोजे आणि बूट वापरा.',
    estimatedMinutes: 15,
    passScorePct: 70,
    offlineCacheable: true,
    lessonsCount: 1,
    quizCount: 1,
    lessons: [
      TrainingLessonModel(
        id: 'l-1',
        orderIndex: 0,
        lessonType: 'image_guide',
        titleEn: 'Gloves Check',
        titleHi: 'दस्ताने जांच',
        titleMr: 'हातमोजे तपासणी',
        contentEn: 'Inspect gloves before sorting glass.',
        contentHi: 'कांच से पहले दस्ताने जांचें।',
        contentMr: 'काच निवडण्यापूर्वी हातमोजे तपासा.',
      ),
    ],
    quizQuestions: [
      QuizQuestionPublicModel(
        questionId: 'q1',
        promptEn: 'What PPE protects hands?',
        optionsEn: ['Cut-resistant gloves', 'Bare hands'],
      ),
    ],
  );

  @override
  Future<void> cacheCourseOffline(TrainingCourseDetailModel course) async {
    cached.add(course.id);
  }

  @override
  Future<TrainingCourseDetailModel?> loadCachedCourseOffline(
    String courseId,
  ) async {
    return cached.contains(courseId) ? _sampleCourseDetail : null;
  }

  @override
  Future<Set<String>> listOfflineCachedCourseIds() async => Set.of(cached);

  @override
  Future<TrainingEnrollmentModel> completeLesson(
    String courseId,
    String lessonId,
  ) async =>
      TrainingEnrollmentModel(
        id: 'enr-1',
        courseId: courseId,
        status: 'in_progress',
        completedLessonIds: [lessonId],
        progressPct: 70,
      );

  @override
  Future<GroupInitiativeModel> createGroupInitiative(
    Map<String, dynamic> payload,
  ) async =>
      GroupInitiativeModel(
        id: 'gi-1',
        groupId: 'grp-1',
        groupName: 'Pune Sahakari',
        initiativeType: 'safety_awareness',
        title: (payload['title'] as String?) ?? 'Workshop',
      );

  @override
  Future<WorkerSupportRequestModel> createSupportRequest(
    Map<String, dynamic> payload,
  ) async =>
      WorkerSupportRequestModel(
        id: 'sup-1',
        userId: 'u1',
        requestCategory: 'scheme_information',
        subject: (payload['subject'] as String?) ?? 'Help',
        description: (payload['description'] as String?) ?? 'Need help',
        status: 'submitted',
        updatedAt: DateTime.utc(2026, 12, 21),
      );

  @override
  Future<TrainingEnrollmentModel> enrollCourse(String courseId) async =>
      TrainingEnrollmentModel(
        id: 'enr-1',
        courseId: courseId,
        status: 'enrolled',
      );

  @override
  Future<List<TrainingCertificateModel>> fetchCertificates() async => const [];

  @override
  Future<TrainingCourseDetailModel> fetchCourseDetail(String courseId) async =>
      _sampleCourseDetail;

  @override
  Future<List<TrainingCourseSummaryModel>> fetchCourses({
    String? category,
    String? level,
  }) async =>
      [_sampleCourseDetail];

  @override
  Future<List<GroupInitiativeModel>> fetchGroupInitiatives({
    String? groupId,
  }) async =>
      const [];

  @override
  Future<List<SafetyIncidentModel>> fetchIncidents() async => const [];

  @override
  Future<List<SafetyChecklistModel>> fetchMyChecklists() async => const [];

  @override
  Future<List<WorkerSupportRequestModel>> fetchMySupportRequests() async =>
      const [];

  @override
  Future<WorkerProfileModel> fetchProfile() async => const WorkerProfileModel(
        id: 'wp-1',
        userId: 'user-col',
        role: 'kabadiwala',
        displayName: 'Ramesh Collector',
        preferredLanguage: 'en',
        workerType: 'door_to_door_collector',
        experienceYears: 6,
        workAreas: ['Swargate'],
        skills: ['PET Sorting'],
        collectorGroups: [
          GroupMembershipSummaryModel(
            groupId: 'grp-1',
            groupName: 'Pune Sahakari',
            memberRole: 'member',
            status: 'active',
          ),
        ],
        safetyTrained: false,
      );

  @override
  Future<List<SafetyGuideModel>> fetchSafetyGuides() async => const [
        SafetyGuideModel(
          id: 'sg-1',
          category: 'ppe',
          titleEn: 'PPE Safety Guide',
          titleHi: 'पीपीई सुरक्षा',
          titleMr: 'पीपीई सुरक्षा मार्गदर्शक',
          bodyEn: 'Wear heavy gloves and shoes.',
          bodyHi: 'दस्ताने और जूते पहनें।',
          bodyMr: 'हातमोजे आणि बूट वापरा.',
          ppeItems: ['Cut-resistant gloves', 'Closed footwear'],
          emergencyNoticeEn: 'Call 112 / 108 in emergencies.',
        ),
      ];

  @override
  Future<List<WelfareSchemeModel>> fetchSchemes({
    String? category,
    String? search,
    bool savedOnly = false,
    bool includeUnverified = false,
  }) async =>
      const [
        WelfareSchemeModel(
          id: 'sch-1',
          schemeName: 'e-Shram Unorganised Worker Portal',
          issuingAuthority: 'Ministry of Labour and Employment',
          category: 'worker_identity',
          description: 'Official national registration portal for unorganised sector workers.',
          stateApplicability: 'All India',
          intendedBeneficiaries: 'Unorganised workers',
          eligibilitySummary: 'Verify criteria directly at eshram.gov.in.',
          officialInfoUrl: 'https://eshram.gov.in/',
          sourceAuthority: 'eshram.gov.in',
          status: 'active',
          isVerified: true,
          relevanceAdvisory:
              'Potentially relevant — verify exact eligibility with the issuing authority before applying.',
        ),
      ];

  @override
  Future<GroupInitiativeModel> markGroupAttendance(String initiativeId) async =>
      GroupInitiativeModel(
        id: initiativeId,
        groupId: 'grp-1',
        initiativeType: 'group_training',
        title: 'Session',
        attendanceCount: 1,
        attendedByMe: true,
      );

  @override
  Future<SafetyIncidentModel> reportIncident({
    required String hazardCategory,
    required String reportType,
    required String description,
    String? approxWorkArea,
  }) async =>
      SafetyIncidentModel(
        id: 'inc-1',
        hazardCategory: hazardCategory,
        reportType: reportType,
        occurredAt: DateTime.utc(2026, 12, 21),
        description: description,
        status: 'reported',
      );

  @override
  Future<SafetyChecklistModel> submitSafetyChecklist(
    Map<String, dynamic> payload,
  ) async {
    checklistSubmitted = true;
    return const SafetyChecklistModel(
      id: 'chk-1',
      checkDate: '2026-12-21',
      completedItemsCount: 6,
    );
  }

  @override
  Future<QuizSubmitResultModel> submitQuiz(
    String courseId,
    Map<String, int> answers,
  ) async =>
      const QuizSubmitResultModel(
        enrollment: TrainingEnrollmentModel(
          id: 'enr-1',
          courseId: 'course-1',
          status: 'completed',
          progressPct: 100,
          quizPassed: true,
        ),
        scorePct: 100,
        passed: true,
        passScorePct: 70,
        allLessonsCompleted: true,
        message: 'Completed!',
      );

  @override
  Future<WelfareSchemeModel> toggleSaveScheme(String schemeId) async =>
      (await fetchSchemes()).first;

  @override
  Future<WorkerProfileModel> updateProfile(Map<String, dynamic> payload) async {
    updatedProfilePayload = payload;
    return fetchProfile();
  }

  @override
  Future<ProgrammeAnalyticsModel> fetchAdminAnalytics() async =>
      const ProgrammeAnalyticsModel(
        enrolledWorkersCount: 4,
        totalEnrollments: 6,
        completedEnrollments: 5,
        completionRatePct: 83.3,
        certificatesIssued: 5,
        safetyChecklistsLogged: 9,
        safetyTrainedWorkers: 3,
        reportedIncidentsCount: 1,
        verifiedActiveSchemesCount: 2,
        groupInitiativesCount: 2,
      );

  @override
  Future<List<WorkerSupportRequestModel>> fetchAdminSupportRequests() async =>
      const [];

  @override
  Future<SafetyIncidentModel> adminReviewIncident(
    String incidentId,
    Map<String, dynamic> payload,
  ) async =>
      throw UnimplementedError();

  @override
  Future<GroupInitiativeModel> adminReviewInitiative(
    String initiativeId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<WorkerSupportRequestModel> adminUpdateSupportRequest(
    String requestId,
    Map<String, dynamic> payload,
  ) async =>
      throw UnimplementedError();

  @override
  Future<WelfareSchemeModel> adminUpsertScheme(
    Map<String, dynamic> payload, {
    String? schemeId,
  }) async =>
      (await fetchSchemes()).first;
}

Future<void> _signInAs(String role) async {
  AuthService.instance.setHttpClientForTest(
    MockClient((_) async => http.Response(
          jsonEncode({
            'access_token': 'tok-$role',
            'refresh_token': 'ref-$role',
            'user': {
              'id': 'u-$role',
              'full_name': 'Test $role',
              'email': '$role@kabadisetu.in',
              'role': role,
              'city': 'Pune',
            },
          }),
          200,
        )),
  );
  await AuthService.instance.signIn(
    emailOrPhone: '$role@kabadisetu.in',
    password: 'Password123!',
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AuthService.instance.signOut(notifyServer: false);
    AuthService.instance.resetHttpClientForTest();
    EcosystemService.instance.resetHttpClientForTest();
    WorkerWelfareService.instance.resetHttpClientForTest();
  });

  group('Phase 7: Offline Learning Cache & Role Visibility', () {
    test('WorkerWelfareService caches course offline and falls back when offline',
        () async {
      await _signInAs('kabadiwala');
      var offline = false;
      WorkerWelfareService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (offline) throw http.ClientException('Offline');
          if (req.url.path.endsWith('/training/courses/c-offline')) {
            return http.Response(
              jsonEncode({
                'id': 'c-offline',
                'slug': 'ppe-offline',
                'category': 'ppe',
                'level': 'beginner',
                'title_en': 'Offline PPE Course',
                'title_mr': 'ऑफलाइन सुरक्षा अभ्यासक्रम',
                'summary_en': 'Safety training cached locally.',
                'offline_cacheable': true,
                'lessons_count': 1,
                'quiz_count': 0,
                'lessons': [
                  {
                    'id': 'l-off-1',
                    'order_index': 0,
                    'lesson_type': 'text',
                    'title_en': 'Gloves',
                    'content_en': 'Always inspect gloves.',
                  },
                ],
                'quiz_questions': [],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final onlineCourse =
          await WorkerWelfareService.instance.fetchCourseDetail('c-offline');
      expect(onlineCourse.titleMr, 'ऑफलाइन सुरक्षा अभ्यासक्रम');
      final cachedIds =
          await WorkerWelfareService.instance.listOfflineCachedCourseIds();
      expect(cachedIds, contains('c-offline'));

      offline = true;
      final offlineLoaded =
          await WorkerWelfareService.instance.fetchCourseDetail('c-offline');
      expect(offlineLoaded.titleEn, 'Offline PPE Course');
      expect(offlineLoaded.lessons.first.titleEn, 'Gloves');
    });

    testWidgets('HomeScreen exposes Worker Training & Welfare to collector & recycler, NOT household',
        (WidgetTester tester) async {
      EcosystemService.instance.setHttpClientForTest(
        MockClient((req) async {
          if (req.url.path.endsWith('/analytics/summary')) {
            return http.Response(
              jsonEncode({
                'scope': 'user',
                'total_listings': 0,
                'open_listings': 0,
                'completed_pickups': 0,
                'total_verified_weight_kg': 0.0,
                'total_transaction_amount_inr': 0.0,
                'estimated_co2_saved_kg': 0.0,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('[]', 200);
        }),
      );

      await _signInAs('household');
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Worker Training & Welfare'), findsNothing);
      expect(find.text('Safety & Training Resources'), findsNothing);

      await AuthService.instance.signOut(notifyServer: false);
      await _signInAs('kabadiwala');
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Worker Training & Welfare'), findsWidgets);

      await AuthService.instance.signOut(notifyServer: false);
      await _signInAs('recycler');
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.lightTheme, home: const HomeScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Safety & Training Resources'), findsWidgets);
    });
  });

  group('Phase 7: Responsive WorkerHub & Admin Governance Tests', () {
    for (final width in [390.0, 1440.0]) {
      testWidgets(
          'WorkerHubScreen renders tabs, language toggle, offline save & checklist at ${width.toInt()}px',
          (WidgetTester tester) async {
        tester.view.physicalSize = Size(width, 920);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await _signInAs('kabadiwala');
        final fakeClient = _FakeWelfareClient();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: WorkerHubScreen(client: fakeClient),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ramesh Collector'), findsOneWidget);
        expect(find.text('Pune Sahakari'), findsOneWidget);

        // Open Training tab & cache course offline
        await tester.ensureVisible(find.text('Learn & Training'));
        await tester.tap(find.text('Learn & Training'));
        await tester.pumpAndSettle();
        expect(find.text('PPE & Safe Handling'), findsOneWidget);
        await tester.ensureVisible(find.text('Save Offline'));
        await tester.tap(find.text('Save Offline'));
        await tester.pumpAndSettle();
        expect(find.text('Cached Offline'), findsOneWidget);

        // Open Safety Centre & submit daily checklist
        await tester.ensureVisible(find.text('Safety Centre'));
        await tester.tap(find.text('Safety Centre'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Log Daily Safety Checklist'));
        await tester.tap(find.text('Log Daily Safety Checklist'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Submit Checklist'));
        await tester.pumpAndSettle();
        expect(fakeClient.checklistSubmitted, isTrue);

        // Open Welfare & Benefits
        await tester.ensureVisible(find.text('Welfare & Benefits'));
        await tester.tap(find.text('Welfare & Benefits'));
        await tester.pumpAndSettle();
        expect(
          find.text('e-Shram Unorganised Worker Portal'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Potentially relevant'),
          findsOneWidget,
        );

        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('AdminWorkerProgrammeTab displays programme KPIs and verified schemes',
        (WidgetTester tester) async {
      await _signInAs('admin');
      final fakeClient = _FakeWelfareClient();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: AdminWorkerProgrammeTab(client: fakeClient),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Enrolled Workers'), findsOneWidget);
      expect(find.text('83.3%'), findsOneWidget);
      expect(
        find.text('e-Shram Unorganised Worker Portal'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
