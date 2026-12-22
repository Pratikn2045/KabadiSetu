import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/app_constants.dart';
import '../models/worker_welfare_models.dart';
import 'auth_service.dart';

class WorkerWelfareException implements Exception {
  final String message;
  final int? statusCode;

  const WorkerWelfareException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

abstract class WorkerWelfareClient {
  Future<WorkerProfileModel> fetchProfile();
  Future<WorkerProfileModel> updateProfile(Map<String, dynamic> payload);

  Future<List<TrainingCourseSummaryModel>> fetchCourses({
    String? category,
    String? level,
  });
  Future<TrainingCourseDetailModel> fetchCourseDetail(String courseId);
  Future<TrainingEnrollmentModel> enrollCourse(String courseId);
  Future<TrainingEnrollmentModel> completeLesson(
    String courseId,
    String lessonId,
  );
  Future<QuizSubmitResultModel> submitQuiz(
    String courseId,
    Map<String, int> answers,
  );
  Future<List<TrainingCertificateModel>> fetchCertificates();

  // Offline learning cache (SharedPreferences)
  Future<void> cacheCourseOffline(TrainingCourseDetailModel course);
  Future<TrainingCourseDetailModel?> loadCachedCourseOffline(String courseId);
  Future<Set<String>> listOfflineCachedCourseIds();

  Future<List<SafetyGuideModel>> fetchSafetyGuides();
  Future<SafetyChecklistModel> submitSafetyChecklist(
    Map<String, dynamic> payload,
  );
  Future<List<SafetyChecklistModel>> fetchMyChecklists();
  Future<SafetyIncidentModel> reportIncident({
    required String hazardCategory,
    required String reportType,
    required String description,
    String? approxWorkArea,
  });
  Future<List<SafetyIncidentModel>> fetchIncidents();

  Future<List<WelfareSchemeModel>> fetchSchemes({
    String? category,
    String? search,
    bool savedOnly = false,
    bool includeUnverified = false,
  });
  Future<WelfareSchemeModel> toggleSaveScheme(String schemeId);

  Future<WorkerSupportRequestModel> createSupportRequest(
    Map<String, dynamic> payload,
  );
  Future<List<WorkerSupportRequestModel>> fetchMySupportRequests();

  Future<List<GroupInitiativeModel>> fetchGroupInitiatives({String? groupId});
  Future<GroupInitiativeModel> createGroupInitiative(
    Map<String, dynamic> payload,
  );
  Future<GroupInitiativeModel> markGroupAttendance(String initiativeId);

  // Admin management
  Future<ProgrammeAnalyticsModel> fetchAdminAnalytics();
  Future<WelfareSchemeModel> adminUpsertScheme(
    Map<String, dynamic> payload, {
    String? schemeId,
  });
  Future<List<WorkerSupportRequestModel>> fetchAdminSupportRequests();
  Future<WorkerSupportRequestModel> adminUpdateSupportRequest(
    String requestId,
    Map<String, dynamic> payload,
  );
  Future<SafetyIncidentModel> adminReviewIncident(
    String incidentId,
    Map<String, dynamic> payload,
  );
  Future<GroupInitiativeModel> adminReviewInitiative(String initiativeId);
}

class WorkerWelfareService implements WorkerWelfareClient {
  WorkerWelfareService._();
  static final WorkerWelfareService instance = WorkerWelfareService._();

  http.Client _client = http.Client();
  static const String _cacheIndexKey = 'kabadisetu_offline_courses_index_v1';
  static String _cacheCourseKey(String id) => 'kabadisetu_offline_course_v1_$id';

  void setHttpClientForTest(http.Client client) => _client = client;
  void resetHttpClientForTest() => _client = http.Client();

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = AppConstants.apiV1Uri('/worker-welfare$path');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  Map<String, String> _headers([bool jsonBody = true]) {
    final h = <String, String>{};
    if (jsonBody) h['Content-Type'] = 'application/json';
    final tok = AuthService.instance.accessToken;
    if (tok != null && tok.isNotEmpty) {
      h['Authorization'] = 'Bearer $tok';
    }
    return h;
  }

  dynamic _decode(http.Response resp) {
    final text = utf8.decode(resp.bodyBytes);
    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return jsonDecode(text);
    }
    String msg = 'Request failed (HTTP ${resp.statusCode}).';
    try {
      final d = jsonDecode(text);
      if (d is Map<String, dynamic> && d['detail'] != null) {
        msg = d['detail'].toString();
      }
    } catch (_) {}
    throw WorkerWelfareException(msg, statusCode: resp.statusCode);
  }

