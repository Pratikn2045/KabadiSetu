import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/ecosystem_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/responsive_layout.dart';
import '../auth/login_screen.dart';
import '../scrap_dna/scrap_dna_screen.dart';

/// Full pickup lifecycle state machine, handover verification & settlements screen.
class PickupsScreen extends StatefulWidget {
  final EcosystemService? ecosystemService;

  const PickupsScreen({super.key, this.ecosystemService});

  @override
  State<PickupsScreen> createState() => _PickupsScreenState();
}

class _PickupsScreenState extends State<PickupsScreen> {
  static const Set<String> _cancellableStatuses = {
    'requested',
    'assigned',
    'accepted',
    'scheduled',
  };

  EcosystemService get _service =>
      widget.ecosystemService ?? EcosystemService.instance;

  List<PickupRequestModel> _pickups = [];
  List<TransactionModel> _transactions = [];
  final Set<String> _busyPickupIds = {};
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchPickups(),
        _service.fetchTransactions(),
      ]);
      if (!mounted) return;
      setState(() {
        _pickups = results[0] as List<PickupRequestModel>;
        _transactions = results[1] as List<TransactionModel>;
        _isLoading = false;
      });
    } on EcosystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _isLoading = false;
      });
    }
  }

  Future<void> _runAction(
    String pickupId,
    Future<PickupRequestModel> Function() action,
  ) async {
    if (_busyPickupIds.contains(pickupId)) return;
    setState(() => _busyPickupIds.add(pickupId));
    try {
      await action();
      await _loadAll();
    } on EcosystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) {
        setState(() => _busyPickupIds.remove(pickupId));
      }
    }
  }

  Future<void> _scheduleDialog(PickupRequestModel pickup) async {
    final slotCtrl = TextEditingController(
      text: pickup.scheduledWindow ?? 'Tomorrow 10:00 AM - 12:00 PM',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Schedule Pickup Window'),
        content: TextField(
          controller: slotCtrl,
          decoration: const InputDecoration(
            labelText: 'Confirmed Date & Window',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Schedule'),
          ),
        ],
      ),
    );
    if (ok == true && slotCtrl.text.trim().length >= 3) {
      await _runAction(
        pickup.id,
        () => _service.schedulePickup(
          pickup.id,
          scheduledFor: slotCtrl.text.trim(),
        ),
      );
    }
  }

  Future<void> _collectDialog(PickupRequestModel pickup) async {
    final weightCtrl = TextEditingController();
    final rateCtrl = TextEditingController(
      text: pickup.agreedRatePerKg?.toStringAsFixed(2) ?? '',
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Record Verified Weight & Collect'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: weightCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Measured Weight (kg)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: rateCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Agreed Rate (INR/kg)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Record Collection'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final weight = double.tryParse(weightCtrl.text.trim());
    final rate = double.tryParse(rateCtrl.text.trim());
    if (weight == null || weight <= 0 || rate == null || rate < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a valid positive weight and non-negative rate.'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    await _runAction(
      pickup.id,
      () => _service.completePickup(
        pickupId: pickup.id,
        actualWeightKg: weight,
        ratePerKg: rate,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;
    final isCollector =
        user != null &&
        (user.role == UserRole.kabadiwala || user.role == UserRole.admin);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Pickups & Settlements'),
        actions: [
          if (Navigator.of(context).canPop())
            IconButton(
              icon: const Icon(Icons.home_outlined),
              tooltip: 'Back to Household Dashboard',
              onPressed: () =>
                  Navigator.of(context).popUntil((route) => route.isFirst),
            ),
          if (isAuthenticated)
            IconButton(
              onPressed: _isLoading ? null : _loadAll,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: !isAuthenticated
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppConstants.spacingLg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.local_shipping_outlined,
                        size: 48,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Sign in to view pickup requests and verified transactions.',
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pushReplacement(
                          PageTransitions.fadeRoute(const LoginScreen()),
                        ),
                        child: const Text('Go to Sign In'),
                      ),
                    ],
                  ),
                ),
              )
            : _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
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
                ),
              )
            : ListView(
                padding: const EdgeInsets.symmetric(
                  vertical: AppConstants.spacingMd,
                ),
                children: [
                  ResponsivePageContainer(
                    desktopMaxWidth: 1320,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Pickup Requests (${_pickups.length})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 10),
                        if (_pickups.isEmpty)
                          const Text('No pickup requests recorded yet.')
                        else
                          ResponsiveGrid(
                            mobileColumns: 1,
                            tabletColumns: 2,
                            desktopColumns: 2,
                            children: _pickups.map((p) {
                              final isHouseholdOwner =
                                  user != null && p.householdId == user.id;
                              final shortId = p.id.substring(
                                0,
                                p.id.length > 8 ? 8 : p.id.length,
                              );
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              p.listingTitle ??
                                                  'Pickup $shortId',
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleSmall,
                                            ),
                                          ),
                                          Chip(label: Text(p.status)),
                                        ],
                                      ),
                                      if (p.listingCategory != null)
                                        Text('Material: ${p.listingCategory}'),
                                      if (p.scheduledFor != null ||
                                          p.scheduledWindow != null)
                                        Text(
                                          'Schedule: ${p.scheduledFor ?? p.scheduledWindow}',
                                        ),
                                      if (p.totalPayoutInr != null)
                                        Text(
                                          'Measured: ${p.actualWeightKg?.toStringAsFixed(1)} kg • INR ${p.totalPayoutInr!.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      if (p.status == 'collected' &&
                                          !p.householdHandoverConfirmed)
                                        const Text(
                                          'Awaiting Household Handover Confirmation',
                                          style: TextStyle(
                                            color: AppColors.warning,
                                            fontSize: 12,
                                          ),
                                        ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          if (isCollector &&
                                              (p.status == 'requested' ||
                                                  p.status == 'assigned'))
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .acceptPickup(p.id),
                                                    ),
                                              child: const Text(
                                                'Accept Pickup',
                                              ),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted'))
                                            TextButton(
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .rejectPickup(p.id),
                                                    ),
                                              child: const Text('Reject'),
                                            ),
                                          if ((isCollector ||
                                                  isHouseholdOwner) &&
                                              p.status == 'accepted')
                                            OutlinedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _scheduleDialog(p),
                                              child: const Text('Schedule'),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted' ||
                                                  p.status == 'scheduled'))
                                            OutlinedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .startPickup(p.id),
                                                    ),
                                              child: const Text('Start'),
                                            ),
                                          if (isCollector &&
                                              (p.status == 'assigned' ||
                                                  p.status == 'accepted' ||
                                                  p.status == 'scheduled' ||
                                                  p.status == 'in_progress'))
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _collectDialog(p),
                                              child: const Text(
                                                'Weigh & Collect',
                                              ),
                                            ),
                                          if ((isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              p.status == 'collected' &&
                                              !p.householdHandoverConfirmed)
                                            ElevatedButton(
                                              style: AdaptiveButtonStyles
                                                  .inlinePrimary,
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .confirmPickupHandover(
                                                            p.id,
                                                          ),
                                                    ),
                                              child: const Text(
                                                'Confirm Handover',
                                              ),
                                            ),
                                          if (p.status != 'cancelled' &&
                                              p.status != 'rejected')
                                            OutlinedButton.icon(
                                              style: AdaptiveButtonStyles
                                                  .inlineOutlined,
                                              onPressed: () =>
                                                  Navigator.of(context).push(
                                                    PageTransitions.slideFadeRoute(
                                                      ScrapDnaScreen(
                                                        initialSourceType:
                                                            'pickup',
                                                        initialSourceId: p.id,
                                                      ),
                                                    ),
                                                  ),
                                              icon: const Icon(
                                                Icons.qr_code_2_rounded,
                                                size: 16,
                                              ),
                                              label: const Text('ScrapDNA'),
                                            ),
                                          if ((isHouseholdOwner ||
                                                  user?.role ==
                                                      UserRole.admin) &&
                                              _cancellableStatuses.contains(
                                                p.status,
                                              ))
                                            TextButton(
                                              onPressed:
                                                  _busyPickupIds.contains(p.id)
                                                  ? null
                                                  : () => _runAction(
                                                      p.id,
                                                      () => _service
                                                          .cancelPickup(p.id),
                                                    ),
                                              child: const Text(
                                                'Cancel',
                                                style: TextStyle(
                                                  color: AppColors.error,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      if (p.statusHistory.isNotEmpty) ...[
                                        const SizedBox(height: 6),
                                        Text(
                                          'History: ${p.statusHistory.map((h) => h.toStatus).join(' -> ')}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        const SizedBox(height: 20),
                        Text(
                          'Verified Transactions (${_transactions.length})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_transactions.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Total Settled Value: ₹${_transactions.fold<double>(0.0, (sum, tx) => sum + tx.totalAmountInr).toStringAsFixed(2)}',
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (_transactions.isEmpty)
                          const Text('No completed settlements recorded yet.')
                        else if (ScreenSize.of(context) == ScreenSize.desktop)
                          DesktopDataTableCard(
                            columns: const [
                              DataColumn(label: Text('Material')),
                              DataColumn(label: Text('Weight')),
                              DataColumn(label: Text('Reference')),
                              DataColumn(label: Text('Status')),
                              DataColumn(label: Text('Amount (INR)')),
                            ],
                            rows: _transactions
                                .map(
                                  (tx) => DataRow(
                                    cells: [
                                      DataCell(Text(tx.materialCategory)),
                                      DataCell(
                                        Text(
                                          '${tx.verifiedWeightKg.toStringAsFixed(1)} kg',
                                        ),
                                      ),
                                      DataCell(Text(tx.referenceCode ?? tx.id)),
                                      DataCell(Text(tx.paymentStatus)),
                                      DataCell(
                                        Text(
                                          'INR ${tx.totalAmountInr.toStringAsFixed(2)}',
                                          style: const TextStyle(
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                                .toList(),
                          )
                        else
                          ..._transactions.map(
                            (tx) => ListTile(
                              tileColor: AppColors.surface,
                              title: Text(
                                '${tx.materialCategory} • ${tx.verifiedWeightKg.toStringAsFixed(1)} kg',
                              ),
                              subtitle: Text(
                                'Ref: ${tx.referenceCode ?? tx.id} (${tx.paymentStatus})',
                              ),
                              trailing: Text(
                                'INR ${tx.totalAmountInr.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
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
    );
  }
}
