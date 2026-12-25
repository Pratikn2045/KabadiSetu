import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/ecosystem_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/responsive_layout.dart';
import 'qr_scanner_screen.dart';

/// Advanced QR-based ScrapDNA Material Passport scanner, traceability journey,
/// collective provenance, evidence uploader, and custody/processing tracker (Phase 5).
class ScrapDnaScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;
  final String? initialPassportCode;
  final String? initialSourceType;
  final String? initialSourceId;

  const ScrapDnaScreen({
    super.key,
    this.ecosystemService,
    this.initialPassportCode,
    this.initialSourceType,
    this.initialSourceId,
  });

  @override
  State<ScrapDnaScreen> createState() => _ScrapDnaScreenState();
}

class _ScrapDnaScreenState extends State<ScrapDnaScreen> {
  final _lookupCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController(text: 'Plastic');
  final _weightCtrl = TextEditingController();

  EcosystemService get _service =>
      widget.ecosystemService ?? EcosystemService.instance;

  ScrapDnaPassportModel? _passport;
  List<ScrapDnaPassportModel> _myPassports = [];
  bool _busy = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  Future<void> _initLoad() async {
    if (widget.initialSourceType != null &&
        widget.initialSourceId != null &&
        AuthService.instance.isAuthenticated) {
      await _issueFromSource(
        widget.initialSourceType!,
        widget.initialSourceId!,
      );
    } else if (widget.initialPassportCode != null) {
      await _lookupCode(widget.initialPassportCode!);
    }
    if (AuthService.instance.isAuthenticated && widget.ecosystemService == null) {
      await _loadMyPassports();
    }
  }

