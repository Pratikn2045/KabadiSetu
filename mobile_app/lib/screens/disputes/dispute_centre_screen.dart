import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/dispute_onboarding_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/dispute_onboarding_service.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';

/// Launches a context-aware Create Dispute modal anywhere across dashboards/transactions.
Future<DisputeCaseModel?> showCreateDisputeDialog(
  BuildContext context, {
  required String subjectType,
  String? subjectId,
  String? initialCategory,
  String? prefillTitle,
  DisputeOnboardingService? service,
}) {
  final svc = service ?? DisputeOnboardingService.instance;
  final user = AuthService.instance.currentUser;
  final cats = DisputeOnboardingService.categoriesForRole(user?.role);
  String category = initialCategory != null &&
          cats.any((c) => c.key == initialCategory)
      ? initialCategory
      : cats.first.key;
  String priority = 'normal';
  final titleCtrl = TextEditingController(text: prefillTitle ?? '');
  final descCtrl = TextEditingController();
  bool busy = false;
  String? err;

  return showDialog<DisputeCaseModel>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => ResponsiveDialog(
        title: 'Raise Complaint / Dispute',
        maxWidth: 540,
        disposeOnUnmount: [titleCtrl, descCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Subject: ${subjectType.replaceAll('_', ' ').toUpperCase()}${subjectId != null ? ' ($subjectId)' : ''}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Dispute Category'),
              items: cats
                  .map(
                    (c) => DropdownMenuItem(value: c.key, child: Text(c.value)),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) setDlg(() => category = v);
                    },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: priority,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Priority'),
              items: const [
                DropdownMenuItem(value: 'low', child: Text('Low')),
                DropdownMenuItem(value: 'normal', child: Text('Normal')),
                DropdownMenuItem(value: 'high', child: Text('High')),
                DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      if (v != null) setDlg(() => priority = v);
                    },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: titleCtrl,
              decoration: const InputDecoration(labelText: 'Summary Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Detailed Description (timeline, amounts, issue)',
              ),
            ),
            if (err != null) ...[
              const SizedBox(height: 10),
              Text(err!, style: const TextStyle(color: AppColors.error)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: busy
                ? null
                : () async {
                    if (titleCtrl.text.trim().length < 4 ||
                        descCtrl.text.trim().length < 8) {
                      setDlg(() {
                        err =
                            'Provide a clear title (min 4 chars) and description (min 8 chars).';
                      });
                      return;
                    }
                    setDlg(() {
                      busy = true;
                      err = null;
                    });
                    try {
                      final created = await svc.createDispute(
                        subjectType: subjectType,
                        subjectId: subjectId,
                        disputeCategory: category,
                        title: titleCtrl.text.trim(),
                        description: descCtrl.text.trim(),
                        priority: priority,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(created);
                    } on DisputeOnboardingException catch (e) {
                      setDlg(() {
                        busy = false;
                        err = e.message;
                      });
                    }
                  },
            child: Text(busy ? 'Submitting...' : 'Submit Case'),
          ),
        ],
      ),
    ),
  );
}

/// Role-aware Complaint & Dispute Centre (Participant & Admin Governance Queue).
class DisputeCentreScreen extends StatefulWidget {
  final DisputeOnboardingService? service;

  const DisputeCentreScreen({super.key, this.service});

  @override
  State<DisputeCentreScreen> createState() => _DisputeCentreScreenState();
}

class _DisputeCentreScreenState extends State<DisputeCentreScreen> {
  DisputeOnboardingService get _service =>
      widget.service ?? DisputeOnboardingService.instance;

  final _searchCtrl = TextEditingController();
  String? _statusFilter;
  String? _roleFilter;
  bool _loading = false;
  String? _error;

  List<DisputeCaseModel> _cases = const [];
  AdminDisputeOverviewModel? _adminOverview;

