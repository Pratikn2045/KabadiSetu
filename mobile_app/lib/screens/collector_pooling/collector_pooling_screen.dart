import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/collector_business_models.dart';
import '../../models/collector_pooling_models.dart';
import '../../services/auth_service.dart';
import '../../services/collector_business_service.dart';
import '../../services/collector_pooling_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/responsive_layout.dart';

class CollectorPoolingScreen extends StatefulWidget {
  const CollectorPoolingScreen({super.key});

  @override
  State<CollectorPoolingScreen> createState() => _CollectorPoolingScreenState();
}

class _CollectorPoolingScreenState extends State<CollectorPoolingScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _loading = true;
  String? _error;
  bool _mineGroupsOnly = false;
  String _poolStatusFilter = 'all';

  List<CollectorGroupModel> _groups = [];
  List<ScrapPoolModel> _pools = [];
  CollectorPoolMatchResponseModel? _myMatches;
  List<CollectorInventoryItemModel> _myInventory = [];

  CollectorGroupModel? _selectedDesktopGroup;
  ScrapPoolModel? _selectedDesktopPool;
  PoolCollectorMatchResponseModel? _selectedDesktopPoolRecs;
  bool _loadingDesktopGroup = false;
  bool _loadingDesktopPool = false;
  final TextEditingController _desktopInviteCtrl = TextEditingController();

  static const _inlinePrimaryStyle = AdaptiveButtonStyles.inlinePrimary;

  static const _inlineOutlinedStyle = AdaptiveButtonStyles.inlineOutlined;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _desktopInviteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final svc = CollectorPoolingService.instance;
      final results = await Future.wait([
        svc.fetchGroups(mineOnly: _mineGroupsOnly),
        svc.fetchPools(
          statusFilter:
              _poolStatusFilter == 'all' ? null : _poolStatusFilter,
        ),
        svc.fetchMyPoolMatches(),
      ]);
      List<CollectorInventoryItemModel> inventory = const [];
      try {
        inventory = await CollectorBusinessService.instance
            .fetchInventory(availableOnly: true);
      } catch (_) {
        // Inventory preload is best-effort for contribution proposals.
      }
      if (!mounted) return;
      setState(() {
        _groups = results[0] as List<CollectorGroupModel>;
        _pools = results[1] as List<ScrapPoolModel>;
        _myMatches = results[2] as CollectorPoolMatchResponseModel;
        _myInventory = inventory;
        _loading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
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

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : AppColors.primary,
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'open':
        return const Color(0xFF1565C0);
      case 'collecting':
        return const Color(0xFF2E7D32);
      case 'ready':
        return const Color(0xFFEF6C00);
      case 'completed':
        return const Color(0xFF00695C);
      case 'cancelled':
      case 'rejected':
      case 'withdrawn':
        return const Color(0xFFC62828);
      case 'reserved':
        return const Color(0xFF6A1B9A);
      case 'accepted':
        return const Color(0xFF2E7D32);
      default:
        return Colors.blueGrey;
    }
  }

  Widget _statusChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: AppTypography.of(context).statusChip,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Future<void> _showCreateGroupDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final cityCtrl = TextEditingController(
      text: AuthService.instance.currentUser?.city ?? '',
    );
    final areaCtrl = TextEditingController(
      text: AuthService.instance.currentUser?.area ?? '',
    );
    String? primaryMaterial = 'plastic';

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ResponsiveDialog(
          title: 'Create Collector Group',
          disposeOnUnmount: [nameCtrl, descCtrl, cityCtrl, areaCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Group Name *',
                  hintText: 'e.g. East Delhi PET Collective',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: primaryMaterial,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Primary Material Focus',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'plastic',
                    child: Text('Plastic', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'paper',
                    child: Text('Paper', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'metal',
                    child: Text('Metal', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'glass',
                    child: Text('Glass', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'cardboard',
                    child: Text('Cardboard', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (v) => setDialogState(() => primaryMaterial = v),
              ),
              const SizedBox(height: 12),
              AdaptiveFormPair(
                gap: 10,
                splitMinWidth: 420,
                first: TextField(
                  controller: cityCtrl,
                  decoration: const InputDecoration(labelText: 'City'),
                ),
                second: TextField(
                  controller: areaCtrl,
                  decoration: const InputDecoration(labelText: 'Area / Zone'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Description'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.length < 2) {
                  _showSnack('Enter a valid group name.', isError: true);
                  return;
                }
                try {
                  await CollectorPoolingService.instance.createGroup(
                    name: name,
                    description: descCtrl.text.trim(),
                    city: cityCtrl.text.trim(),
                    area: areaCtrl.text.trim(),
                    primaryMaterial: primaryMaterial,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Create Group'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      _showSnack('Collector group created.');
      await _loadAll();
    }
  }

  Future<void> _showCreatePoolDialog({String? preselectedGroupId}) async {
    final activeGroups = _groups
        .where((g) => g.myMembershipStatus == 'active')
        .toList();
    if (activeGroups.isEmpty) {
      _showSnack(
        'Join or create an active collector group before creating a scrap pool.',
        isError: true,
      );
      return;
    }

    String selectedGroupId = preselectedGroupId ?? activeGroups.first.id;
    final titleCtrl = TextEditingController();
    final gradeCtrl = TextEditingController();
    final targetCtrl = TextEditingController(text: '200');
    final thresholdCtrl = TextEditingController(text: '100');
    final notesCtrl = TextEditingController();
    String material = 'plastic';
    String quality = 'any';
    String unit = 'kg';
    bool openImmediately = true;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ResponsiveDialog(
          title: 'Create Scrap Pool',
          disposeOnUnmount: [
            titleCtrl,
            gradeCtrl,
            targetCtrl,
            thresholdCtrl,
            notesCtrl,
          ],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedGroupId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Collector Group *'),
                items: activeGroups
                    .map(
                      (g) => DropdownMenuItem(
                        value: g.id,
                        child: Text(g.name, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedGroupId = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Pool Title *',
                  hintText: 'e.g. Clean PET Bottles Batch',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: material,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Material *'),
                items: const [
                  DropdownMenuItem(value: 'plastic', child: Text('Plastic')),
                  DropdownMenuItem(value: 'paper', child: Text('Paper')),
                  DropdownMenuItem(value: 'metal', child: Text('Metal')),
                  DropdownMenuItem(value: 'glass', child: Text('Glass')),
                  DropdownMenuItem(value: 'cardboard', child: Text('Cardboard')),
                ],
                onChanged: (v) {
                  if (v != null) setDialogState(() => material = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: gradeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Material Grade (optional)',
                  hintText: 'e.g. pet_clear, occ_11',
                ),
              ),
              const SizedBox(height: 12),
              AdaptiveFormPair(
                gap: 10,
                splitMinWidth: 420,
                first: DropdownButtonFormField<String>(
                  initialValue: quality,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Quality'),
                  items: const [
                    DropdownMenuItem(
                      value: 'any',
                      child: Text('Any', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'clean',
                      child: Text('Clean', overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'mixed',
                      child: Text('Mixed', overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => quality = v);
                  },
                ),
                second: DropdownButtonFormField<String>(
                  initialValue: unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: const [
                    DropdownMenuItem(value: 'kg', child: Text('kg')),
                    DropdownMenuItem(value: 'ton', child: Text('ton')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => unit = v);
                  },
                ),
              ),
              const SizedBox(height: 12),
              AdaptiveFormPair(
                gap: 10,
                splitMinWidth: 420,
                first: TextField(
                  controller: thresholdCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Min Threshold *',
                  ),
                ),
                second: TextField(
                  controller: targetCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Target Qty *',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: openImmediately,
                onChanged: (v) =>
                    setDialogState(() => openImmediately = v ?? true),
                title: const Text('Open immediately for contributions'),
              ),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                final title = titleCtrl.text.trim();
                final target = double.tryParse(targetCtrl.text.trim()) ?? 0;
                final threshold = double.tryParse(thresholdCtrl.text.trim()) ?? 0;
                if (title.length < 3 || target <= 0 || threshold <= 0) {
                  _showSnack(
                    'Enter a valid title, positive threshold, and target quantity.',
                    isError: true,
                  );
                  return;
                }
                if (threshold > target) {
                  _showSnack(
                    'Minimum threshold cannot exceed target quantity.',
                    isError: true,
                  );
                  return;
                }
                try {
                  await CollectorPoolingService.instance.createPool(
                    groupId: selectedGroupId,
                    title: title,
                    materialCategory: material,
                    materialGrade: gradeCtrl.text.trim(),
                    acceptedQuality: quality,
                    unit: unit,
                    targetQuantity: target,
                    minThresholdQuantity: threshold,
                    notes: notesCtrl.text.trim(),
                    openImmediately: openImmediately,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Create Pool'),
            ),
          ],
        ),
      ),
    );
    if (created == true) {
      _showSnack('Scrap pool created.');
      await _loadAll();
    }
  }

  Future<void> _selectDesktopGroup(String groupId) async {
    setState(() => _loadingDesktopGroup = true);
    try {
      final fresh =
          await CollectorPoolingService.instance.fetchGroupDetail(groupId);
      if (!mounted) return;
      setState(() {
        _selectedDesktopGroup = fresh;
        _loadingDesktopGroup = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() => _loadingDesktopGroup = false);
      _showSnack(e.message, isError: true);
    }
  }

  Future<void> _selectDesktopPool(String poolId) async {
    setState(() => _loadingDesktopPool = true);
    try {
      final svc = CollectorPoolingService.instance;
      final fresh = await svc.fetchPoolDetail(poolId);
      PoolCollectorMatchResponseModel? freshRecs;
      try {
        freshRecs = await svc.fetchPoolRecommendations(poolId);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _selectedDesktopPool = fresh;
        _selectedDesktopPoolRecs = freshRecs;
        _loadingDesktopPool = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() => _loadingDesktopPool = false);
      _showSnack(e.message, isError: true);
    }
  }

  List<Widget> _buildGroupDetailChildren({
    required CollectorGroupModel detail,
    required String currentUserId,
    required TextEditingController inviteCtrl,
    required Future<void> Function() onRefresh,
    VoidCallback? onCloseForCreatePool,
  }) {
    final isLeader = detail.leaderUserId == currentUserId ||
        detail.myMemberRole == 'leader';
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              detail.name,
              style: TextStyle(
                fontSize: AppTypography.of(context).cardHeading,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _statusChip(
            detail.isActive ? 'active' : 'inactive',
            detail.isActive ? AppColors.primary : Colors.grey,
          ),
        ],
      ),
      if (detail.description != null) ...[
        const SizedBox(height: 6),
        Text(detail.description!),
      ],
      const SizedBox(height: 8),
      Text(
        'Leader: ${detail.leaderName}'
        '${detail.city != null ? ' • ${detail.city}' : ''}'
        '${detail.area != null ? ' (${detail.area})' : ''}',
        style: TextStyle(
          fontSize: AppTypography.of(context).secondary,
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (detail.myMembershipStatus == 'invited')
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await CollectorPoolingService.instance.acceptInvite(detail.id);
                  await onRefresh();
                  await _loadAll();
                  _showSnack('Invitation accepted.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Accept Invite'),
            ),
          if (detail.myMembershipStatus == null ||
              detail.myMembershipStatus == 'left')
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await CollectorPoolingService.instance.joinGroup(detail.id);
                  await onRefresh();
                  await _loadAll();
                  _showSnack('Joined collector group.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Join Group'),
            ),
          if (detail.myMembershipStatus == 'active') ...[
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () {
                onCloseForCreatePool?.call();
                _showCreatePoolDialog(preselectedGroupId: detail.id);
              },
              child: const Text('Create Pool'),
            ),
            OutlinedButton(
              style: _inlineOutlinedStyle,
              onPressed: () async {
                try {
                  await CollectorPoolingService.instance.leaveGroup(detail.id);
                  await onRefresh();
                  await _loadAll();
                  _showSnack('Left collector group.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Leave Group'),
            ),
          ],
        ],
      ),
      if (isLeader) ...[
        const Divider(height: 24),
        const Text(
          'Invite Collector',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: inviteCtrl,
                decoration: const InputDecoration(
                  hintText: 'Collector email or phone',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                final target = inviteCtrl.text.trim();
                if (target.isEmpty) return;
                try {
                  await CollectorPoolingService.instance.inviteGroupMember(
                    groupId: detail.id,
                    emailOrPhone: target,
                  );
                  inviteCtrl.clear();
                  await onRefresh();
                  _showSnack('Collector invited.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Invite'),
            ),
          ],
        ),
      ],
      const Divider(height: 24),
      Text(
        'Group Members (${detail.members.length})',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      for (final m in detail.members)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: AppColors.primary.withValues(alpha: 0.12),
            child: Text(
              m.collectorName.isNotEmpty
                  ? m.collectorName[0].toUpperCase()
                  : 'C',
              style: const TextStyle(color: AppColors.primary),
            ),
          ),
          title: Text(m.collectorName),
          subtitle: Text(
            '${m.memberRole.toUpperCase()} • ${m.collectorCity ?? 'City N/A'}',
          ),
          trailing: _statusChip(m.status, _statusColor(m.status)),
        ),
    ];
  }

  Future<void> _openGroupDetailSheet(String groupId) async {
    if (ScreenSize.of(context) == ScreenSize.desktop) {
      await _selectDesktopGroup(groupId);
      return;
    }
    try {
      var detail =
          await CollectorPoolingService.instance.fetchGroupDetail(groupId);
      if (!mounted) return;
      final currentUserId = AuthService.instance.currentUser?.id ?? '';
      final inviteCtrl = TextEditingController();

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 720),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> refreshGroup() async {
              final fresh = await CollectorPoolingService.instance
                  .fetchGroupDetail(detail.id);
              if (ctx.mounted) setSheetState(() => detail = fresh);
            }

            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.45,
              maxChildSize: 0.94,
              expand: false,
              builder: (_, scrollCtrl) => ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.all(16),
                children: _buildGroupDetailChildren(
                  detail: detail,
                  currentUserId: currentUserId,
                  inviteCtrl: inviteCtrl,
                  onRefresh: refreshGroup,
                  onCloseForCreatePool: () => Navigator.of(ctx).pop(),
                ),
              ),
            );
          },
        ),
      );
    } on EcosystemException catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  Future<void> _showContributeDialog(
    ScrapPoolModel pool,
    VoidCallback onContributed,
  ) async {
    final compatibleLots = _myInventory
        .where(
          (lot) =>
              lot.materialCategory.toLowerCase() ==
                  pool.materialCategory.toLowerCase() &&
              lot.unit.toLowerCase() == pool.unit.toLowerCase() &&
              lot.availableQuantity > 0,
        )
        .toList();

    String sourceType =
        compatibleLots.isNotEmpty ? 'inventory_lot' : 'direct_collection';
    String? selectedLotId =
        compatibleLots.isNotEmpty ? compatibleLots.first.id : null;
    final qtyCtrl = TextEditingController(
      text: compatibleLots.isNotEmpty
          ? compatibleLots.first.availableQuantity.toStringAsFixed(1)
          : '',
    );
    final gradeCtrl = TextEditingController(text: pool.materialGrade ?? '');
    final locationCtrl = TextEditingController(
      text: AuthService.instance.currentUser?.area ??
          AuthService.instance.currentUser?.city ??
          '',
    );
    final notesCtrl = TextEditingController();
    String quality =
        pool.acceptedQuality == 'mixed' ? 'mixed' : 'clean';
    bool consentConfirmed = false;

    final submitted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Contribute ${pool.materialCategory.toUpperCase()}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: sourceType,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Source Type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'inventory_lot',
                      child: Text(
                        'Existing Collector Inventory Lot',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'pickup',
                      child: Text(
                        'Household Pickup Batch',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'direct_collection',
                      child: Text(
                        'Direct Collection Lot',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => sourceType = v);
                  },
                ),
                if (sourceType == 'inventory_lot') ...[
                  const SizedBox(height: 10),
                  if (compatibleLots.isEmpty)
                    Text(
                      'No compatible available inventory lot found for this pool. '
                      'Add stock in Business Hub or choose Pickup / Direct Collection.',
                      style: TextStyle(
                        color: AppColors.error,
                        fontSize: AppTypography.of(ctx).secondary,
                      ),
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue: selectedLotId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Compatible Inventory Lot',
                      ),
                      items: compatibleLots
                          .map(
                            (lot) => DropdownMenuItem(
                              value: lot.id,
                              child: Text(
                                '${lot.availableQuantity.toStringAsFixed(1)} ${lot.unit} (${lot.acquisitionSource})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        setDialogState(() {
                          selectedLotId = v;
                          final lot = compatibleLots.firstWhere(
                            (e) => e.id == v,
                            orElse: () => compatibleLots.first,
                          );
                          qtyCtrl.text = lot.availableQuantity.toStringAsFixed(1);
                        });
                      },
                    ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Quantity (${pool.unit}) *',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: quality,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Quality'),
                        items: const [
                          DropdownMenuItem(value: 'clean', child: Text('Clean')),
                          DropdownMenuItem(value: 'mixed', child: Text('Mixed')),
                        ],
                        onChanged: (v) {
                          if (v != null) setDialogState(() => quality = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: gradeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Grade',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(labelText: 'Location / Area'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: consentConfirmed,
                  onChanged: (v) =>
                      setDialogState(() => consentConfirmed = v ?? false),
                  title: Text(
                    'I voluntarily consent to contribute this material to the group pool.',
                    style: TextStyle(fontSize: AppTypography.of(ctx).secondary),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                if (qty <= 0) {
                  _showSnack('Enter a valid positive quantity.', isError: true);
                  return;
                }
                if (!consentConfirmed) {
                  _showSnack(
                    'Explicit contribution consent is required.',
                    isError: true,
                  );
                  return;
                }
                try {
                  await CollectorPoolingService.instance.proposeContribution(
                    poolId: pool.id,
                    inventoryItemId:
                        sourceType == 'inventory_lot' ? selectedLotId : null,
                    materialCategory: pool.materialCategory,
                    materialGrade: gradeCtrl.text.trim(),
                    quality: quality,
                    quantity: qty,
                    unit: pool.unit,
                    sourceType: sourceType,
                    location: locationCtrl.text.trim(),
                    notes: notesCtrl.text.trim(),
                    consentConfirmed: consentConfirmed,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Propose Contribution'),
            ),
          ],
        ),
      ),
    );
    if (submitted == true) {
      _showSnack('Contribution proposed.');
      onContributed();
    }
  }

  List<Widget> _buildPoolDetailChildren({
    required ScrapPoolModel detail,
    required PoolCollectorMatchResponseModel? recs,
    required String currentUserId,
    required Future<void> Function() onRefresh,
  }) {
    final svc = CollectorPoolingService.instance;
    final breakdown = detail.inventoryBreakdown;
    final matchingGroupList =
        _groups.where((g) => g.id == detail.groupId).toList();
    final matchingGroup =
        matchingGroupList.isNotEmpty ? matchingGroupList.first : null;
    final isPoolManager = detail.createdByUserId == currentUserId ||
        matchingGroup?.myMemberRole == 'leader' ||
        matchingGroup?.leaderUserId == currentUserId;
    final hasMyActiveContrib = detail.contributions.any(
      (c) =>
          c.collectorUserId == currentUserId &&
          (c.status == 'accepted' || c.status == 'reserved') &&
          !c.memberApprovedForCommit,
    );

    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail.title,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).cardHeading,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${detail.groupName} • ${detail.materialCategory.toUpperCase()}'
                  '${detail.materialGrade != null ? ' (${detail.materialGrade})' : ''}'
                  ' • Quality: ${detail.acceptedQuality}',
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          _statusChip(detail.status, _statusColor(detail.status)),
        ],
      ),
      const SizedBox(height: 12),
      LinearProgressIndicator(
        value: detail.targetQuantity > 0
            ? (detail.totalCommittedQuantity / detail.targetQuantity)
                .clamp(0.0, 1.0)
            : 0.0,
        minHeight: 8,
        borderRadius: BorderRadius.circular(4),
      ),
      const SizedBox(height: 8),
      Text(
        detail.status == 'completed'
            ? 'Completed: ${detail.completedQuantity.toStringAsFixed(1)} / '
                '${detail.targetQuantity.toStringAsFixed(1)} ${detail.unit} '
                '(Min Threshold: ${detail.minThresholdQuantity.toStringAsFixed(1)} ${detail.unit})'
            : 'Committed: ${detail.totalCommittedQuantity.toStringAsFixed(1)} / '
                '${detail.targetQuantity.toStringAsFixed(1)} ${detail.unit} '
                '(Min Threshold: ${detail.minThresholdQuantity.toStringAsFixed(1)} ${detail.unit})',
        style: TextStyle(
          fontSize: AppTypography.of(context).secondary,
          fontWeight: FontWeight.w600,
        ),
      ),
      if (detail.contributions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (detail.status == 'completed')
              _statusChip(
                detail.allContributorsApprovedForCommit
                    ? 'All Contributors Approved'
                    : 'Approval Incomplete',
                detail.allContributorsApprovedForCommit
                    ? const Color(0xFF00695C)
                    : const Color(0xFFC62828),
              )
            else if (detail.status == 'ready' || detail.status == 'collecting')
              _statusChip(
                detail.allContributorsApprovedForCommit
                    ? 'All Approved'
                    : 'Approvals Pending',
                detail.allContributorsApprovedForCommit
                    ? const Color(0xFF2E7D32)
                    : const Color(0xFFEF6C00),
              ),
          ],
        ),
      ],
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _metricBox(
            'Proposed',
            '${detail.proposedQuantity.toStringAsFixed(1)} ${detail.unit}',
          ),
          _metricBox(
            'Available',
            '${detail.availableQuantity.toStringAsFixed(1)} ${detail.unit}',
          ),
          _metricBox(
            'Reserved',
            '${detail.reservedQuantity.toStringAsFixed(1)} ${detail.unit}',
          ),
          _metricBox(
            'Withdrawn',
            '${detail.withdrawnQuantity.toStringAsFixed(1)} ${detail.unit}',
          ),
          _metricBox(
            'Completed',
            '${detail.completedQuantity.toStringAsFixed(1)} ${detail.unit}',
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (detail.status == 'draft' && isPoolManager)
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await svc.openPool(detail.id);
                  await onRefresh();
                  _showSnack('Pool opened for contributions.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Open Pool'),
            ),
          if (detail.status == 'open' || detail.status == 'collecting')
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () => _showContributeDialog(detail, onRefresh),
              child: const Text('Propose Contribution'),
            ),
          if ((detail.status == 'open' || detail.status == 'collecting') &&
              isPoolManager)
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await svc.markPoolReady(detail.id);
                  await onRefresh();
                  _showSnack('Pool marked Ready & inventory reserved.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Mark Ready'),
            ),
          if (hasMyActiveContrib)
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await svc.approvePoolCommit(detail.id);
                  await onRefresh();
                  _showSnack('Commit approval recorded.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Approve Commit'),
            ),
          if (detail.status == 'ready' && isPoolManager)
            ElevatedButton(
              style: _inlinePrimaryStyle,
              onPressed: () async {
                try {
                  await svc.completePool(detail.id);
                  await onRefresh();
                  _showSnack('Scrap pool completed.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Complete Pool'),
            ),
          if (detail.status != 'completed' &&
              detail.status != 'cancelled' &&
              isPoolManager)
            OutlinedButton(
              style: _inlineOutlinedStyle,
              onPressed: () async {
                try {
                  await svc.cancelPool(detail.id);
                  await onRefresh();
                  _showSnack('Pool cancelled and lots released.');
                } on EcosystemException catch (e) {
                  _showSnack(e.message, isError: true);
                }
              },
              child: const Text('Cancel Pool'),
            ),
        ],
      ),
      if (breakdown != null && breakdown.contributorAttribution.isNotEmpty) ...[
        const Divider(height: 24),
        const Text(
          'Contributor Attribution & Ownership Share',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        for (final c in breakdown.contributorAttribution)
          _buildContributorAttributionTile(detail, c),
      ],
      const Divider(height: 24),
      Text(
        'Contributions (${detail.contributions.length})',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      if (detail.contributions.isEmpty)
        const Text(
          'No contributions proposed yet.',
          style: TextStyle(color: AppColors.textSecondary),
        )
      else
        for (final contrib in detail.contributions)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${contrib.collectorName} • ${contrib.quantity.toStringAsFixed(1)} ${contrib.unit}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      _statusChip(contrib.status, _statusColor(contrib.status)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Quality: ${contrib.quality} • Source: ${contrib.sourceType} • Date: ${contrib.contributionDate}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (contrib.status == 'accepted' ||
                      contrib.status == 'reserved' ||
                      contrib.status == 'completed') ...[
                    const SizedBox(height: 4),
                    Text(
                      contrib.memberApprovedForCommit
                          ? 'Approval: APPROVED${contrib.approvedAt != null ? ' (${_formatTimestamp(contrib.approvedAt!)})' : ''}'
                          : 'Approval: PENDING',
                      style: TextStyle(
                        fontSize: AppTypography.of(context).secondary,
                        fontWeight: FontWeight.w600,
                        color: contrib.memberApprovedForCommit
                            ? const Color(0xFF00695C)
                            : const Color(0xFFEF6C00),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (contrib.status == 'proposed' && isPoolManager) ...[
                        ElevatedButton(
                          style: _inlinePrimaryStyle,
                          onPressed: () async {
                            try {
                              await svc.acceptContribution(
                                detail.id,
                                contrib.id,
                              );
                              await onRefresh();
                            } on EcosystemException catch (e) {
                              _showSnack(e.message, isError: true);
                            }
                          },
                          child: const Text('Accept'),
                        ),
                        OutlinedButton(
                          style: _inlineOutlinedStyle,
                          onPressed: () async {
                            try {
                              await svc.rejectContribution(
                                detail.id,
                                contrib.id,
                              );
                              await onRefresh();
                            } on EcosystemException catch (e) {
                              _showSnack(e.message, isError: true);
                            }
                          },
                          child: const Text('Reject'),
                        ),
                      ],
                      if ((contrib.status == 'proposed' ||
                              contrib.status == 'accepted') &&
                          contrib.collectorUserId == currentUserId)
                        OutlinedButton(
                          style: _inlineOutlinedStyle,
                          onPressed: () async {
                            try {
                              await svc.withdrawContribution(
                                detail.id,
                                contrib.id,
                              );
                              await onRefresh();
                            } on EcosystemException catch (e) {
                              _showSnack(e.message, isError: true);
                            }
                          },
                          child: const Text('Withdraw'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      if (recs != null) ...[
        const Divider(height: 24),
        const Text(
          'Smart Collector Matching',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          recs.distanceNote,
          style: TextStyle(
            fontSize: AppTypography.of(context).caption,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        for (final cand in recs.recommendations)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${cand.collectorName} (${cand.suitabilityScore.toStringAsFixed(0)}%)',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      _statusChip(
                        cand.participationStatus == 'confirmed_member'
                            ? 'Confirmed Member'
                            : 'Candidate',
                        cand.participationStatus == 'confirmed_member'
                            ? AppColors.primary
                            : Colors.indigo,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Compatible Stock: ${cand.compatibleAvailableQuantity.toStringAsFixed(1)} ${cand.unit}'
                    '${cand.distanceKm != null ? ' • ${cand.distanceKm!.toStringAsFixed(1)} km' : ''}'
                    ' • ${cand.matchReasons.join(' • ')}',
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
      if (detail.lifecycleEvents.isNotEmpty) ...[
        const Divider(height: 24),
        const Text(
          'Pool Audit Trail',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        for (final ev in detail.lifecycleEvents)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              '• ${ev.eventType}${ev.notes != null ? ': ${ev.notes}' : ''}',
              style: TextStyle(
                fontSize: AppTypography.of(context).secondary,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    ];
  }

  Future<void> _openPoolDetailSheet(String poolId) async {
    if (ScreenSize.of(context) == ScreenSize.desktop) {
      await _selectDesktopPool(poolId);
      if (_tabController.index != 1) {
        _tabController.animateTo(1);
      }
      return;
    }
    try {
      final svc = CollectorPoolingService.instance;
      var detail = await svc.fetchPoolDetail(poolId);
      PoolCollectorMatchResponseModel? recs;
      try {
        recs = await svc.fetchPoolRecommendations(poolId);
      } catch (_) {}
      if (!mounted) return;
      final currentUserId = AuthService.instance.currentUser?.id ?? '';

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 740),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> refreshPool() async {
              final fresh = await svc.fetchPoolDetail(detail.id);
              PoolCollectorMatchResponseModel? freshRecs;
              try {
                freshRecs = await svc.fetchPoolRecommendations(detail.id);
              } catch (_) {}
              if (ctx.mounted) {
                setSheetState(() {
                  detail = fresh;
                  if (freshRecs != null) recs = freshRecs;
                });
              }
              await _loadAll();
            }

            return Theme(
              data: AppTheme.themeForContext(ctx),
              child: DraggableScrollableSheet(
                initialChildSize: 0.85,
                minChildSize: 0.5,
                maxChildSize: 0.95,
                expand: false,
                builder: (_, scrollCtrl) => SingleChildScrollView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _buildPoolDetailChildren(
                      detail: detail,
                      recs: recs,
                      currentUserId: currentUserId,
                      onRefresh: refreshPool,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    } on EcosystemException catch (e) {
      _showSnack(e.message, isError: true);
    }
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final mm = local.month.toString().padLeft(2, '0');
    final dd = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$mm-$dd $hh:$min';
  }

  Widget _buildContributorAttributionTile(
    ScrapPoolModel detail,
    PoolContributorSummaryModel c,
  ) {
    final memberContribs = detail.contributions
        .where(
          (item) =>
              item.collectorUserId == c.collectorUserId &&
              (item.status == 'accepted' ||
                  item.status == 'reserved' ||
                  item.status == 'completed'),
        )
        .toList();
    final isApproved = memberContribs.isNotEmpty
        ? memberContribs.every((item) => item.memberApprovedForCommit)
        : c.allActiveApprovedForCommit;
    DateTime? latestApproved = c.latestApprovedAt;
    for (final item in memberContribs) {
      if (item.approvedAt != null &&
          (latestApproved == null || item.approvedAt!.isAfter(latestApproved))) {
        latestApproved = item.approvedAt;
      }
    }

    final qtyParts = <String>[];
    if (c.activeQuantity > 0) {
      qtyParts.add(
        'Active: ${c.activeQuantity.toStringAsFixed(1)} ${detail.unit}',
      );
    }
    if (c.completedQuantity > 0) {
      qtyParts.add(
        'Completed: ${c.completedQuantity.toStringAsFixed(1)} ${detail.unit}',
      );
    }
    if (qtyParts.isEmpty && c.proposedQuantity > 0) {
      qtyParts.add(
        'Proposed: ${c.proposedQuantity.toStringAsFixed(1)} ${detail.unit}',
      );
    }
    if (qtyParts.isEmpty && c.withdrawnQuantity > 0) {
      qtyParts.add(
        'Withdrawn: ${c.withdrawnQuantity.toStringAsFixed(1)} ${detail.unit}',
      );
    }

    late final String badgeLabel;
    late final Color badgeColor;
    if (c.completedQuantity > 0 && c.activeQuantity == 0) {
      badgeLabel = isApproved ? 'COMPLETED • APPROVED' : 'APPROVAL MISSING';
      badgeColor =
          isApproved ? const Color(0xFF00695C) : const Color(0xFFC62828);
    } else if (c.activeQuantity > 0) {
      badgeLabel = isApproved ? 'APPROVED' : 'APPROVAL PENDING';
      badgeColor =
          isApproved ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00);
    } else if (c.proposedQuantity > 0) {
      badgeLabel = 'PROPOSED';
      badgeColor = Colors.blueGrey;
    } else {
      badgeLabel = 'WITHDRAWN';
      badgeColor = const Color(0xFFC62828);
    }

    final approvedNote = (isApproved && latestApproved != null)
        ? ' • Approved ${_formatTimestamp(latestApproved)}'
        : '';

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Row(
        children: [
          Expanded(child: Text(c.collectorName)),
          _statusChip(badgeLabel, badgeColor),
        ],
      ),
      subtitle: Text(
        '${qtyParts.join(' • ')} (${c.sharePercentage.toStringAsFixed(1)}% share)$approvedNote',
      ),
    );
  }

  Widget _metricBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: AppTypography.of(context).caption,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: AppTypography.of(context).body,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupsTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    final currentUserId = AuthService.instance.currentUser?.id ?? '';

    return ResponsivePageContainer(
      desktopMaxWidth: 1360,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('My Groups Only'),
                    selected: _mineGroupsOnly,
                    onSelected: (v) {
                      setState(() => _mineGroupsOnly = v);
                      _loadAll();
                    },
                  ),
                  ElevatedButton.icon(
                    style: _inlinePrimaryStyle,
                    onPressed: _showCreateGroupDialog,
                    icon: const Icon(Icons.group_add, size: 18),
                    label: const Text('New Group'),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _groups.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.groups_outlined,
                            size: 48,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'No collector groups found yet.',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Create a group to coordinate compatible scrap pooling with nearby collectors.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  )
                : isDesktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 4,
                            child: RefreshIndicator(
                              onRefresh: _loadAll,
                              child: ListView.builder(
                                padding: const EdgeInsets.only(bottom: 24),
                                itemCount: _groups.length,
                                itemBuilder: (_, i) {
                                  final g = _groups[i];
                                  final selected =
                                      _selectedDesktopGroup?.id == g.id;
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                        color: selected
                                            ? AppColors.primary
                                            : AppColors.borderLight,
                                        width: selected ? 1.8 : 1,
                                      ),
                                    ),
                                    child: ListTile(
                                      onTap: () => _openGroupDetailSheet(g.id),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              g.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          if (g.myMembershipStatus != null)
                                            _statusChip(
                                              g.myMembershipStatus!,
                                              _statusColor(
                                                g.myMembershipStatus!,
                                              ),
                                            ),
                                        ],
                                      ),
                                      subtitle: Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          '${g.activeMemberCount} member(s) • '
                                          '${g.activePoolCount} active pool(s)'
                                          '${g.primaryMaterial != null ? ' • ${g.primaryMaterial}' : ''}'
                                          '${g.city != null ? ' • ${g.city}' : ''}',
                                        ),
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 6,
                            child: Card(
                              margin: const EdgeInsets.only(bottom: 20),
                              child: _loadingDesktopGroup
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : _selectedDesktopGroup == null
                                      ? const Center(
                                          child: Padding(
                                            padding: EdgeInsets.all(24),
                                            child: Text(
                                              'Select a collector group to manage members, invites, and pools.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        )
                                      : ListView(
                                          padding: const EdgeInsets.all(20),
                                          children: _buildGroupDetailChildren(
                                            detail: _selectedDesktopGroup!,
                                            currentUserId: currentUserId,
                                            inviteCtrl: _desktopInviteCtrl,
                                            onRefresh: () async {
                                              await _selectDesktopGroup(
                                                _selectedDesktopGroup!.id,
                                              );
                                              await _loadAll();
                                            },
                                          ),
                                        ),
                            ),
                          ),
                        ],
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAll,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
                          children: [
                            ResponsiveGrid(
                              mobileColumns: 1,
                              tabletColumns: 2,
                              desktopColumns: 2,
                              children: _groups
                                  .map(
                                    (g) => Card(
                                      child: ListTile(
                                        onTap: () =>
                                            _openGroupDetailSheet(g.id),
                                        title: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                g.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (g.myMembershipStatus != null)
                                              _statusChip(
                                                g.myMembershipStatus!,
                                                _statusColor(
                                                  g.myMembershipStatus!,
                                                ),
                                              ),
                                          ],
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Text(
                                            '${g.activeMemberCount} member(s) • '
                                            '${g.activePoolCount} active pool(s)'
                                            '${g.primaryMaterial != null ? ' • ${g.primaryMaterial}' : ''}'
                                            '${g.city != null ? ' • ${g.city}' : ''}',
                                          ),
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildPoolsTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    final currentUserId = AuthService.instance.currentUser?.id ?? '';

    return ResponsivePageContainer(
      desktopMaxWidth: 1360,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _poolStatusFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pool Status',
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Pools')),
                      DropdownMenuItem(value: 'open', child: Text('Open')),
                      DropdownMenuItem(
                        value: 'collecting',
                        child: Text('Collecting'),
                      ),
                      DropdownMenuItem(value: 'ready', child: Text('Ready')),
                      DropdownMenuItem(
                        value: 'completed',
                        child: Text('Completed'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _poolStatusFilter = v);
                        _loadAll();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  style: _inlinePrimaryStyle,
                  onPressed: () => _showCreatePoolDialog(),
                  icon: const Icon(Icons.add_box_outlined, size: 18),
                  label: const Text('New Pool'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _pools.isEmpty
                ? RefreshIndicator(
                    onRefresh: _loadAll,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.inventory_2_outlined,
                                size: 48,
                                color: AppColors.textSecondary,
                              ),
                              SizedBox(height: 10),
                              Text(
                                'No scrap pools match this filter.',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : isDesktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 4,
                            child: RefreshIndicator(
                              onRefresh: _loadAll,
                              child: ListView.builder(
                                padding: const EdgeInsets.only(bottom: 24),
                                itemCount: _pools.length,
                                itemBuilder: (_, i) {
                                  final p = _pools[i];
                                  final selected =
                                      _selectedDesktopPool?.id == p.id;
                                  return Card(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      side: BorderSide(
                                        color: selected
                                            ? AppColors.primary
                                            : AppColors.borderLight,
                                        width: selected ? 1.8 : 1,
                                      ),
                                    ),
                                    child: ListTile(
                                      onTap: () => _openPoolDetailSheet(p.id),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              p.title,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          _statusChip(
                                            p.status,
                                            _statusColor(p.status),
                                          ),
                                        ],
                                      ),
                                      subtitle: Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${p.groupName} • ${p.materialCategory.toUpperCase()} (${p.unit})',
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              p.status == 'completed'
                                                  ? 'Completed: ${p.completedQuantity.toStringAsFixed(1)} / '
                                                      '${p.targetQuantity.toStringAsFixed(1)} ${p.unit} • '
                                                      '${p.contributorCount} contributor(s)'
                                                  : 'Committed: ${p.totalCommittedQuantity.toStringAsFixed(1)} / '
                                                      '${p.targetQuantity.toStringAsFixed(1)} ${p.unit} • '
                                                      '${p.contributorCount} contributor(s)',
                                              style: TextStyle(
                                                fontSize: AppTypography.of(
                                                  context,
                                                ).secondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 6,
                            child: Card(
                              margin: const EdgeInsets.only(bottom: 20),
                              child: _loadingDesktopPool
                                  ? const Center(
                                      child: CircularProgressIndicator(),
                                    )
                                  : _selectedDesktopPool == null
                                      ? const Center(
                                          child: Padding(
                                            padding: EdgeInsets.all(24),
                                            child: Text(
                                              'Select a scrap pool to inspect inventory buckets, contributor attribution, approvals, and matching.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        )
                                      : ListView(
                                          padding: const EdgeInsets.all(20),
                                          children: _buildPoolDetailChildren(
                                            detail: _selectedDesktopPool!,
                                            recs: _selectedDesktopPoolRecs,
                                            currentUserId: currentUserId,
                                            onRefresh: () async {
                                              await _selectDesktopPool(
                                                _selectedDesktopPool!.id,
                                              );
                                              await _loadAll();
                                            },
                                          ),
                                        ),
                            ),
                          ),
                        ],
                      )
                    : RefreshIndicator(
                        onRefresh: _loadAll,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(0, 4, 0, 24),
                          children: [
                            ResponsiveGrid(
                              mobileColumns: 1,
                              tabletColumns: 2,
                              desktopColumns: 2,
                              children: _pools
                                  .map(
                                    (p) => Card(
                                      child: ListTile(
                                        onTap: () =>
                                            _openPoolDetailSheet(p.id),
                                        title: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                p.title,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            _statusChip(
                                              p.status,
                                              _statusColor(p.status),
                                            ),
                                          ],
                                        ),
                                        subtitle: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 6,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${p.groupName} • ${p.materialCategory.toUpperCase()} (${p.unit})',
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                p.status == 'completed'
                                                    ? 'Completed: ${p.completedQuantity.toStringAsFixed(1)} / '
                                                        '${p.targetQuantity.toStringAsFixed(1)} ${p.unit} • '
                                                        '${p.contributorCount} contributor(s)'
                                                    : 'Committed: ${p.totalCommittedQuantity.toStringAsFixed(1)} / '
                                                        '${p.targetQuantity.toStringAsFixed(1)} ${p.unit} • '
                                                        '${p.contributorCount} contributor(s)',
                                                style: TextStyle(
                                                  fontSize: AppTypography.of(
                                                    context,
                                                  ).secondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        trailing: const Icon(
                                          Icons.chevron_right,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatchesTab() {
    final matches = _myMatches;
    if (matches == null || matches.recommendations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                size: 48,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 10),
              const Text(
                'No compatible pool matches yet.',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              if (matches != null) ...[
                const SizedBox(height: 6),
                Text(
                  matches.distanceNote,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppTypography.of(context).secondary,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1360,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.amber.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    matches.distanceNote,
                    style: TextStyle(
                      fontSize: AppTypography.of(context).secondary,
                    ),
                  ),
                ),
                ResponsiveGrid(
                  mobileColumns: 1,
                  tabletColumns: 2,
                  desktopColumns: 2,
                  children: matches.recommendations
                      .map(
                        (rec) => Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        rec.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: AppTypography.of(
                                            context,
                                          ).cardHeading,
                                        ),
                                      ),
                                    ),
                                    _statusChip(
                                      rec.participationStatus ==
                                              'confirmed_member'
                                          ? 'Confirmed Member'
                                          : 'Recommended',
                                      rec.participationStatus ==
                                              'confirmed_member'
                                          ? AppColors.primary
                                          : Colors.indigo,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${rec.groupName} • ${rec.materialCategory.toUpperCase()} (${rec.unit})'
                                  '${rec.distanceKm != null ? ' • ${rec.distanceKm!.toStringAsFixed(1)} km' : ''} • '
                                  'Match Score: ${rec.suitabilityScore.toStringAsFixed(0)}%',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Your compatible stock: ${rec.myCompatibleAvailableQuantity.toStringAsFixed(1)} ${rec.unit} '
                                  '• Needed: ${rec.remainingToTarget.toStringAsFixed(1)} ${rec.unit}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final reason in rec.matchReasons)
                                  Text(
                                    '• $reason',
                                    style: TextStyle(
                                      fontSize: AppTypography.of(
                                        context,
                                      ).secondary,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    ElevatedButton(
                                      style: _inlinePrimaryStyle,
                                      onPressed: () =>
                                          _openPoolDetailSheet(rec.poolId),
                                      child: const Text('Inspect Pool'),
                                    ),
                                    if (rec.participationStatus !=
                                        'confirmed_member')
                                      OutlinedButton(
                                        style: _inlineOutlinedStyle,
                                        onPressed: () async {
                                          try {
                                            await CollectorPoolingService
                                                .instance
                                                .joinGroup(rec.groupId);
                                            _showSnack(
                                              'Joined group ${rec.groupName}.',
                                            );
                                            await _loadAll();
                                          } on EcosystemException catch (e) {
                                            _showSnack(
                                              e.message,
                                              isError: true,
                                            );
                                          }
                                        },
                                        child: const Text('Join Group'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: AppTheme.themeForContext(context),
      child: Scaffold(
      appBar: AppBar(
        title: const Text('Collective Scrap Pooling'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadAll,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Groups'),
            Tab(text: 'Pools'),
            Tab(text: 'Matches'),
          ],
        ),
      ),
      body: _loading
          ? const Padding(
              padding: EdgeInsets.all(AppConstants.spacingLg),
              child: ResponsivePageContainer(
                desktopMaxWidth: AppConstants.desktopMaxWidth,
                child: SkeletonCardList(itemCount: 4, cardHeight: 112),
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 48,
                          color: AppColors.error,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        ElevatedButton(
                          style: _inlinePrimaryStyle,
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
                    _buildGroupsTab(),
                    _buildPoolsTab(),
                    _buildMatchesTab(),
                  ],
                ),
      ),
    );
  }
}
