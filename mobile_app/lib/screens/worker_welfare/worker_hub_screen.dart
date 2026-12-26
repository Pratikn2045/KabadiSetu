import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/user_model.dart';
import '../../models/worker_welfare_models.dart';
import '../../services/auth_service.dart';
import '../../services/worker_welfare_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_button.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';

/// Phase 7 Worker Hub: Profile, Multilingual Training (EN/HI/MR + Offline Cache),
/// Safety Centre, Verified Welfare Schemes, Support Requests & Group Initiatives.
///
/// Integrated cleanly into existing Collector & Recycler workflows without adding
/// a fifth top-level dashboard or exposing worker-only tools to households.
class WorkerHubScreen extends StatefulWidget {
  final int initialTab;
  final WorkerWelfareClient? client;

  const WorkerHubScreen({
    super.key,
    this.initialTab = 0,
    this.client,
  });

  @override
  State<WorkerHubScreen> createState() => _WorkerHubScreenState();
}

class _WorkerHubScreenState extends State<WorkerHubScreen>
    with SingleTickerProviderStateMixin {
  WorkerWelfareClient get _client =>
      widget.client ?? WorkerWelfareService.instance;

  late final TabController _tabController;
  String _lang = 'en';
  bool _loading = false;
  String? _error;

  WorkerProfileModel? _profile;
  List<TrainingCourseSummaryModel> _courses = const [];
  Set<String> _cachedCourseIds = const {};
  List<TrainingCertificateModel> _certificates = const [];
  List<SafetyGuideModel> _guides = const [];
  List<SafetyChecklistModel> _checklists = const [];
  List<SafetyIncidentModel> _incidents = const [];
  List<WelfareSchemeModel> _schemes = const [];
  List<WorkerSupportRequestModel> _supportRequests = const [];
  List<GroupInitiativeModel> _initiatives = const [];

  bool _savedSchemesOnly = false;
  final String _schemeSearch = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 6,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 5),
    );
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _tr(String en, String hi, String mr) => switch (_lang) {
        'hi' => hi,
        'mr' => mr,
        _ => en,
      };

  Future<void> _runSafe(
    Future<void> Function() action, {
    String? successMsg,
  }) async {
    try {
      await action();
      await _loadAll();
      if (mounted && successMsg != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(successMsg), backgroundColor: AppColors.primary),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _client.fetchProfile(),
        _client.fetchCourses(),
        _client.listOfflineCachedCourseIds(),
        _client.fetchCertificates(),
        _client.fetchSafetyGuides(),
        _client.fetchMyChecklists(),
        _client.fetchIncidents(),
        _client.fetchSchemes(
          search: _schemeSearch,
          savedOnly: _savedSchemesOnly,
        ),
        _client.fetchMySupportRequests(),
        _client.fetchGroupInitiatives(),
      ]);
      if (!mounted) return;
      final prof = results[0] as WorkerProfileModel;
      setState(() {
        _profile = prof;
        if (['en', 'hi', 'mr'].contains(prof.preferredLanguage)) {
          _lang = prof.preferredLanguage;
        }
        _courses = results[1] as List<TrainingCourseSummaryModel>;
        _cachedCourseIds = results[2] as Set<String>;
        _certificates = results[3] as List<TrainingCertificateModel>;
        _guides = results[4] as List<SafetyGuideModel>;
        _checklists = results[5] as List<SafetyChecklistModel>;
        _incidents = results[6] as List<SafetyIncidentModel>;
        _schemes = results[7] as List<WelfareSchemeModel>;
        _supportRequests = results[8] as List<WorkerSupportRequestModel>;
        _initiatives = results[9] as List<GroupInitiativeModel>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openCoursePlayer(TrainingCourseSummaryModel course) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _CoursePlayerScreen(
          courseId: course.id,
          initialLang: _lang,
          client: _client,
        ),
      ),
    );
    if (mounted) {
      await _loadAll();
    }
  }

  Future<void> _cacheCourse(TrainingCourseSummaryModel course) async {
    try {
      final detail = await _client.fetchCourseDetail(course.id);
      await _client.cacheCourseOffline(detail);
      final cachedIds = await _client.listOfflineCachedCourseIds();
      if (!mounted) return;
      setState(() => _cachedCourseIds = cachedIds);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _tr(
              'Saved "${course.titleFor(_lang)}" for offline learning.',
              '"${course.titleFor(_lang)}" ऑफलाइन पढ़ने के लिए सहेजा गया।',
              '"${course.titleFor(_lang)}" ऑफलाइन वाचण्यासाठी जतन केले.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    if (user == null || user.role == UserRole.household) {
      return Theme(
        data: AppTheme.themeForContext(context),
        child: Scaffold(
          appBar: AppBar(title: const Text('Worker Support')),
          body: const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Worker Training, Safety and Welfare tools are available for Collector, Recycler, and Admin accounts.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
    }

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          _tr(
            'Worker Training, Safety & Welfare',
            'कर्मचारी प्रशिक्षण, सुरक्षा और कल्याण',
            'कामगार प्रशिक्षण, सुरक्षा आणि कल्याण',
          ),
        ),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _lang,
              items: const [
                DropdownMenuItem(value: 'en', child: Text('EN')),
                DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                DropdownMenuItem(value: 'mr', child: Text('मराठी')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _lang = v);
              },
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loading ? null : _loadAll,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: _tr('My Profile', 'मेरी प्रोफ़ाइल', 'माझी प्रोफाइल')),
            Tab(text: _tr('Learn & Training', 'प्रशिक्षण', 'प्रशिक्षण')),
            Tab(text: _tr('Safety Centre', 'सुरक्षा केंद्र', 'सुरक्षा केंद्र')),
            Tab(text: _tr('Welfare & Benefits', 'कल्याण योजनाएं', 'कल्याण योजना')),
            Tab(text: _tr('Support Requests', 'सहायता अनुरोध', 'मदत विनंत्या')),
            Tab(text: _tr('Group Sessions', 'समूह सत्र', 'गट उपक्रम')),
          ],
        ),
      ),
      body: _loading
          ? const Padding(
              padding: EdgeInsets.all(AppConstants.spacingLg),
              child: ResponsivePageContainer(
                desktopMaxWidth: 1180,
                child: SkeletonCardList(itemCount: 3, cardHeight: 112),
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: _loadAll,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildProfileTab(),
                    _buildTrainingTab(),
                    _buildSafetyTab(),
                    _buildWelfareTab(),
                    _buildSupportTab(),
                    _buildGroupTab(),
                  ],
                ),
      ),
    );
  }

  Widget _buildProfileTab() {
    final p = _profile;
    if (p == null) return const SizedBox.shrink();
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          16,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
        ResponsivePageContainer(
          desktopMaxWidth: 1180,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.displayName,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).cardHeading,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: p.safetyTrained
                                ? AppColors.successContainer
                                : AppColors.warningContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            p.safetyTrained
                                ? _tr('Safety Trained', 'सुरक्षा प्रशिक्षित', 'सुरक्षा प्रशिक्षित')
                                : _tr('Safety Training Pending', 'सुरक्षा प्रशिक्षण बाकी', 'सुरक्षा प्रशिक्षण प्रलंबित'),
                            style: TextStyle(
                              fontSize: AppTypography.of(context).statusChip,
                              fontWeight: FontWeight.bold,
                              color: p.safetyTrained
                                  ? AppColors.success
                                  : AppColors.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Worker Category: ${p.workerType} | Language: ${p.preferredLanguage.toUpperCase()} | Completed Courses: ${p.completedCoursesCount} | Certificates: ${p.certificatesCount}',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (p.experienceYears != null) ...[
                      const SizedBox(height: 4),
                      Text('Experience: ${p.experienceYears} years'),
                    ],
                    if (p.workAreas.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('Work Areas: ${p.workAreas.join(', ')}'),
                    ],
                    if (p.skills.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text('Skills: ${p.skills.join(', ')}'),
                    ],
                    if (p.cooperativeAffiliation != null) ...[
                      const SizedBox(height: 4),
                      Text('Cooperative / Affiliation: ${p.cooperativeAffiliation}'),
                    ],
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: AdaptiveButtonStyles.inlinePrimary,
                      onPressed: () async {
                        final updated = await showDialog<Map<String, dynamic>>(
                          context: context,
                          builder: (_) => _EditWorkerProfileDialog(profile: p),
                        );
                        if (updated != null) {
                          await _client.updateProfile(updated);
                          await _loadAll();
                        }
                      },
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(_tr('Edit Worker Profile', 'प्रोफ़ाइल संपादित करें', 'प्रोफाइल संपादित करा')),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tr(
                        'Linked Collector Groups / Cooperatives (${p.collectorGroups.length})',
                        'जुड़े कलेक्टर समूह (${p.collectorGroups.length})',
                        'जोडलेले कलेक्टर्स गट (${p.collectorGroups.length})',
                      ),
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (p.collectorGroups.isEmpty)
                      const Text(
                        'Not currently active in any Collector Group. Join groups from Collective Scrap Pooling.',
                        style: TextStyle(color: AppColors.textSecondary),
                      )
                    else
                      ...p.collectorGroups.map(
                        (g) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.workspaces_outline, color: AppColors.primary),
                          title: Text(g.groupName),
                          subtitle: Text('Role: ${g.memberRole} • Status: ${g.status}'),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildTrainingTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        ResponsivePageContainer(
          desktopMaxWidth: 1220,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _tr(
                  'Skill & Safety Training Catalogue (${_courses.length})',
                  'कौशल और सुरक्षा प्रशिक्षण (${_courses.length})',
                  'कौशल्य व सुरक्षा प्रशिक्षण (${_courses.length})',
                ),
                style: TextStyle(
                  fontSize: AppTypography.of(context).cardHeading,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              ResponsiveGrid(
                mobileColumns: 1,
                tabletColumns: 2,
                desktopColumns: 2,
                children: _courses.map((c) {
                  final enr = c.enrollment;
                  final isCached = _cachedCourseIds.contains(c.id);
                  return AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                c.titleFor(_lang),
                                style: TextStyle(
                                  fontSize: AppTypography.of(
                                    context,
                                  ).cardHeading,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            if (isCached)
                              const Tooltip(
                                message: 'Cached for offline study',
                                child: Icon(
                                  Icons.offline_pin_rounded,
                                  color: AppColors.primary,
                                  size: 20,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${c.category} • ${c.level.toUpperCase()} • ${c.estimatedMinutes} min • Pass: ${c.passScorePct}%',
                          style: TextStyle(
                            fontSize: AppTypography.of(context).caption,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          c.summaryFor(_lang),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                            height: 1.35,
                          ),
                        ),
                        if (enr != null) ...[
                          const SizedBox(height: 10),
                          LinearProgressIndicator(value: enr.progressPct / 100.0),
                          const SizedBox(height: 4),
                          Text(
                            'Status: ${enr.status.toUpperCase()} (${enr.progressPct}%)',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).caption,
                              fontWeight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              style: AdaptiveButtonStyles.inlinePrimary,
                              onPressed: () => _openCoursePlayer(c),
                              icon: const Icon(Icons.play_lesson_outlined, size: 17),
                              label: Text(
                                enr == null
                                    ? _tr('Open & Enroll', 'शुरू करें', 'सुरू करा')
                                    : _tr('Resume Course', 'जारी रखें', 'पुढे शिका'),
                              ),
                            ),
                            if (c.offlineCacheable)
                              OutlinedButton.icon(
                                style: AdaptiveButtonStyles.inlineOutlined,
                                onPressed: () => _cacheCourse(c),
                                icon: Icon(
                                  isCached
                                      ? Icons.download_done_rounded
                                      : Icons.download_for_offline_outlined,
                                  size: 17,
                                ),
                                label: Text(
                                  isCached
                                      ? _tr('Cached Offline', 'ऑफलाइन सेव', 'ऑफलाइन जतन')
                                      : _tr('Save Offline', 'ऑफलाइन सहेजें', 'ऑफलाइन जतन करा'),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 18),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tr(
                        'Training History & Certificates (${_certificates.length})',
                        'प्रशिक्षण प्रमाणपत्र (${_certificates.length})',
                        'प्रशिक्षण प्रमाणपत्रे (${_certificates.length})',
                      ),
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_certificates.isEmpty)
                      Text(
                        'Complete all lessons and pass the module quiz to earn your verified completion certificate.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: AppTypography.of(context).secondary,
                        ),
                      )
                    else
                      ..._certificates.map(
                        (cert) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.workspace_premium_rounded, color: AppColors.primary),
                          title: Text(cert.courseTitleEn),
                          subtitle: Text(
                            'Code: ${cert.certificateCode} • Holder: ${cert.holderName} • Score: ${cert.scorePct}%',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSafetyTab() {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          16,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1220,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  backgroundColor: AppColors.warningContainer,
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.medical_services_outlined,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _tr(
                            'Emergency Notice: Safety guidance and incident logs do NOT replace medical care or emergency services. For injuries, chemical burns or fire, call 112 / 108 / 101 immediately.',
                            'आपातकालीन सूचना: सुरक्षा जानकारी चिकित्सा उपचार का विकल्प नहीं है। चोट या आग की स्थिति में तुरंत 112 / 108 / 101 पर कॉल करें।',
                            'तातडीची सूचना: सुरक्षा मार्गदर्शक वैद्यकीय उपचाराचा पर्याय नाही. दुखापत, भाजणे किंवा आगीसाठी तात्काळ ११२ / १०८ / १०१ वर कॉल करा.',
                          ),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AdaptiveFormPair(
                  gap: 10,
                  splitMinWidth: 440,
                  first: ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () async {
                      final res = await showDialog<Map<String, dynamic>>(
                        context: context,
                        builder: (_) => const _SafetyChecklistDialog(),
                      );
                      if (res != null) {
                        await _runSafe(
                          () => _client.submitSafetyChecklist(res),
                          successMsg: 'Daily safety checklist logged.',
                        );
                      }
                    },
                    icon: const Icon(Icons.checklist_rounded, size: 18),
                    label: Text(
                      _tr(
                        'Log Daily Safety Checklist',
                        'दैनिक सुरक्षा जांच भरें',
                        'दैनंदिन सुरक्षा यादी भरा',
                      ),
                    ),
                  ),
                  second: OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: () async {
                      final res = await showDialog<Map<String, String?>>(
                        context: context,
                        builder: (_) => const _ReportIncidentDialog(),
                      );
                      if (res != null) {
                        await _runSafe(
                          () => _client.reportIncident(
                            hazardCategory: res['hazard_category']!,
                            reportType: res['report_type']!,
                            description: res['description']!,
                            approxWorkArea: res['approx_work_area'],
                          ),
                          successMsg: 'Safety report submitted privately.',
                        );
                      }
                    },
                    icon: const Icon(Icons.report_problem_outlined, size: 18),
                    label: Text(
                      _tr(
                        'Report Hazard / Near-Miss',
                        'खतरा / घटना रिपोर्ट करें',
                        'धोका / घटना नोंदवा',
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              ..._guides.map(
                (g) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.titleFor(_lang),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).cardHeading,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          g.bodyFor(_lang),
                          style: TextStyle(
                            fontSize: AppTypography.of(context).body,
                          ),
                        ),
                        if (g.ppeItems.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: g.ppeItems
                                .map(
                                  (item) => Chip(
                                    label: Text(
                                      item,
                                      style: TextStyle(
                                        fontSize: AppTypography.of(
                                          context,
                                        ).statusChip,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recent Daily Checklists (${_checklists.length}) & Private Incidents (${_incidents.length})',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._checklists.take(3).map(
                          (c) => Text(
                            '• Checklist ${c.checkDate}: ${c.completedItemsCount}/${c.totalItemsCount} PPE & handling checks passed',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                            ),
                          ),
                        ),
                    if (_incidents.isNotEmpty) const Divider(height: 16),
                    ..._incidents.take(5).map(
                          (inc) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '• [${inc.status.toUpperCase()}] ${inc.reportType} (${inc.hazardCategory}): ${inc.description}',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildWelfareTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        ResponsivePageContainer(
          desktopMaxWidth: 1220,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                padding: const EdgeInsets.all(14),
                backgroundColor: AppColors.surfaceVariant,
                child: Text(
                  'Verified Welfare Information Only: KabadiSetu shows admin-verified public portals with source citations. KabadiSetu never submits government applications or guarantees benefits.',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('Saved Only'),
                    selected: _savedSchemesOnly,
                    onSelected: (v) async {
                      _savedSchemesOnly = v;
                      await _loadAll();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_schemes.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No verified active welfare schemes match right now. Administrators publish entries only after verifying official government source URLs.',
                  ),
                )
              else
                ..._schemes.map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (s.warningBanner != null) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.warningContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                s.warningBanner!,
                                style: TextStyle(
                                  fontSize: AppTypography.of(
                                    context,
                                  ).statusChip,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.warning,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  s.schemeName,
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).cardHeading,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  s.isSaved ? Icons.bookmark : Icons.bookmark_border,
                                  color: AppColors.primary,
                                ),
                                onPressed: () => _runSafe(
                                  () => _client.toggleSaveScheme(s.id),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Authority: ${s.issuingAuthority} • Scope: ${s.stateApplicability}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.description,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Eligibility: ${s.eligibilitySummary}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Official Source: ${s.officialInfoUrl}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            s.relevanceAdvisory,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).caption,
                              color: AppColors.textSecondary,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: () {
                              _tabController.animateTo(4);
                            },
                            icon: const Icon(Icons.support_agent_outlined, size: 17),
                            label: const Text('Request Documentation Help'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSupportTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        ResponsivePageContainer(
          desktopMaxWidth: 1180,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                style: AdaptiveButtonStyles.inlinePrimary,
                onPressed: () async {
                  final req = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => _CreateSupportRequestDialog(language: _lang),
                  );
                  if (req != null) {
                    await _runSafe(
                      () => _client.createSupportRequest(req),
                      successMsg: 'Support request submitted.',
                    );
                    await _loadAll();
                  }
                },
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: Text(_tr('New Support / Referral Request', 'नया सहायता अनुरोध', 'नवीन मदत विनंती')),
              ),
              const SizedBox(height: 14),
              if (_supportRequests.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(20),
                  child: Text('No support requests submitted yet.'),
                )
              else
                ..._supportRequests.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  r.subject,
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).cardHeading,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Chip(label: Text(r.status.toUpperCase())),
                            ],
                          ),
                          Text(
                            'Category: ${r.requestCategory}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            r.description,
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                            ),
                          ),
                          if (r.userVisibleNotes != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Helpdesk Note: ${r.userVisibleNotes}',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (r.referralDetail != null) ...[
                            const SizedBox(height: 4),
                            Text('Referral: ${r.referralDetail}'),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGroupTab() {
    final groups = _profile?.collectorGroups ?? const [];
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        ResponsivePageContainer(
          desktopMaxWidth: 1180,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (groups.isNotEmpty) ...[
                ElevatedButton.icon(
                  style: AdaptiveButtonStyles.inlinePrimary,
                  onPressed: () async {
                    final created = await showDialog<Map<String, dynamic>>(
                      context: context,
                      builder: (_) => _CreateGroupInitiativeDialog(groups: groups),
                    );
                    if (created != null) {
                      await _client.createGroupInitiative(created);
                      await _loadAll();
                    }
                  },
                  icon: const Icon(Icons.event_available_outlined, size: 18),
                  label: const Text('Schedule Group Training / Safety Session'),
                ),
                const SizedBox(height: 12),
              ],
              if (_initiatives.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No group training or safety events scheduled for your Collector Groups yet.',
                  ),
                )
              else
                ..._initiatives.map(
                  (init) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  init.title,
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).cardHeading,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${init.groupName ?? 'Collector Group'} • ${init.initiativeType} • Attendance: ${init.attendanceCount}${init.adminReviewed ? ' • Admin Reviewed' : ''}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                if (init.description != null)
                                  Text(
                                    init.description!,
                                    style: TextStyle(
                                      fontSize: AppTypography.of(context).body,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          init.attendedByMe
                              ? const Chip(label: Text('Attended'))
                              : OutlinedButton(
                                  style: AdaptiveButtonStyles.inlineOutlined,
                                  onPressed: () => _runSafe(
                                    () => _client.markGroupAttendance(init.id),
                                    successMsg: 'Attendance marked.',
                                  ),
                                  child: const Text('Mark Attended'),
                                ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CoursePlayerScreen extends StatefulWidget {
  final String courseId;
  final String initialLang;
  final WorkerWelfareClient client;

  const _CoursePlayerScreen({
    required this.courseId,
    required this.initialLang,
    required this.client,
  });

  @override
  State<_CoursePlayerScreen> createState() => _CoursePlayerScreenState();
}

class _CoursePlayerScreenState extends State<_CoursePlayerScreen> {
  late String _lang;
  TrainingCourseDetailModel? _detail;
  bool _loading = true;
  String? _error;
  final Map<String, int> _answers = {};
  QuizSubmitResultModel? _quizResult;

  @override
  void initState() {
    super.initState();
    _lang = widget.initialLang;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var detail = await widget.client.fetchCourseDetail(widget.courseId);
      if (detail.enrollment == null) {
        await widget.client.enrollCourse(widget.courseId);
        detail = await widget.client.fetchCourseDetail(widget.courseId);
      }
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(d?.titleFor(_lang) ?? 'Course'),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _lang,
              items: const [
                DropdownMenuItem(value: 'en', child: Text('EN')),
                DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                DropdownMenuItem(value: 'mr', child: Text('मराठी')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _lang = v);
              },
            ),
          ),
        ],
      ),
      body: _loading
          ? const Padding(
              padding: EdgeInsets.all(AppConstants.spacingLg),
              child: ResponsivePageContainer(
                desktopMaxWidth: 1180,
                child: SkeletonCardList(itemCount: 3, cardHeight: 112),
              ),
            )
          : _error != null || d == null
              ? Center(child: Text(_error ?? 'Unable to load course.'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    ResponsivePageContainer(
                      desktopMaxWidth: 960,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            d.summaryFor(_lang),
                            style: TextStyle(
                              fontSize: AppTypography.of(context).body,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ...d.lessons.map((lesson) {
                            final completed = d.enrollment?.completedLessonIds
                                    .contains(lesson.id) ??
                                false;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: AppCard(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            lesson.titleFor(_lang),
                                            style: TextStyle(
                                              fontSize: AppTypography.of(
                                                context,
                                              ).cardHeading,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        if (completed)
                                          const Icon(Icons.check_circle, color: AppColors.success),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(lesson.contentFor(_lang)),
                                    const SizedBox(height: 10),
                                    OutlinedButton(
                                      style: AdaptiveButtonStyles.inlineOutlined,
                                      onPressed: completed
                                          ? null
                                          : () async {
                                              await widget.client.completeLesson(
                                                d.id,
                                                lesson.id,
                                              );
                                              await _load();
                                            },
                                      child: Text(
                                        completed ? 'Lesson Completed' : 'Mark Lesson Complete',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                          const Divider(height: 24),
                          Text(
                            'Assessment Quiz',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).cardHeading,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...d.quizQuestions.map((q) {
                            final opts = q.optionsFor(_lang);
                            return AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    q.promptFor(_lang),
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 6),
                                  ...List.generate(opts.length, (i) {
                                    final selected = _answers[q.questionId] == i;
                                    return InkWell(
                                      onTap: () => setState(() => _answers[q.questionId] = i),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4),
                                        child: Row(
                                          children: [
                                            Icon(
                                              selected
                                                  ? Icons.radio_button_checked
                                                  : Icons.radio_button_off,
                                              size: 18,
                                              color: AppColors.primary,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(child: Text(opts[i])),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            );
                          }),
                          const SizedBox(height: 12),
                          AppButton(
                            text: 'Submit Quiz',
                            icon: Icons.fact_check_outlined,
                            onPressed: _answers.length < d.quizQuestions.length
                                ? null
                                : () async {
                                    final res = await widget.client.submitQuiz(
                                      d.id,
                                      _answers,
                                    );
                                    if (!mounted) return;
                                    setState(() => _quizResult = res);
                                    await _load();
                                  },
                          ),
                          if (_quizResult != null) ...[
                            const SizedBox(height: 12),
                            AppCard(
                              backgroundColor: _quizResult!.certificate != null
                                  ? AppColors.successContainer
                                  : AppColors.warningContainer,
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _quizResult!.message,
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  if (_quizResult!.certificate != null)
                                    Text(
                                      'Certificate Code: ${_quizResult!.certificate!.certificateCode}',
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }
}

class _EditWorkerProfileDialog extends StatefulWidget {
  final WorkerProfileModel profile;
  const _EditWorkerProfileDialog({required this.profile});

  @override
  State<_EditWorkerProfileDialog> createState() =>
      _EditWorkerProfileDialogState();
}

class _EditWorkerProfileDialogState extends State<_EditWorkerProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _expCtrl;
  late final TextEditingController _areasCtrl;
  late final TextEditingController _skillsCtrl;
  late final TextEditingController _coopCtrl;
  late String _workerType;
  late String _lang;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.displayName);
    _expCtrl = TextEditingController(
      text: widget.profile.experienceYears?.toString() ?? '',
    );
    _areasCtrl = TextEditingController(text: widget.profile.workAreas.join(', '));
    _skillsCtrl = TextEditingController(text: widget.profile.skills.join(', '));
    _coopCtrl = TextEditingController(
      text: widget.profile.cooperativeAffiliation ?? '',
    );
    _workerType = widget.profile.workerType;
    _lang = widget.profile.preferredLanguage;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _expCtrl.dispose();
    _areasCtrl.dispose();
    _skillsCtrl.dispose();
    _coopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Update Worker Profile'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Display Name'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _workerType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Worker Category'),
                items: const [
                  DropdownMenuItem(value: 'independent_collector', child: Text('Independent Scrap Collector')),
                  DropdownMenuItem(value: 'door_to_door_collector', child: Text('Door-to-Door Waste Collector')),
                  DropdownMenuItem(value: 'waste_picker', child: Text('Waste Picker')),
                  DropdownMenuItem(value: 'scrap_aggregator', child: Text('Scrap Aggregator')),
                  DropdownMenuItem(value: 'sorting_worker', child: Text('Sorting & Segregation Worker')),
                  DropdownMenuItem(value: 'approved_other', child: Text('Other Approved Category')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _workerType = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _lang,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Preferred Language'),
                items: const [
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'hi', child: Text('Hindi (हिन्दी)')),
                  DropdownMenuItem(value: 'mr', child: Text('Marathi (मराठी)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _lang = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _expCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Experience (Years, Optional)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _areasCtrl,
                decoration: const InputDecoration(labelText: 'Work Areas (comma separated)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _skillsCtrl,
                decoration: const InputDecoration(labelText: 'Skills (comma separated)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _coopCtrl,
                decoration: const InputDecoration(labelText: 'Cooperative Affiliation (Optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            final areas = _areasCtrl.text
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            final skills = _skillsCtrl.text
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            Navigator.of(context).pop({
              'display_name': _nameCtrl.text.trim(),
              'worker_type': _workerType,
              'preferred_language': _lang,
              'support_notification_language': _lang,
              if (int.tryParse(_expCtrl.text.trim()) != null)
                'experience_years': int.parse(_expCtrl.text.trim()),
              'work_areas': areas,
              'skills': skills,
              'cooperative_affiliation': _coopCtrl.text.trim(),
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _SafetyChecklistDialog extends StatefulWidget {
  const _SafetyChecklistDialog();

  @override
  State<_SafetyChecklistDialog> createState() => _SafetyChecklistDialogState();
}

class _SafetyChecklistDialogState extends State<_SafetyChecklistDialog> {
  bool _gloves = true;
  bool _footwear = true;
  bool _mask = false;
  bool _sharps = true;
  bool _batteries = true;
  bool _hazardous = true;
  bool _storage = true;
  final TextEditingController _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Widget _checkRow(String label, bool val, ValueChanged<bool> onChanged) {
    return InkWell(
      onTap: () => onChanged(!val),
      child: Row(
        children: [
          Checkbox(value: val, onChanged: (v) => onChanged(v ?? false)),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: AppTypography.of(context).secondary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Daily Safety & PPE Checklist'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _checkRow('Gloves available & intact', _gloves, (v) => setState(() => _gloves = v)),
              _checkRow('Protective closed footwear', _footwear, (v) => setState(() => _footwear = v)),
              _checkRow('Mask available for dusty areas', _mask, (v) => setState(() => _mask = v)),
              _checkRow('Work area checked for sharp objects', _sharps, (v) => setState(() => _sharps = v)),
              _checkRow('Batteries & e-waste separated safely', _batteries, (v) => setState(() => _batteries = v)),
              _checkRow('Hazardous / unknown items isolated', _hazardous, (v) => setState(() => _hazardous = v)),
              _checkRow('Safe storage & transport checked', _storage, (v) => setState(() => _storage = v)),
              const SizedBox(height: 8),
              TextField(
                controller: _notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (Optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            Navigator.of(context).pop({
              'gloves_available': _gloves,
              'protective_footwear': _footwear,
              'mask_available': _mask,
              'sharp_objects_checked': _sharps,
              'batteries_ewaste_separated': _batteries,
              'hazardous_materials_isolated': _hazardous,
              'safe_storage_transport': _storage,
              if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
            });
          },
          child: const Text('Submit Checklist'),
        ),
      ],
    );
  }
}

class _ReportIncidentDialog extends StatefulWidget {
  const _ReportIncidentDialog();

  @override
  State<_ReportIncidentDialog> createState() => _ReportIncidentDialogState();
}

class _ReportIncidentDialogState extends State<_ReportIncidentDialog> {
  String _hazard = 'sharp_objects';
  String _type = 'near_miss';
  final TextEditingController _areaCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  @override
  void dispose() {
    _areaCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Report Hazard / Near-Miss'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Report Type'),
                items: const [
                  DropdownMenuItem(value: 'near_miss', child: Text('Near-Miss')),
                  DropdownMenuItem(value: 'hazard', child: Text('Workplace Hazard')),
                  DropdownMenuItem(value: 'injury', child: Text('Injury (Also seek medical help!)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _type = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _hazard,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Hazard Category'),
                items: const [
                  DropdownMenuItem(value: 'sharp_objects', child: Text('Sharp Objects')),
                  DropdownMenuItem(value: 'broken_glass', child: Text('Broken Glass')),
                  DropdownMenuItem(value: 'battery_hazards', child: Text('Battery Hazards')),
                  DropdownMenuItem(value: 'chemical_exposure', child: Text('Chemical Exposure')),
                  DropdownMenuItem(value: 'electronic_waste', child: Text('Electronic Waste')),
                  DropdownMenuItem(value: 'fire_hazards', child: Text('Fire Hazards')),
                  DropdownMenuItem(value: 'unsafe_lifting', child: Text('Unsafe Lifting')),
                  DropdownMenuItem(value: 'other', child: Text('Other Hazard')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _hazard = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _areaCtrl,
                decoration: const InputDecoration(labelText: 'Approximate Work Area (Optional)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'What happened?'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            if (_descCtrl.text.trim().length < 6) return;
            Navigator.of(context).pop({
              'hazard_category': _hazard,
              'report_type': _type,
              'description': _descCtrl.text.trim(),
              'approx_work_area': _areaCtrl.text.trim(),
            });
          },
          child: const Text('Submit Report'),
        ),
      ],
    );
  }
}

class _CreateSupportRequestDialog extends StatefulWidget {
  final String language;
  const _CreateSupportRequestDialog({required this.language});

  @override
  State<_CreateSupportRequestDialog> createState() =>
      _CreateSupportRequestDialogState();
}

class _CreateSupportRequestDialogState
    extends State<_CreateSupportRequestDialog> {
  String _category = 'scheme_information';
  final TextEditingController _subjectCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Request Worker Support / Referral'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Support Category'),
                items: const [
                  DropdownMenuItem(value: 'scheme_information', child: Text('Welfare Scheme Information')),
                  DropdownMenuItem(value: 'documentation_guidance', child: Text('Documentation Guidance')),
                  DropdownMenuItem(value: 'training_enrollment', child: Text('Training Enrollment Help')),
                  DropdownMenuItem(value: 'safety_equipment', child: Text('Safety Equipment Guidance')),
                  DropdownMenuItem(value: 'cooperative_membership', child: Text('Cooperative Membership')),
                  DropdownMenuItem(value: 'digital_account', child: Text('Digital Account Help')),
                  DropdownMenuItem(value: 'approved_other', child: Text('Other Approved Support')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _category = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _subjectCtrl,
                decoration: const InputDecoration(labelText: 'Subject'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Describe how helpdesk can assist'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            if (_subjectCtrl.text.trim().length < 4 ||
                _descCtrl.text.trim().length < 8) {
              return;
            }
            Navigator.of(context).pop({
              'request_category': _category,
              'preferred_language': widget.language,
              'subject': _subjectCtrl.text.trim(),
              'description': _descCtrl.text.trim(),
            });
          },
          child: const Text('Submit Request'),
        ),
      ],
    );
  }
}

class _CreateGroupInitiativeDialog extends StatefulWidget {
  final List<GroupMembershipSummaryModel> groups;
  const _CreateGroupInitiativeDialog({required this.groups});

  @override
  State<_CreateGroupInitiativeDialog> createState() =>
      _CreateGroupInitiativeDialogState();
}

class _CreateGroupInitiativeDialogState
    extends State<_CreateGroupInitiativeDialog> {
  late String _groupId;
  String _type = 'group_training';
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _groupId = widget.groups.first.groupId;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Schedule Group Training / Safety Event'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _groupId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Collector Group'),
                items: widget.groups
                    .map(
                      (g) => DropdownMenuItem(
                        value: g.groupId,
                        child: Text(g.groupName, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _groupId = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Initiative Type'),
                items: const [
                  DropdownMenuItem(value: 'group_training', child: Text('Group Training Session')),
                  DropdownMenuItem(value: 'safety_awareness', child: Text('Safety Awareness Drive')),
                  DropdownMenuItem(value: 'shared_resource', child: Text('Shared Learning Resource')),
                  DropdownMenuItem(value: 'support_initiative', child: Text('Worker Support Initiative')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _type = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(labelText: 'Session Title'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Details (Optional)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            if (_titleCtrl.text.trim().length < 4) return;
            Navigator.of(context).pop({
              'group_id': _groupId,
              'initiative_type': _type,
              'title': _titleCtrl.text.trim(),
              if (_descCtrl.text.trim().isNotEmpty)
                'description': _descCtrl.text.trim(),
            });
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}