  @override
  void dispose() {
    _lookupCtrl.dispose();
    _categoryCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMyPassports() async {
    try {
      final list = await _service.fetchMyScrapDnaPassports();
      if (!mounted) return;
      setState(() => _myPassports = list);
    } catch (_) {}
  }

  Future<void> _issueFromSource(String sourceType, String sourceId) async {
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final pp = await _service.issueScrapDnaFromSource(
        sourceType: sourceType,
        sourceId: sourceId,
      );
      if (!mounted) return;
      setState(() {
        _passport = pp;
        _lookupCtrl.text = pp.passportCode;
        _busy = false;
      });
      await _loadMyPassports();
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _lookupCode([String? overrideCode]) async {
    final code = (overrideCode ?? _lookupCtrl.text).trim();
    if (code.isEmpty) return;
    if (overrideCode != null) {
      _lookupCtrl.text = overrideCode;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final isSignedIn = AuthService.instance.isAuthenticated;
      final result = await _service.lookupScrapDna(
        code,
        publicOnly: !isSignedIn,
      );
      if (!mounted) return;
      setState(() {
        _passport = result;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _scanWithCamera() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const QrScannerScreen()),
    );
    if (scanned != null && scanned.trim().isNotEmpty && mounted) {
      await _lookupCode(scanned);
    }
  }

  Future<void> _issuePassport() async {
    final weight = double.tryParse(_weightCtrl.text.trim());
    if (_categoryCtrl.text.trim().isEmpty || weight == null || weight <= 0) {
      setState(
        () => _statusMessage = 'Enter a material category and weight > 0 kg.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final created = await _service.issueScrapDna(
        materialCategory: _categoryCtrl.text.trim(),
        weightKg: weight,
      );
      if (!mounted) return;
      setState(() {
        _passport = created;
        _lookupCtrl.text = created.passportCode;
        _busy = false;
      });
      if (widget.ecosystemService == null) {
        await _loadMyPassports();
      }
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _recordStageUpdate() async {
    if (_passport == null) return;
    const stages = [
      'collected',
      'pooled',
      'auctioned',
      'transferred',
      'received_by_recycler',
      'processed',
    ];
    String chosen = stages.first;
    final notesCtrl = TextEditingController();
    final res = await showDialog<({String stage, String notes})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Record Custody Checkpoint',
          maxWidth: 440,
          disposeOnUnmount: [notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: chosen,
                isExpanded: true,
                items: stages
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => chosen = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Checkpoint Notes (optional)',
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
                stage: chosen,
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Save Checkpoint'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await _service.appendScrapDnaEvent(
        passportCode: _passport!.passportCode,
        stage: res.stage,
        notes: res.notes,
      );
      if (!mounted) return;
      setState(() {
        _passport = updated;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _transferCustody() async {
    if (_passport == null) return;
    final custodianCtrl = TextEditingController();
    final locationCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    const transferStages = ['transferred', 'received_by_recycler'];
    String stage = transferStages.first;

    final res = await showDialog<
      ({String custodian, String stage, String location, String notes})
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Transfer ScrapDNA Custody',
          maxWidth: 460,
          disposeOnUnmount: [custodianCtrl, locationCtrl, notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: custodianCtrl,
                decoration: const InputDecoration(
                  labelText: 'New Custodian User ID',
                  hintText: 'Recipient user ID',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: stage,
                isExpanded: true,
                items: transferStages
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => stage = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: locationCtrl,
                decoration: const InputDecoration(
                  labelText: 'Handover Location (optional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Handover Notes (optional)',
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
                custodian: custodianCtrl.text.trim(),
                stage: stage,
                location: locationCtrl.text.trim(),
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Confirm Transfer'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    if (res.custodian.isEmpty) {
      setState(() => _statusMessage = 'Enter the recipient custodian user ID.');
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
    });
    try {
      final updated = await _service.transferScrapDnaCustody(
        passportCode: _passport!.passportCode,
        toCustodianId: res.custodian,
        stage: res.stage,
        location: res.location,
        notes: res.notes,
      );
      if (!mounted) return;
      setState(() {
        _passport = updated;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _attachEvidencePhoto() async {
    if (_passport == null) return;
    const types = [
      'material_photo',
      'collection_photo',
      'weighment_record',
      'pickup_confirmation',
      'transport_dispatch',
      'recycler_intake_receipt',
      'processing_confirmation',
    ];
    String chosenType = 'weighment_record';
    final titleCtrl = TextEditingController(text: 'Weighment Photo');
    final notesCtrl = TextEditingController();

    final res = await showDialog<({String type, String title, String notes})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Attach Lifecycle Evidence',
          maxWidth: 460,
          disposeOnUnmount: [titleCtrl, notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: chosenType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Evidence Type'),
                items: types
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.replaceAll('_', ' ').toUpperCase()),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => chosenType = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Evidence Title'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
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
                type: chosenType,
                title: titleCtrl.text.trim(),
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Choose Photo'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    final bytes = await picked.readAsBytes();
    setState(() => _busy = true);
    try {
      final updated = await _service.uploadScrapDnaEvidence(
        passportCode: _passport!.passportCode,
        evidenceType: res.type,
        title: res.title.isEmpty ? res.type : res.title,
        bytes: bytes,
        filename: picked.name,
        notes: res.notes,
      );
      if (!mounted) return;
      setState(() {
        _passport = updated;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _recordProcessingConfirmation() async {
    if (_passport == null) return;
    const stages = [
      'received',
      'quality_inspected',
      'sorting',
      'processed',
      'recycled_recovered',
      'rejected_disposed',
    ];
    String chosen = 'quality_inspected';
    final weightCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    final res = await showDialog<({String stage, String weight, String notes})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Recycler Processing Confirmation',
          maxWidth: 460,
          disposeOnUnmount: [weightCtrl, notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: chosen,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Processing Stage'),
                items: stages
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(s.replaceAll('_', ' ').toUpperCase()),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlg(() => chosen = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: weightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Measured Facility Weight (kg, optional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Inspection / Processing Notes',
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
                stage: chosen,
                weight: weightCtrl.text.trim(),
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Confirm Stage'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await _service.updateScrapDnaProcessing(
        passportCode: _passport!.passportCode,
        processingStatus: res.stage,
        measuredWeightKg: res.weight,
        claimLevel: 'declared_by_recycler',
        notes: res.notes,
      );
      if (!mounted) return;
      setState(() {
        _passport = updated;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
  }

  Future<void> _adminAuditDialog() async {
    if (_passport == null) return;
    String statusChoice = 'independently_audited';
    String claimChoice = 'independently_certified';
    final notesCtrl = TextEditingController();

    final res = await showDialog<
      ({String status, String claim, String notes})
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => ResponsiveDialog(
          title: 'Admin Independent Audit',
          maxWidth: 460,
          disposeOnUnmount: [notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: statusChoice,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Verification Status'),
                items: const [
                  DropdownMenuItem(value: 'evidence_attached', child: Text('Evidence Attached')),
                  DropdownMenuItem(value: 'custody_verified', child: Text('Custody Verified')),
                  DropdownMenuItem(value: 'independently_audited', child: Text('Independently Audited')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => statusChoice = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: claimChoice,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Processing Claim Level'),
                items: const [
                  DropdownMenuItem(value: 'declared_by_recycler', child: Text('Declared by Recycler')),
                  DropdownMenuItem(value: 'independently_certified', child: Text('Independently Certified')),
                ],
                onChanged: (v) {
                  if (v != null) setDlg(() => claimChoice = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(labelText: 'Audit Rationale (required)'),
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
                status: statusChoice,
                claim: claimChoice,
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Record Audit'),
            ),
          ],
        ),
      ),
    );
    if (res == null || !mounted) return;
    if (res.notes.length < 3) {
      setState(() => _statusMessage = 'Audit rationale must be at least 3 characters.');
      return;
    }
    setState(() => _busy = true);
    try {
      final updated = await _service.adminAuditScrapDna(
        passportCode: _passport!.passportCode,
        verificationStatus: res.status,
        processingClaimLevel: res.claim,
        notes: res.notes,
      );
      if (!mounted) return;
      setState(() {
        _passport = updated;
        _busy = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = e.message;
        _busy = false;
      });
    }
    notesCtrl.dispose();
  }

  void _showPrivacySafeView(ScrapDnaPassportModel pp) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Privacy-Safe Public QR Card'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Code: ${pp.passportCode}', style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                'QR URI: ${pp.qrPayload}',
                style: TextStyle(fontSize: AppTypography.of(ctx).secondary),
              ),
              const Divider(height: 16),
              Text('Material: ${pp.materialCategory}${pp.materialGrade != null ? " (${pp.materialGrade})" : ""}'),
              Text('Quantity: ${pp.currentQuantity ?? pp.weightKg} ${pp.unit} • Origin City: ${pp.originCity ?? "Undisclosed"}'),
              Text('Stage: ${pp.currentStage.toUpperCase()} • Processing: ${pp.processingStatus.toUpperCase()}'),
              Text('Verification: ${pp.verificationStatus.toUpperCase()} (${pp.processingClaimLevel.replaceAll("_", " ")})'),
              Text('HMAC Signature: ${pp.signatureValid ? "Valid" : "Mismatch"} • Event Chain: ${pp.eventChainValid ? "Intact" : "Tampered"}'),
              Text('Contributors: ${pp.contributorCount} • Evidence Files: ${pp.evidenceCount} (Private files & personal identities redacted)'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;
    final isRecyclerOrAdmin =
        user?.role == UserRole.recycler || user?.role == UserRole.admin;
    final isAdmin = user?.role == UserRole.admin;

    final actionsPanel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Verify ScrapDNA Code or QR Tag',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _lookupCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Passport Code (e.g. SDNA-A1B2C3D4E5)',
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      style: AdaptiveButtonStyles.inlinePrimary,
                      onPressed: _busy ? null : () => _lookupCode(),
                      icon: const Icon(Icons.verified_outlined),
                      label: const Text('Verify Passport'),
                    ),
                    OutlinedButton.icon(
                      style: AdaptiveButtonStyles.inlineOutlined,
                      onPressed: _busy ? null : _scanWithCamera,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      label: const Text('Scan QR Camera'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (isAuthenticated) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Issue New Material Passport',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  AdaptiveFormPair(
                    gap: 10,
                    splitMinWidth: 400,
                    first: TextField(
                      controller: _categoryCtrl,
                      decoration: const InputDecoration(labelText: 'Material'),
                    ),
                    second: TextField(
                      controller: _weightCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Weight (kg)'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: AdaptiveButtonStyles.inlineOutlined,
                    onPressed: _busy ? null : _issuePassport,
                    icon: const Icon(Icons.qr_code_2_rounded),
                    label: const Text('Generate ScrapDNA Passport'),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (_myPassports.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'My Material Passports (${_myPassports.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  ..._myPassports.take(6).map(
                        (pp) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          selected: _passport?.id == pp.id,
                          leading: const Icon(Icons.qr_code_2_rounded, color: AppColors.primary),
                          title: Text('${pp.passportCode} • ${pp.materialCategory}'),
                          subtitle: Text(
                            '${pp.currentQuantity ?? pp.weightKg} ${pp.unit} • ${pp.currentStage} • ${pp.verificationStatus}',
                          ),
                          onTap: () => _lookupCode(pp.passportCode),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 10),
          Text(
            _statusMessage!,
            style: const TextStyle(color: AppColors.error),
          ),
        ],
      ],
    );

    final passportInspector = _passport == null
        ? const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.qr_code_2_rounded,
                    size: 48,
                    color: AppColors.textSecondary,
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Verify or generate a ScrapDNA passport to inspect cryptographic signature status, collective provenance, private evidence, and custody events.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          )
        : Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CustomPaint(
                        size: const Size(68, 68),
                        painter: _DeterministicQrPainter(
                          _passport!.qrPayload,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _passport!.passportCode,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${_passport!.materialCategory}${_passport!.materialGrade != null ? " (${_passport!.materialGrade})" : ""} • ${_passport!.currentQuantity ?? _passport!.weightKg.toStringAsFixed(1)} ${_passport!.unit} • ${_passport!.quality.toUpperCase()}',
                            ),
                            Text(
                              'Stage: ${_passport!.currentStage}',
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_passport!.processingStatus != 'not_started')
                              Text(
                                'Processing: ${_passport!.processingStatus} (${_passport!.processingClaimLevel.replaceAll("_", " ")})',
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).secondary,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if (_passport!.auctionCode != null)
                              Text(
                                'Auction: ${_passport!.auctionCode} (Payment: ${_passport!.auctionPaymentStatus ?? "unpaid"})',
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).secondary,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            if (_passport!.declaredVsReceivedDiffKg != null)
                              Text(
                                'Weighbridge Variance: ${_passport!.declaredVsReceivedDiffKg} kg',
                                style: TextStyle(
                                  fontSize: AppTypography.of(context).secondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Chip(
                                  label: Text(
                                    _passport!.signatureValid
                                        ? 'HMAC Valid'
                                        : 'Signature Mismatch',
                                  ),
                                  backgroundColor: _passport!.signatureValid
                                      ? AppColors.successContainer
                                      : AppColors.errorContainer,
                                ),
                                Chip(
                                  label: Text(
                                    _passport!.eventChainValid
                                        ? 'Event Chain Intact'
                                        : 'Chain Tampered',
                                  ),
                                  backgroundColor: _passport!.eventChainValid
                                      ? AppColors.successContainer
                                      : AppColors.errorContainer,
                                ),
                                Chip(
                                  label: Text(
                                    _passport!.verificationStatus
                                        .toUpperCase()
                                        .replaceAll('_', ' '),
                                  ),
                                ),
                                if (_passport!.isExpired)
                                  const Chip(
                                    label: Text('Expired'),
                                    backgroundColor: AppColors.errorContainer,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Digital Integrity (HMAC/Event Chain) verifies record authenticity; Custody/Audit status reflects physical verification; Weighment and Financial Settlement are tracked independently.',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).caption,
                                color: AppColors.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        style: AdaptiveButtonStyles.inlineOutlined,
                        onPressed: () => _showPrivacySafeView(_passport!),
                        icon: const Icon(Icons.share_outlined, size: 18),
                        label: const Text('Public QR Card'),
                      ),
                      if (isAuthenticated && !_passport!.isExpired) ...[
                        OutlinedButton.icon(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: _busy ? null : _recordStageUpdate,
                          icon: const Icon(Icons.sync_alt_rounded, size: 18),
                          label: const Text('Record Custody Stage'),
                        ),
                        ElevatedButton.icon(
                          style: AdaptiveButtonStyles.inlinePrimary,
                          onPressed: _busy ? null : _transferCustody,
                          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                          label: const Text('Transfer Custody'),
                        ),
                        OutlinedButton.icon(
                          style: AdaptiveButtonStyles.inlineOutlined,
                          onPressed: _busy ? null : _attachEvidencePhoto,
                          icon: const Icon(Icons.attach_file_rounded, size: 18),
                          label: const Text('Attach Evidence'),
                        ),
                        if (isRecyclerOrAdmin)
                          ElevatedButton.icon(
                            style: AdaptiveButtonStyles.inlinePrimary,
                            onPressed: _busy ? null : _recordProcessingConfirmation,
                            icon: const Icon(Icons.factory_outlined, size: 18),
                            label: const Text('Record Processing'),
                          ),
                        if (isAdmin)
                          OutlinedButton.icon(
                            style: AdaptiveButtonStyles.inlineOutlined,
                            onPressed: _busy ? null : _adminAuditDialog,
                            icon: const Icon(Icons.verified_user_outlined, size: 18),
                            label: const Text('Audit / Certify'),
                          ),
                      ],
                    ],
                  ),
                  if (_passport!.provenanceLinks.isNotEmpty) ...[
                    const Divider(height: 22),
                    Text(
                      'Collective Provenance (${_passport!.provenanceLinks.length} Contributors)',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    ..._passport!.provenanceLinks.map(
                      (link) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.groups_outlined, color: AppColors.primary),
                        title: Text(
                          '${link.contributorName ?? link.contributorUserId} (${link.sharePercentage}%)',
                        ),
                        subtitle: Text(
                          '${link.contributedQuantity} ${link.unit}${link.parentPassportId != null ? " • Parent Passport Linked" : ""}',
                        ),
                      ),
                    ),
                  ],
                  if (_passport!.evidences.isNotEmpty) ...[
                    const Divider(height: 22),
                    Text(
                      'Verified Evidence (${_passport!.evidences.length} Files)',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    ..._passport!.evidences.map(
                      (ev) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined, color: AppColors.primary),
                        title: Text('${ev.title} (${ev.evidenceType.replaceAll('_', ' ')})'),
                        subtitle: Text(
                          'SHA-256: ${ev.sha256Digest.length > 12 ? '${ev.sha256Digest.substring(0, 12)}...' : ev.sha256Digest} • ${(ev.fileSizeBytes / 1024).toStringAsFixed(1)} KB • ${ev.isPrivate ? "Private" : "Public"}',
                        ),
                      ),
                    ),
                  ],
                  const Divider(height: 22),
                  Text(
                    'Chain of Custody (${_passport!.events.length} events)',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 6),
                  ..._passport!.events.map(
                    (ev) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.verified_outlined,
                        color: AppColors.primary,
                      ),
                      title: Text(
                        '#${ev.sequenceNo} ${ev.stage}${ev.actorRole != null ? " • ${ev.actorRole}" : ""}',
                      ),
                      subtitle: Text(
                        [
                          ev.actorName,
                          ev.location,
                          ev.notes,
                          if (ev.recordedQuantity != null) '${ev.recordedQuantity} ${_passport!.unit}',
                          if (ev.eventHash != null)
                            'hash:${ev.eventHash!.length > 10 ? ev.eventHash!.substring(0, 10) : ev.eventHash}',
                        ].where((s) => s != null && s.isNotEmpty).join(' • '),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );

    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('ScrapDNA QR Passport')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            0,
            AppConstants.spacingMd,
            0,
            AppConstants.floatingOverlayBottomClearance,
          ),
          child: ResponsivePageContainer(
            desktopMaxWidth: 1320,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_busy) ...[
                  const ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(4)),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),
                  const SizedBox(height: 12),
                ],
                FadeSlideEntrance(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth >= 880) {
                        return ResponsiveSplitView(
                          primaryFlex: 5,
                          secondaryFlex: 6,
                          splitMinWidth: 880,
                          primary: actionsPanel,
                          secondary: passportInspector,
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          actionsPanel,
                          if (_passport != null) ...[
                            const SizedBox(height: 14),
                            passportInspector,
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Deterministic 9x9 visual QR-style barcode matrix rendered from passport payload.
class _DeterministicQrPainter extends CustomPainter {
  final String payload;

  const _DeterministicQrPainter(this.payload);

  @override
  void paint(Canvas canvas, Size size) {
    const grid = 9;
    final cell = size.width / grid;
    final paint = Paint()..color = AppColors.textPrimary;
    final codeUnits = payload.codeUnits;

    for (var r = 0; r < grid; r++) {
      for (var c = 0; c < grid; c++) {
        final isFinder = (r < 3 && c < 3) ||
            (r < 3 && c >= grid - 3) ||
            (r >= grid - 3 && c < 3);
        final hashBit = codeUnits.isEmpty
            ? 0
            : (codeUnits[(r * grid + c) % codeUnits.length] + r * 7 + c * 13) %
                2;
        if (isFinder || hashBit == 1) {
          canvas.drawRect(
            Rect.fromLTWH(c * cell, r * cell, cell - 0.5, cell - 0.5),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DeterministicQrPainter oldDelegate) =>
      oldDelegate.payload != payload;
}
