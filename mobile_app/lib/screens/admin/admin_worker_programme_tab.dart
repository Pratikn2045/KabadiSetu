import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_typography.dart';
import '../../models/worker_welfare_models.dart';
import '../../services/worker_welfare_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../worker_welfare/worker_hub_screen.dart';

/// Admin Governance tab for Worker Training, Safety Incidents, Welfare Scheme
/// Verification, Support Requests & Programme Analytics (Phase 7).
class AdminWorkerProgrammeTab extends StatefulWidget {
  final WorkerWelfareClient? client;

  const AdminWorkerProgrammeTab({super.key, this.client});

  @override
  State<AdminWorkerProgrammeTab> createState() =>
      _AdminWorkerProgrammeTabState();
}

class _AdminWorkerProgrammeTabState extends State<AdminWorkerProgrammeTab> {
  WorkerWelfareClient get _client =>
      widget.client ?? WorkerWelfareService.instance;

  bool _loading = false;
  String? _error;
  String? _busyItemId;
  ProgrammeAnalyticsModel? _analytics;
  List<WelfareSchemeModel> _schemes = const [];
  List<WorkerSupportRequestModel> _supportRequests = const [];
  List<SafetyIncidentModel> _incidents = const [];
  List<GroupInitiativeModel> _initiatives = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await Future.wait([
        _client.fetchAdminAnalytics(),
        _client.fetchSchemes(includeUnverified: true),
        _client.fetchAdminSupportRequests(),
        _client.fetchIncidents(),
        _client.fetchGroupInitiatives(),
      ]);
      if (!mounted) return;
      setState(() {
        _analytics = res[0] as ProgrammeAnalyticsModel;
        _schemes = res[1] as List<WelfareSchemeModel>;
        _supportRequests = res[2] as List<WorkerSupportRequestModel>;
        _incidents = res[3] as List<SafetyIncidentModel>;
        _initiatives = res[4] as List<GroupInitiativeModel>;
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

  Future<void> _runSafeAction(
    String itemKey,
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_busyItemId != null) return;
    setState(() => _busyItemId = itemKey);
    try {
      await action();
      await _load();
      if (mounted && successMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMessage),
            backgroundColor: AppColors.primary,
          ),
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
    } finally {
      if (mounted) setState(() => _busyItemId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(AppConstants.spacingLg),
        child: ResponsivePageContainer(
          child: SkeletonCardList(itemCount: 4, cardHeight: 96),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            ElevatedButton(
              style: AdaptiveButtonStyles.inlinePrimary,
              onPressed: _load,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    final a = _analytics;
    return RefreshIndicator(
      onRefresh: _load,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Worker Training, Safety & Welfare Programme Governance',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).cardHeading,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    OutlinedButton.icon(
                      style: AdaptiveButtonStyles.inlineOutlined,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => WorkerHubScreen(client: _client),
                          ),
                        );
                      },
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('Open Worker Portal'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (a != null)
                  ResponsiveGrid(
                    mobileColumns: 2,
                    tabletColumns: 4,
                    desktopColumns: 4,
                    children: [
                      _kpi('Enrolled Workers', '${a.enrolledWorkersCount}'),
                      _kpi('Completion Rate', '${a.completionRatePct.toStringAsFixed(1)}%'),
                      _kpi('Certificates', '${a.certificatesIssued}'),
                      _kpi('Safety Checklists', '${a.safetyChecklistsLogged}'),
                      _kpi('Safety Trained', '${a.safetyTrainedWorkers}'),
                      _kpi('Reported Incidents', '${a.reportedIncidentsCount}'),
                      _kpi('Verified Schemes', '${a.verifiedActiveSchemesCount}'),
                      _kpi('Group Initiatives', '${a.groupInitiativesCount}'),
                    ],
                  ),
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Welfare Scheme Catalogue (${_schemes.length})',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: AppTypography.of(context).cardHeading,
                            ),
                          ),
                          ElevatedButton.icon(
                            style: AdaptiveButtonStyles.inlinePrimary,
                            onPressed: _busyItemId != null
                                ? null
                                : () async {
                                    final payload =
                                        await showDialog<Map<String, dynamic>>(
                                          context: context,
                                          builder: (_) =>
                                              const _AddVerifiedSchemeDialog(),
                                        );
                                    if (payload != null) {
                                      await _runSafeAction(
                                        'add_scheme',
                                        () => _client.adminUpsertScheme(payload),
                                        successMessage:
                                            'Verified welfare scheme published.',
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.verified_outlined, size: 17),
                            label: const Text('Add Verified Scheme'),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (_schemes.isEmpty)
                      const Text('No welfare schemes registered yet.')
                    else
                      ..._schemes.map(
                        (s) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(s.schemeName),
                          subtitle: Text(
                            '${s.status.toUpperCase()} • Source: ${s.sourceAuthority} • Verified: ${s.isVerified}',
                          ),
                        ),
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
                      'Worker Support & Referral Requests (${_supportRequests.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: AppTypography.of(context).cardHeading,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_supportRequests.isEmpty)
                      const Text('No support requests pending.')
                    else
                      ..._supportRequests.map(
                        (r) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${r.subject} (${r.workerName ?? r.userId})'),
                          subtitle: Text('Status: ${r.status.toUpperCase()} • ${r.description}'),
                          trailing: OutlinedButton(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: () async {
                              final upd = await showDialog<Map<String, dynamic>>(
                                context: context,
                                builder: (_) => _AdminSupportUpdateDialog(request: r),
                              );
                              if (upd != null) {
                                await _runSafeAction(
                                  r.id,
                                  () => _client.adminUpdateSupportRequest(r.id, upd),
                                  successMessage: 'Support request updated.',
                                );
                              }
                            },
                            child: const Text('Update'),
                          ),
                        ),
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
                      'Safety Incidents (${_incidents.length}) & Group Initiatives (${_initiatives.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: AppTypography.of(context).cardHeading,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_incidents.isEmpty && _initiatives.isEmpty)
                      const Text(
                        'No safety incidents or group initiatives recorded yet.',
                        style: TextStyle(color: AppColors.textSecondary),
                      ),
                    ..._incidents.map(
                      (inc) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('[${inc.status.toUpperCase()}] ${inc.hazardCategory}'),
                        subtitle: Text(inc.description),
                        trailing: inc.status == 'resolved'
                            ? const Chip(label: Text('Resolved'))
                            : OutlinedButton(
                                style: AdaptiveButtonStyles.inlineOutlined,
                                onPressed: _busyItemId != null
                                    ? null
                                    : () => _runSafeAction(
                                        inc.id,
                                        () => _client.adminReviewIncident(inc.id, {
                                          'status': 'resolved',
                                          'admin_review_notes':
                                              'Reviewed by programme administrator.',
                                        }),
                                        successMessage: 'Incident resolved.',
                                      ),
                                child: const Text('Mark Resolved'),
                              ),
                      ),
                    ),
                    ..._initiatives.map(
                      (init) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(init.title),
                        subtitle: Text(
                          '${init.groupName ?? 'Group'} • Attendance: ${init.attendanceCount}',
                        ),
                        trailing: init.adminReviewed
                            ? const Chip(label: Text('Reviewed'))
                            : OutlinedButton(
                                style: AdaptiveButtonStyles.inlineOutlined,
                                onPressed: _busyItemId != null
                                    ? null
                                    : () => _runSafeAction(
                                        init.id,
                                        () => _client.adminReviewInitiative(
                                          init.id,
                                        ),
                                        successMessage: 'Initiative approved.',
                                      ),
                                child: const Text('Approve'),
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

  Widget _kpi(String label, String value) {
    final t = AppTypography.of(context);
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: t.secondary,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: t.kpiValue,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddVerifiedSchemeDialog extends StatefulWidget {
  const _AddVerifiedSchemeDialog();

  @override
  State<_AddVerifiedSchemeDialog> createState() =>
      _AddVerifiedSchemeDialogState();
}

class _AddVerifiedSchemeDialogState extends State<_AddVerifiedSchemeDialog> {
  final _nameCtrl = TextEditingController();
  final _authCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _beneficiariesCtrl = TextEditingController(text: 'Unorganised workers');
  final _eligCtrl = TextEditingController();
  final _urlCtrl = TextEditingController(text: 'https://');
  final _sourceCtrl = TextEditingController();
  String _category = 'worker_identity';
  String? _validationError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _authCtrl.dispose();
    _descCtrl.dispose();
    _beneficiariesCtrl.dispose();
    _eligCtrl.dispose();
    _urlCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveDialog(
      title: 'Publish Verified Welfare Scheme',
      maxWidth: 480,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_validationError != null) ...[
            Text(
              _validationError!,
              style: TextStyle(
                color: AppColors.error,
                fontSize: AppTypography.of(context).secondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Official Scheme Name')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: const [
              DropdownMenuItem(value: 'worker_identity', child: Text('Worker Identity & Registration')),
              DropdownMenuItem(value: 'social_security', child: Text('Social Security')),
              DropdownMenuItem(value: 'health_accident_insurance', child: Text('Health / Accident Insurance')),
              DropdownMenuItem(value: 'pension_retirement', child: Text('Pension / Retirement')),
              DropdownMenuItem(value: 'financial_inclusion', child: Text('Financial Inclusion')),
              DropdownMenuItem(value: 'municipal_welfare', child: Text('Municipal Worker Welfare')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _category = v);
            },
          ),
          const SizedBox(height: 10),
          TextField(controller: _authCtrl, decoration: const InputDecoration(labelText: 'Issuing Department / Authority')),
          const SizedBox(height: 10),
          TextField(controller: _descCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Description')),
          const SizedBox(height: 10),
          TextField(controller: _eligCtrl, decoration: const InputDecoration(labelText: 'Eligibility Summary')),
          const SizedBox(height: 10),
          TextField(controller: _urlCtrl, decoration: const InputDecoration(labelText: 'Official Info URL (https://...)')),
          const SizedBox(height: 10),
          TextField(controller: _sourceCtrl, decoration: const InputDecoration(labelText: 'Source Authority Domain')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            if (_nameCtrl.text.trim().length < 3) {
              setState(() => _validationError = 'Enter a valid official scheme name.');
              return;
            }
            if (_authCtrl.text.trim().length < 3) {
              setState(() => _validationError = 'Enter the issuing department or authority.');
              return;
            }
            if (!_urlCtrl.text.trim().startsWith('https://')) {
              setState(() => _validationError = 'Official info URL must start with https://.');
              return;
            }
            Navigator.of(context).pop({
              'scheme_name': _nameCtrl.text.trim(),
              'issuing_authority': _authCtrl.text.trim(),
              'category': _category,
              'description': _descCtrl.text.trim(),
              'intended_beneficiaries': _beneficiariesCtrl.text.trim(),
              'eligibility_summary': _eligCtrl.text.trim(),
              'official_info_url': _urlCtrl.text.trim(),
              'source_authority': _sourceCtrl.text.trim(),
              'status': 'active',
              'mark_verified': true,
            });
          },
          child: const Text('Verify & Publish'),
        ),
      ],
    );
  }
}

class _AdminSupportUpdateDialog extends StatefulWidget {
  final WorkerSupportRequestModel request;
  const _AdminSupportUpdateDialog({required this.request});

  @override
  State<_AdminSupportUpdateDialog> createState() =>
      _AdminSupportUpdateDialogState();
}

class _AdminSupportUpdateDialogState extends State<_AdminSupportUpdateDialog> {
  late String _status;
  late final TextEditingController _visibleCtrl;
  late final TextEditingController _internalCtrl;
  late final TextEditingController _referralCtrl;

  @override
  void initState() {
    super.initState();
    _status = widget.request.status;
    _visibleCtrl = TextEditingController(text: widget.request.userVisibleNotes ?? '');
    _internalCtrl = TextEditingController(text: widget.request.internalAdminNotes ?? '');
    _referralCtrl = TextEditingController(text: widget.request.referralDetail ?? '');
  }

  @override
  void dispose() {
    _visibleCtrl.dispose();
    _internalCtrl.dispose();
    _referralCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveDialog(
      title: 'Review Support Request',
      maxWidth: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'submitted', child: Text('Submitted')),
              DropdownMenuItem(value: 'under_review', child: Text('Under Review')),
              DropdownMenuItem(value: 'more_info_required', child: Text('More Info Required')),
              DropdownMenuItem(value: 'referred', child: Text('Referred')),
              DropdownMenuItem(value: 'resolved', child: Text('Resolved')),
              DropdownMenuItem(value: 'closed', child: Text('Closed')),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _status = v);
            },
          ),
          const SizedBox(height: 10),
          TextField(controller: _referralCtrl, decoration: const InputDecoration(labelText: 'Referral Details')),
          const SizedBox(height: 10),
          TextField(controller: _visibleCtrl, decoration: const InputDecoration(labelText: 'User-Visible Note')),
          const SizedBox(height: 10),
          TextField(controller: _internalCtrl, decoration: const InputDecoration(labelText: 'Internal Admin Note (Hidden from Worker)')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        ElevatedButton(
          style: AdaptiveButtonStyles.inlinePrimary,
          onPressed: () {
            Navigator.of(context).pop({
              'status': _status,
              'referral_detail': _referralCtrl.text.trim(),
              'user_visible_notes': _visibleCtrl.text.trim(),
              'internal_admin_notes': _internalCtrl.text.trim(),
            });
          },
          child: const Text('Save Update'),
        ),
      ],
    );
  }
}