  @override
  Future<WorkerProfileModel> fetchProfile() async {
    final r = await _client
        .get(_uri('/profile'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    return WorkerProfileModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<WorkerProfileModel> updateProfile(Map<String, dynamic> payload) async {
    final r = await _client
        .put(
          _uri('/profile'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return WorkerProfileModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<List<TrainingCourseSummaryModel>> fetchCourses({
    String? category,
    String? level,
  }) async {
    final q = <String, String>{};
    if (category != null && category.isNotEmpty) q['category'] = category;
    if (level != null && level.isNotEmpty) q['level'] = level;
    final r = await _client
        .get(_uri('/training/courses', q), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(TrainingCourseSummaryModel.fromJson)
        .toList();
  }

  @override
  Future<TrainingCourseDetailModel> fetchCourseDetail(String courseId) async {
    try {
      final r = await _client
          .get(_uri('/training/courses/$courseId'), headers: _headers(false))
          .timeout(AppConstants.apiTimeout);
      final model =
          TrainingCourseDetailModel.fromJson(_decode(r) as Map<String, dynamic>);
      if (model.offlineCacheable) {
        await cacheCourseOffline(model);
      }
      return model;
    } catch (e) {
      final cached = await loadCachedCourseOffline(courseId);
      if (cached != null) return cached;
      rethrow;
    }
  }

  @override
  Future<TrainingEnrollmentModel> enrollCourse(String courseId) async {
    final r = await _client
        .post(
          _uri('/training/courses/$courseId/enroll'),
          headers: _headers(false),
        )
        .timeout(AppConstants.apiTimeout);
    return TrainingEnrollmentModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<TrainingEnrollmentModel> completeLesson(
    String courseId,
    String lessonId,
  ) async {
    final r = await _client
        .post(
          _uri('/training/courses/$courseId/lessons/$lessonId/complete'),
          headers: _headers(false),
        )
        .timeout(AppConstants.apiTimeout);
    return TrainingEnrollmentModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<QuizSubmitResultModel> submitQuiz(
    String courseId,
    Map<String, int> answers,
  ) async {
    final r = await _client
        .post(
          _uri('/training/courses/$courseId/quiz'),
          headers: _headers(),
          body: jsonEncode({'answers': answers}),
        )
        .timeout(AppConstants.apiTimeout);
    return QuizSubmitResultModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<List<TrainingCertificateModel>> fetchCertificates() async {
    final r = await _client
        .get(_uri('/training/certificates'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(TrainingCertificateModel.fromJson)
        .toList();
  }

  @override
  Future<void> cacheCourseOffline(TrainingCourseDetailModel course) async {
    if (!course.offlineCacheable) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheCourseKey(course.id),
      jsonEncode(course.toJson()),
    );
    final idx = (prefs.getStringList(_cacheIndexKey) ?? <String>[]).toSet();
    idx.add(course.id);
    await prefs.setStringList(_cacheIndexKey, idx.toList());
  }

  @override
  Future<TrainingCourseDetailModel?> loadCachedCourseOffline(
    String courseId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheCourseKey(courseId));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return TrainingCourseDetailModel.fromJson(decoded);
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<Set<String>> listOfflineCachedCourseIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_cacheIndexKey) ?? const <String>[]).toSet();
  }

  @override
  Future<List<SafetyGuideModel>> fetchSafetyGuides() async {
    final r = await _client
        .get(_uri('/safety/guides'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(SafetyGuideModel.fromJson)
        .toList();
  }

  @override
  Future<SafetyChecklistModel> submitSafetyChecklist(
    Map<String, dynamic> payload,
  ) async {
    final r = await _client
        .post(
          _uri('/safety/checklists'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return SafetyChecklistModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<List<SafetyChecklistModel>> fetchMyChecklists() async {
    final r = await _client
        .get(_uri('/safety/checklists'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(SafetyChecklistModel.fromJson)
        .toList();
  }

  @override
  Future<SafetyIncidentModel> reportIncident({
    required String hazardCategory,
    required String reportType,
    required String description,
    String? approxWorkArea,
  }) async {
    final req = http.MultipartRequest('POST', _uri('/safety/incidents'));
    final tok = AuthService.instance.accessToken;
    if (tok != null && tok.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $tok';
    }
    req.fields['hazard_category'] = hazardCategory;
    req.fields['report_type'] = reportType;
    req.fields['description'] = description;
    if (approxWorkArea != null && approxWorkArea.trim().isNotEmpty) {
      req.fields['approx_work_area'] = approxWorkArea.trim();
    }
    final streamed = await _client.send(req).timeout(AppConstants.apiTimeout);
    final resp = await http.Response.fromStream(streamed);
    return SafetyIncidentModel.fromJson(_decode(resp) as Map<String, dynamic>);
  }

  @override
  Future<List<SafetyIncidentModel>> fetchIncidents() async {
    final r = await _client
        .get(_uri('/safety/incidents'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(SafetyIncidentModel.fromJson)
        .toList();
  }

  @override
  Future<List<WelfareSchemeModel>> fetchSchemes({
    String? category,
    String? search,
    bool savedOnly = false,
    bool includeUnverified = false,
  }) async {
    final q = <String, String>{};
    if (category != null && category.isNotEmpty) q['category'] = category;
    if (search != null && search.trim().isNotEmpty) q['search'] = search.trim();
    if (savedOnly) q['saved_only'] = 'true';
    if (includeUnverified) q['include_unverified'] = 'true';
    final r = await _client
        .get(_uri('/schemes', q), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WelfareSchemeModel.fromJson)
        .toList();
  }

  @override
  Future<WelfareSchemeModel> toggleSaveScheme(String schemeId) async {
    final r = await _client
        .post(_uri('/schemes/$schemeId/save'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    return WelfareSchemeModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<WorkerSupportRequestModel> createSupportRequest(
    Map<String, dynamic> payload,
  ) async {
    final r = await _client
        .post(
          _uri('/support-requests'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return WorkerSupportRequestModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<List<WorkerSupportRequestModel>> fetchMySupportRequests() async {
    final r = await _client
        .get(_uri('/support-requests'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WorkerSupportRequestModel.fromJson)
        .toList();
  }

  @override
  Future<List<GroupInitiativeModel>> fetchGroupInitiatives({
    String? groupId,
  }) async {
    final q = <String, String>{};
    if (groupId != null && groupId.isNotEmpty) q['group_id'] = groupId;
    final r = await _client
        .get(_uri('/group-initiatives', q), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(GroupInitiativeModel.fromJson)
        .toList();
  }

  @override
  Future<GroupInitiativeModel> createGroupInitiative(
    Map<String, dynamic> payload,
  ) async {
    final r = await _client
        .post(
          _uri('/group-initiatives'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return GroupInitiativeModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<GroupInitiativeModel> markGroupAttendance(String initiativeId) async {
    final r = await _client
        .post(
          _uri('/group-initiatives/$initiativeId/attend'),
          headers: _headers(false),
        )
        .timeout(AppConstants.apiTimeout);
    return GroupInitiativeModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<ProgrammeAnalyticsModel> fetchAdminAnalytics() async {
    final r = await _client
        .get(_uri('/admin/analytics'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    return ProgrammeAnalyticsModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<WelfareSchemeModel> adminUpsertScheme(
    Map<String, dynamic> payload, {
    String? schemeId,
  }) async {
    final resp = schemeId == null
        ? await _client
            .post(
              _uri('/admin/schemes'),
              headers: _headers(),
              body: jsonEncode(payload),
            )
            .timeout(AppConstants.apiTimeout)
        : await _client
            .put(
              _uri('/admin/schemes/$schemeId'),
              headers: _headers(),
              body: jsonEncode(payload),
            )
            .timeout(AppConstants.apiTimeout);
    return WelfareSchemeModel.fromJson(_decode(resp) as Map<String, dynamic>);
  }

  @override
  Future<List<WorkerSupportRequestModel>> fetchAdminSupportRequests() async {
    final r = await _client
        .get(_uri('/admin/support-requests'), headers: _headers(false))
        .timeout(AppConstants.apiTimeout);
    final list = _decode(r) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WorkerSupportRequestModel.fromJson)
        .toList();
  }

  @override
  Future<WorkerSupportRequestModel> adminUpdateSupportRequest(
    String requestId,
    Map<String, dynamic> payload,
  ) async {
    final r = await _client
        .patch(
          _uri('/admin/support-requests/$requestId'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return WorkerSupportRequestModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<SafetyIncidentModel> adminReviewIncident(
    String incidentId,
    Map<String, dynamic> payload,
  ) async {
    final r = await _client
        .patch(
          _uri('/admin/safety/incidents/$incidentId'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(AppConstants.apiTimeout);
    return SafetyIncidentModel.fromJson(_decode(r) as Map<String, dynamic>);
  }

  @override
  Future<GroupInitiativeModel> adminReviewInitiative(
    String initiativeId,
  ) async {
    final r = await _client
        .post(
          _uri('/admin/group-initiatives/$initiativeId/review'),
          headers: _headers(false),
        )
        .timeout(AppConstants.apiTimeout);
    return GroupInitiativeModel.fromJson(_decode(r) as Map<String, dynamic>);
  }
}