  UserModel? get _user => AuthService.instance.currentUser;
  bool get _isAdmin => _user?.role == UserRole.admin;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _load();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_isAdmin) {
        final ov = await _service.fetchAdminDisputes(
          statusFilter: _statusFilter,
          openedByRole: _roleFilter,
          query: _searchCtrl.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          _adminOverview = ov;
          _cases = ov.cases;
          _loading = false;
        });
      } else {
        final rows = await _service.listMyDisputes(statusFilter: _statusFilter);
        if (!mounted) return;
        setState(() {
          _cases = rows;
          _loading = false;
        });
      }
    } on DisputeOnboardingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final typo = AppTypography.of(context);
    final ov = _adminOverview;
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(
            _isAdmin ? 'Admin Dispute Resolution' : 'Complaint & Dispute Centre',
          ),
          actions: [
            IconButton(
              tooltip: 'Raise Account / Platform Issue',
              onPressed: () async {
                final created = await showCreateDisputeDialog(
                  context,
                  subjectType: 'account_platform',
                  service: _service,
                );
                if (created != null && mounted) _load();
              },
              icon: const Icon(Icons.add_comment_outlined),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              0,
              AppConstants.spacingMd,
              0,
              AppConstants.floatingOverlayBottomClearance,
            ),
            children: [
              ResponsivePageContainer(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isAdmin && ov != null) ...[
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _QueueCountChip('Total', ov.totalCases),
                          _QueueCountChip('Open', ov.openCount),
                          _QueueCountChip('Under Review', ov.underReviewCount),
                          _QueueCountChip('Awaiting Party', ov.awaitingPartyCount),
                          _QueueCountChip('Resolved', ov.resolvedCount),
                          _QueueCountChip('Rejected', ov.rejectedCount),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Search KS-DSP case reference or title...',
                                prefixIcon: Icon(Icons.search_rounded),
                              ),
                              onSubmitted: (_) => _load(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: AdaptiveButtonStyles.inlinePrimary,
                            onPressed: _loading ? null : _load,
                            child: const Text('Search'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in <(String?, String)>[
                          (null, 'All'),
                          ('open', 'Open'),
                          ('under_review', 'Under Review'),
                          ('awaiting_party', 'Awaiting Party'),
                          ('resolved', 'Resolved'),
                          ('rejected', 'Rejected'),
                          ('closed', 'Closed'),
                        ])
                          FilterChip(
                            selected: _statusFilter == entry.$1,
                            label: Text(entry.$2),
                            onSelected: (_) {
                              setState(() => _statusFilter = entry.$1);
                              _load();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      AppCard(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: AppColors.error),
                        ),
                      )
                    else if (_cases.isEmpty)
                      AppCard(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No disputes found for this filter.',
                              style: TextStyle(
                                fontSize: typo.cardHeading,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ElevatedButton.icon(
                              style: AdaptiveButtonStyles.inlinePrimary,
                              onPressed: () async {
                                final created = await showCreateDisputeDialog(
                                  context,
                                  subjectType: 'account_platform',
                                  service: _service,
                                );
                                if (created != null && mounted) _load();
                              },
                              icon: const Icon(Icons.report_problem_outlined),
                              label: const Text('Raise New Complaint'),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._cases.map(
                        (c) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: AppCard(
                            onTap: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => DisputeDetailScreen(
                                    disputeId: c.id,
                                    initialCase: c,
                                    service: _service,
                                  ),
                                ),
                              );
                              if (mounted) _load();
                            },
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      c.caseReference,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.primaryDark,
                                      ),
                                    ),
                                    Chip(
                                      label: Text(
                                        c.status.replaceAll('_', ' ').toUpperCase(),
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    Text(
                                      c.subjectType.replaceAll('_', ' ').toUpperCase(),
                                      style: TextStyle(
                                        fontSize: typo.statusChip,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  c.title,
                                  style: TextStyle(
                                    fontSize: typo.cardHeading,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${c.disputeCategory.replaceAll('_', ' ')} • Priority: ${c.priority.toUpperCase()} • Evidence: ${c.evidenceItems.length}',
                                  style: TextStyle(
                                    fontSize: typo.secondary,
                                    color: AppColors.textSecondary,
                                  ),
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
          ),
        ),
      ),
    );
  }
}

class _QueueCountChip extends StatelessWidget {
  final String label;
  final int count;

  const _QueueCountChip(this.label, this.count);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        children: [
          Text(
            '$count',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDark,
            ),
          ),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}

/// Detailed case timeline, private evidence upload & Admin resolution workspace.
class DisputeDetailScreen extends StatefulWidget {
  final String disputeId;
  final DisputeCaseModel? initialCase;
  final DisputeOnboardingService? service;

  const DisputeDetailScreen({
    super.key,
    required this.disputeId,
    this.initialCase,
    this.service,
  });

  @override
  State<DisputeDetailScreen> createState() => _DisputeDetailScreenState();
}

class _DisputeDetailScreenState extends State<DisputeDetailScreen> {
  DisputeOnboardingService get _service =>
      widget.service ?? DisputeOnboardingService.instance;

  final _replyCtrl = TextEditingController();
  bool _loading = false;
  bool _busy = false;
  String? _error;
  DisputeCaseModel? _case;

  bool get _isAdmin => AuthService.instance.currentUser?.role == UserRole.admin;

  @override
  void initState() {
    super.initState();
    _case = widget.initialCase;
    _refresh();
  }

  @override
  void dispose() {
    _replyCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await _service.getDisputeDetail(widget.disputeId);
      if (!mounted) return;
      setState(() {
        _case = fetched;
        _loading = false;
      });
    } on DisputeOnboardingException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _attachTextProof() async {
    final proofCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final submitted = await showDialog<({String body, String ref})>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Attach Document / Payment Proof',
        maxWidth: 460,
        disposeOnUnmount: [proofCtrl, refCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: refCtrl,
              decoration: const InputDecoration(
                labelText: 'Linked KS-RCP Receipt or KS-PAY Order (optional)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: proofCtrl,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Supporting Proof Statement / UTR Note',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () => Navigator.of(ctx).pop((
              body: proofCtrl.text.trim(),
              ref: refCtrl.text.trim(),
            )),
            child: const Text('Upload Proof'),
          ),
        ],
      ),
    );
    if (submitted == null || submitted.body.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      final bytes = Uint8List.fromList(utf8.encode(submitted.body));
      await _service.uploadEvidence(
        disputeId: widget.disputeId,
        evidenceKind: 'payment_proof',
        filename: 'proof_statement.txt',
        bytes: bytes,
        linkedReceiptCode: submitted.ref.startsWith('KS-RCP') ? submitted.ref : null,
        linkedPaymentOrderRef: submitted.ref.startsWith('KS-PAY') ? submitted.ref : null,
        caption: 'Participant proof statement',
      );
      await _refresh();
    } on DisputeOnboardingException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _attachImageProof() async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: ImageSource.gallery);
      if (xfile == null || !mounted) return;
      final bytes = await xfile.readAsBytes();
      setState(() => _busy = true);
      await _service.uploadEvidence(
        disputeId: widget.disputeId,
        evidenceKind: 'image',
        filename: xfile.name,
        bytes: bytes,
        caption: 'Uploaded photo evidence',
      );
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Upload error: $e'), backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAdminDecisionDialog(String targetStatus) async {
    final summaryCtrl = TextEditingController();
    final codeCtrl = TextEditingController(
      text: targetStatus == 'resolved' ? 'RESOLVED_BY_GOVERNANCE' : '',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Admin Decision: ${targetStatus.toUpperCase()}',
        maxWidth: 480,
        disposeOnUnmount: [summaryCtrl, codeCtrl],
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: codeCtrl,
              decoration: const InputDecoration(labelText: 'Decision Code (optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: summaryCtrl,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(labelText: 'Resolution Summary / Note'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.adminApplyAction(
        widget.disputeId,
        status: targetStatus,
        adminDecisionCode: codeCtrl.text.trim(),
        resolutionSummary: summaryCtrl.text.trim(),
      );
      await _refresh();
    } on DisputeOnboardingException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _case;
    final typo = AppTypography.of(context);
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(c?.caseReference ?? 'Dispute Details'),
          actions: [
            IconButton(
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading && c == null
              ? const Center(child: CircularProgressIndicator())
              : _error != null && c == null
              ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.error)))
              : c == null
              ? const SizedBox.shrink()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    0,
                    AppConstants.spacingMd,
                    0,
                    AppConstants.floatingOverlayBottomClearance,
                  ),
                  children: [
                    ResponsivePageContainer(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppCard(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    Chip(
                                      label: Text(
                                        c.status.replaceAll('_', ' ').toUpperCase(),
                                      ),
                                    ),
                                    Chip(label: Text('Priority: ${c.priority.toUpperCase()}')),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  c.title,
                                  style: TextStyle(
                                    fontSize: typo.sectionHeading,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(c.description),
                                const SizedBox(height: 10),
                                Text(
                                  'Opened by: ${c.openedByName ?? c.openedByUserId} (${c.openedByRole})'
                                  '${c.againstUserName != null ? ' • Against: ${c.againstUserName}' : ''}',
                                  style: TextStyle(
                                    fontSize: typo.secondary,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                if (c.resolutionSummary != null) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: AppColors.successContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Resolution (${c.adminDecisionCode ?? c.status}): ${c.resolutionSummary}',
                                      style: const TextStyle(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (c.paymentContext != null) ...[
                            const SizedBox(height: 12),
                            AppCard(
                              backgroundColor: AppColors.surfaceVariant,
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Linked Settlement Status (Read-Only)',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Tx Status: ${c.paymentContext!.paymentStatus ?? '-'} • Order: ${c.paymentContext!.orderStatus ?? '-'} '
                                    '• Amount: INR ${c.paymentContext!.orderAmountInr?.toStringAsFixed(2) ?? '-'}',
                                  ),
                                  if (c.paymentContext!.receiptCodes.isNotEmpty)
                                    Text(
                                      'Receipts: ${c.paymentContext!.receiptCodes.join(', ')}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (!c.isClosedOrRejected)
                            AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Evidence Attachments (${c.evidenceItems.length})',
                                    style: TextStyle(
                                      fontSize: typo.cardHeading,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      OutlinedButton.icon(
                                        style: AdaptiveButtonStyles.inlineOutlined,
                                        onPressed: _busy ? null : _attachImageProof,
                                        icon: const Icon(Icons.image_outlined, size: 17),
                                        label: const Text('Attach Photo'),
                                      ),
                                      OutlinedButton.icon(
                                        style: AdaptiveButtonStyles.inlineOutlined,
                                        onPressed: _busy ? null : _attachTextProof,
                                        icon: const Icon(Icons.note_add_outlined, size: 17),
                                        label: const Text('Attach Proof Statement'),
                                      ),
                                    ],
                                  ),
                                  if (c.evidenceItems.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    ...c.evidenceItems.map(
                                      (e) => Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Text(
                                          '• [${e.evidenceKind.toUpperCase()}] ${e.originalFilename} (${(e.fileSizeBytes / 1024).toStringAsFixed(1)} KB)',
                                          style: TextStyle(fontSize: typo.secondary),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (_isAdmin) ...[
                            const SizedBox(height: 12),
                            AppCard(
                              padding: const EdgeInsets.all(14),
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            await _service.adminAssignToMe(c.id);
                                            _refresh();
                                          },
                                    child: const Text('Assign to Me'),
                                  ),
                                  ElevatedButton(
                                    style: AdaptiveButtonStyles.inlinePrimary,
                                    onPressed: _busy
                                        ? null
                                        : () => _openAdminDecisionDialog('resolved'),
                                    child: const Text('Resolve Case'),
                                  ),
                                  OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _openAdminDecisionDialog('awaiting_party'),
                                    child: const Text('Request Party Info'),
                                  ),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.error,
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () => _openAdminDecisionDialog('rejected'),
                                    child: const Text('Reject'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Text(
                            'Case Timeline (${c.events.length})',
                            style: TextStyle(
                              fontSize: typo.cardHeading,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...c.events.map(
                            (ev) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                padding: const EdgeInsets.all(12),
                                backgroundColor: ev.isInternalAdminOnly
                                    ? AppColors.warningContainer
                                    : AppColors.surface,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${ev.actorName ?? ev.actorRole} • ${ev.eventType.replaceAll('_', ' ').toUpperCase()}'
                                      '${ev.isInternalAdminOnly ? ' (INTERNAL ADMIN NOTE)' : ''}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(ev.message),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (!c.isClosedOrRejected) ...[
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _replyCtrl,
                                    decoration: const InputDecoration(
                                      hintText: 'Add participant response...',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  style: AdaptiveButtonStyles.inlinePrimary,
                                  onPressed: _busy
                                      ? null
                                      : () async {
                                          if (_replyCtrl.text.trim().length < 2) {
                                            return;
                                          }
                                          setState(() => _busy = true);
                                          try {
                                            await _service.addResponse(
                                              c.id,
                                              _replyCtrl.text.trim(),
                                            );
                                            _replyCtrl.clear();
                                            await _refresh();
                                          } finally {
                                            if (mounted) {
                                              setState(() => _busy = false);
                                            }
                                          }
                                        },
                                  child: const Text('Send'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
