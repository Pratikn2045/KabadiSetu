import 'package:flutter/material.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_typography.dart';
import '../../models/collector_business_models.dart';
import '../../models/user_model.dart';
import '../../services/auth_service.dart';
import '../../services/collector_business_service.dart';
import '../../services/ecosystem_service.dart';
import '../../widgets/animated_primitives.dart';
import '../../widgets/app_card.dart';
import '../../widgets/responsive_layout.dart';
import '../auctions/auctions_screen.dart';
import '../disputes/dispute_centre_screen.dart';
import '../kabadi_ai/kabadi_ai_screen.dart';
import '../payments/payments_screen.dart';

/// Collector Business Management Workspace (Phase 1 Differentiator).
class CollectorBusinessScreen extends StatefulWidget {
  final CollectorBusinessService? service;

  const CollectorBusinessScreen({super.key, this.service});

  @override
  State<CollectorBusinessScreen> createState() =>
      _CollectorBusinessScreenState();
}

class _CollectorBusinessScreenState extends State<CollectorBusinessScreen> {
  CollectorBusinessService get _service =>
      widget.service ?? CollectorBusinessService.instance;

  CollectorDashboardModel? _dashboard;
  List<CollectorContactModel> _contacts = [];
  List<CollectorInventoryItemModel> _inventory = [];
  List<CollectorLedgerEntryModel> _ledger = [];
  List<CollectorCashbookEntryModel> _cashbook = [];
  List<CollectorTransactionHistoryItemModel> _history = [];

  bool _isLoading = false;
  String? _error;

  // Ledger & History filters
  String _filterType = '';
  String _filterMaterial = '';
  String _filterContactId = '';
  String _filterStartDate = '';
  String _filterEndDate = '';
  final TextEditingController _filterMaterialCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (AuthService.instance.isAuthenticated) {
      _loadAll();
    }
  }

  @override
  void dispose() {
    _filterMaterialCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final dashboard = await _service.fetchDashboard(autoSync: true);
      final results = await Future.wait([
        _service.fetchContacts(),
        _service.fetchInventory(),
        _service.fetchLedger(
          entryType: _filterType.isEmpty ? null : _filterType,
          material: _filterMaterial.isEmpty ? null : _filterMaterial,
          contactId: _filterContactId.isEmpty ? null : _filterContactId,
          startDate: _filterStartDate.isEmpty ? null : _filterStartDate,
          endDate: _filterEndDate.isEmpty ? null : _filterEndDate,
        ),
        _service.fetchCashbook(),
        _service.fetchTransactionHistory(
          material: _filterMaterial.isEmpty ? null : _filterMaterial,
          contactId: _filterContactId.isEmpty ? null : _filterContactId,
          startDate: _filterStartDate.isEmpty ? null : _filterStartDate,
          endDate: _filterEndDate.isEmpty ? null : _filterEndDate,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _dashboard = dashboard;
        _contacts = results[0] as List<CollectorContactModel>;
        _inventory = results[1] as List<CollectorInventoryItemModel>;
        _ledger = results[2] as List<CollectorLedgerEntryModel>;
        _cashbook = results[3] as List<CollectorCashbookEntryModel>;
        _history = results[4] as List<CollectorTransactionHistoryItemModel>;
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

  void _showSnack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : AppColors.primary,
      ),
    );
  }

  Future<void> _syncPickups() async {
    try {
      final res = await _service.syncPickups();
      _showSnack(
        'Synced ${res.inventoryLotsCreated} stock lots, ${res.ledgerEntriesCreated} ledger entries.',
      );
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showAddContactDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    String contactType = 'supplier';

    final res = await showDialog<
      ({String name, String phone, String city, String type})
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => ResponsiveDialog(
          title: 'Add Customer / Buyer',
          maxWidth: 460,
          disposeOnUnmount: [nameCtrl, phoneCtrl, cityCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Full Name / Shop',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: contactType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Contact Type'),
                items: const [
                  DropdownMenuItem(
                    value: 'supplier',
                    child: Text('Supplier (Seller)'),
                  ),
                  DropdownMenuItem(
                    value: 'buyer',
                    child: Text('Buyer (Mandi / Recycler)'),
                  ),
                  DropdownMenuItem(value: 'both', child: Text('Both')),
                ],
                onChanged: (v) => setLocal(() => contactType = v ?? 'supplier'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneCtrl,
                decoration: const InputDecoration(labelText: 'Phone Number'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: cityCtrl,
                decoration: const InputDecoration(labelText: 'City / Area'),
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
                name: nameCtrl.text.trim(),
                phone: phoneCtrl.text.trim(),
                city: cityCtrl.text.trim(),
                type: contactType,
              )),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (res == null || res.name.length < 2) return;
    try {
      await _service.createContact(
        name: res.name,
        contactType: res.type,
        phone: res.phone,
        city: res.city,
      );
      _showSnack('Contact saved.');
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showContactHistory(CollectorContactModel contact) async {
    try {
      final detail = await _service.fetchContactTransactions(contact.id);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => ResponsiveDialog(
          title: detail.contact.name,
          maxWidth: 480,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Type: ${detail.contact.contactType} | Phone: ${detail.contact.phone ?? 'N/A'}',
                style: TextStyle(
                  fontSize: AppTypography.of(context).secondary,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Receivable: INR ${detail.contact.receivableBalance.toStringAsFixed(2)} | '
                'Payable: INR ${detail.contact.payableBalance.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: AppTypography.of(context).body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Divider(height: 18),
              if (detail.transactions.isEmpty)
                const Text('No recorded transactions for this contact yet.')
              else
                ...detail.transactions.map(
                  (t) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${t.entryType.toUpperCase()} • ${t.materialCategory} (${t.quantity.toStringAsFixed(1)} ${t.unit})',
                    ),
                    subtitle: Text(
                      '${t.entryDate} • Paid INR ${t.amountPaid.toStringAsFixed(2)} / ${t.totalAmount.toStringAsFixed(2)}',
                    ),
                    trailing: t.balanceDue > 0
                        ? Text(
                            'Due ${t.balanceDue.toStringAsFixed(2)}',
                            style: const TextStyle(
                              color: AppColors.warning,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : const Icon(
                            Icons.check_circle_outline,
                            color: AppColors.success,
                            size: 18,
                          ),
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showAddInventoryDialog() async {
    final matCtrl = TextEditingController(text: 'Plastic');
    final qtyCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String unit = 'kg';

    final res = await showDialog<
      ({String mat, String qty, String unit, String notes})
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => ResponsiveDialog(
          title: 'Add Opening / Manual Stock',
          maxWidth: 440,
          disposeOnUnmount: [matCtrl, qtyCtrl, notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: matCtrl,
                decoration: const InputDecoration(
                  labelText: 'Material Type (e.g. Plastic, Paper)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: unit,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: const [
                  DropdownMenuItem(value: 'kg', child: Text('kg')),
                  DropdownMenuItem(value: 'units', child: Text('units')),
                ],
                onChanged: (v) => setLocal(() => unit = v ?? 'kg'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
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
                mat: matCtrl.text.trim(),
                qty: qtyCtrl.text.trim(),
                unit: unit,
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Add Stock'),
            ),
          ],
        ),
      ),
    );
    if (res == null) return;
    final qty = double.tryParse(res.qty);
    if (qty == null || qty <= 0 || res.mat.length < 2) {
      _showSnack('Enter a valid material and positive quantity.', error: true);
      return;
    }
    try {
      await _service.addInventory(
        materialCategory: res.mat,
        quantity: qty,
        unit: res.unit,
        acquisitionSource: 'opening_stock',
        notes: res.notes,
      );
      _showSnack('Inventory lot added.');
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showLedgerDialog({String initialType = 'sale'}) async {
    final matCtrl = TextEditingController(text: 'Plastic');
    final qtyCtrl = TextEditingController();
    final rateCtrl = TextEditingController();
    final paidCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String entryType = initialType;
    String paymentMode = 'cash';
    String? selectedContactId;

    final res = await showDialog<
      ({
        String entryType,
        String paymentMode,
        String? contactId,
        String mat,
        String qty,
        String rate,
        String paid,
        String notes,
      })
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => ResponsiveDialog(
          title: 'Record Collection / Sale',
          maxWidth: 480,
          disposeOnUnmount: [matCtrl, qtyCtrl, rateCtrl, paidCtrl, notesCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: entryType,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Entry Type'),
                items: const [
                  DropdownMenuItem(
                    value: 'sale',
                    child: Text('Scrap Sale (Revenue)'),
                  ),
                  DropdownMenuItem(
                    value: 'purchase',
                    child: Text('Scrap Purchase (Collection)'),
                  ),
                ],
                onChanged: (v) => setLocal(() => entryType = v ?? 'sale'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: selectedContactId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Customer / Buyer (optional)',
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Walk-in / Unlinked'),
                  ),
                  ..._contacts.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c.id,
                      child: Text(
                        '${c.name} (${c.contactType})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => setLocal(() => selectedContactId = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: matCtrl,
                decoration: const InputDecoration(
                  labelText: 'Material (e.g. Plastic, Paper)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Quantity (kg)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Rate per kg (INR)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: paymentMode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Payment Mode'),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('Cash')),
                  DropdownMenuItem(value: 'upi', child: Text('UPI')),
                  DropdownMenuItem(
                    value: 'bank_transfer',
                    child: Text('Bank Transfer'),
                  ),
                  DropdownMenuItem(
                    value: 'credit',
                    child: Text('Credit / Pay Later'),
                  ),
                ],
                onChanged: (v) => setLocal(() => paymentMode = v ?? 'cash'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: paidCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount Paid Now (optional)',
                  hintText: 'Leave blank for full/credit default',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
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
                entryType: entryType,
                paymentMode: paymentMode,
                contactId: selectedContactId,
                mat: matCtrl.text.trim(),
                qty: qtyCtrl.text.trim(),
                rate: rateCtrl.text.trim(),
                paid: paidCtrl.text.trim(),
                notes: notesCtrl.text.trim(),
              )),
              child: const Text('Record'),
            ),
          ],
        ),
      ),
    );
    if (res == null) return;
    final qty = double.tryParse(res.qty);
    final rate = double.tryParse(res.rate);
    final paid = res.paid.isEmpty ? null : double.tryParse(res.paid);
    if (qty == null || qty <= 0 || rate == null || rate < 0) {
      _showSnack('Enter valid quantity and rate.', error: true);
      return;
    }
    try {
      await _service.createLedgerEntry(
        entryType: res.entryType,
        materialCategory: res.mat,
        quantity: qty,
        ratePerUnit: rate,
        amountPaid: paid,
        paymentMode: res.paymentMode,
        contactId: res.contactId,
        notes: res.notes,
      );
      _showSnack('Ledger entry recorded.');
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showSettlePaymentDialog(CollectorLedgerEntryModel entry) async {
    final amtCtrl = TextEditingController(
      text: entry.balanceDue.toStringAsFixed(2),
    );
    final amountStr = await showDialog<String>(
      context: context,
      builder: (ctx) => ResponsiveDialog(
        title: 'Settle Balance Payment',
        maxWidth: 420,
        disposeOnUnmount: [amtCtrl],
        content: TextField(
          controller: amtCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Amount (Max INR ${entry.balanceDue.toStringAsFixed(2)})',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: AdaptiveButtonStyles.inlinePrimary,
            onPressed: () => Navigator.of(ctx).pop(amtCtrl.text.trim()),
            child: const Text('Record Payment'),
          ),
        ],
      ),
    );
    if (amountStr == null) return;
    final amt = double.tryParse(amountStr);
    if (amt == null || amt <= 0) {
      _showSnack('Enter a valid positive amount.', error: true);
      return;
    }
    try {
      await _service.settleLedgerPayment(entryId: entry.id, amount: amt);
      _showSnack('Payment recorded.');
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  Future<void> _showCashbookDialog({String initialKind = 'expense'}) async {
    final catCtrl = TextEditingController(
      text: initialKind == 'expense' ? 'transport' : 'sorting_fee',
    );
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    String kind = initialKind;

    final res = await showDialog<
      ({String kind, String cat, String amt, String desc})
    >(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => ResponsiveDialog(
          title: 'Record Daily Income / Expense',
          maxWidth: 440,
          disposeOnUnmount: [catCtrl, amtCtrl, descCtrl],
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: kind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Entry Kind'),
                items: const [
                  DropdownMenuItem(value: 'expense', child: Text('Expense')),
                  DropdownMenuItem(
                    value: 'income',
                    child: Text('Other Income'),
                  ),
                ],
                onChanged: (v) => setLocal(() => kind = v ?? 'expense'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: catCtrl,
                decoration: const InputDecoration(
                  labelText:
                      'Category (transport, labor, packaging, rent...)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Amount (INR)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descCtrl,
                decoration: const InputDecoration(labelText: 'Description'),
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
                kind: kind,
                cat: catCtrl.text.trim(),
                amt: amtCtrl.text.trim(),
                desc: descCtrl.text.trim(),
              )),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (res == null) return;
    final amt = double.tryParse(res.amt);
    if (amt == null || amt <= 0 || res.cat.length < 2) {
      _showSnack('Enter a valid category and positive amount.', error: true);
      return;
    }
    try {
      await _service.createCashbookEntry(
        kind: res.kind,
        category: res.cat,
        amount: amt,
        description: res.desc,
      );
      _showSnack('Cashbook entry saved.');
      await _loadAll();
    } on EcosystemException catch (e) {
      _showSnack(e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isAuthenticated = AuthService.instance.isAuthenticated;
    final isCollector = user != null &&
        (user.role == UserRole.kabadiwala || user.role == UserRole.admin);

    return Theme(
      data: AppTheme.themeForContext(context),
      child: DefaultTabController(
      length: 5,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('Collector Business Hub'),
          actions: [
            if (isAuthenticated && isCollector) ...[
              IconButton(
                tooltip: 'Complaint & Dispute Centre',
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const DisputeCentreScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.report_problem_outlined),
              ),
              IconButton(
                tooltip: 'Voice Business Assistant',
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const KabadiAIScreen(),
                    ),
                  );
                  if (mounted) _loadAll();
                },
                icon: const Icon(Icons.mic_rounded),
              ),
              IconButton(
                tooltip: 'Sync Pickups',
                onPressed: _isLoading ? null : _syncPickups,
                icon: const Icon(Icons.sync_rounded),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _isLoading ? null : _loadAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ],
          bottom: isAuthenticated && isCollector
              ? const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'Overview'),
                    Tab(text: 'Inventory'),
                    Tab(text: 'Ledger'),
                    Tab(text: 'Customers'),
                    Tab(text: 'Cashbook'),
                  ],
                )
              : null,
        ),
        body: !isAuthenticated || !isCollector
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppConstants.spacingLg),
                  child: Text(
                    !isAuthenticated
                        ? 'Sign in with a Collector account to manage inventory, ledger, and customers.'
                        : 'Collector Business Hub is restricted to Collector / Kabadiwala accounts.',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : _isLoading && _dashboard == null
                ? const Padding(
                    padding: EdgeInsets.all(AppConstants.spacingLg),
                    child: ResponsivePageContainer(
                      desktopMaxWidth: 1400,
                      child: SkeletonCardList(itemCount: 4, cardHeight: 112),
                    ),
                  )
                : _error != null && _dashboard == null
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
                    : TabBarView(
                        children: [
                          _buildOverviewTab(),
                          _buildInventoryTab(),
                          _buildLedgerTab(),
                          _buildCustomersTab(),
                          _buildCashbookTab(),
                        ],
                      ),
      ),
      ),
    );
  }

  Widget _buildOverviewTab() {
    final d = _dashboard;
    if (d == null) return const SizedBox.shrink();
    final screen = ScreenSize.of(context);
    final isMobile = screen == ScreenSize.mobile;
    final isDesktop = screen == ScreenSize.desktop;

    final actionButtons = <Widget>[
      ElevatedButton.icon(
        style: AdaptiveButtonStyles.inlinePrimary,
        onPressed: () => _showLedgerDialog(initialType: 'sale'),
        icon: const Icon(Icons.point_of_sale_rounded, size: 18),
        label: const Text('Record Sale'),
      ),
      OutlinedButton.icon(
        style: AdaptiveButtonStyles.inlineOutlined,
        onPressed: () => _showLedgerDialog(initialType: 'purchase'),
        icon: const Icon(Icons.shopping_bag_outlined, size: 18),
        label: const Text('Record Purchase'),
      ),
      OutlinedButton.icon(
        style: AdaptiveButtonStyles.inlineOutlined,
        onPressed: () => _showCashbookDialog(initialKind: 'expense'),
        icon: const Icon(Icons.receipt_long_outlined, size: 18),
        label: const Text('Add Expense'),
      ),
      OutlinedButton.icon(
        style: AdaptiveButtonStyles.inlineOutlined,
        onPressed: _showAddContactDialog,
        icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
        label: const Text('Add Contact'),
      ),
      ElevatedButton.icon(
        style: AdaptiveButtonStyles.inlinePrimary,
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const AuctionsScreen(openCreateAuction: true),
            ),
          );
          if (mounted) _loadAll();
        },
        icon: const Icon(Icons.sell_outlined, size: 18),
        label: const Text('Sell to Recyclers'),
      ),
      OutlinedButton.icon(
        style: AdaptiveButtonStyles.inlineOutlined,
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const PaymentsScreen(),
            ),
          );
          if (mounted) _loadAll();
        },
        icon: const Icon(Icons.payments_outlined, size: 18),
        label: const Text('Payments & Settlements'),
      ),
    ];

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1400,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isDesktop) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Collector Business Overview',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Live PostgreSQL livelihood totals, inventory stock, and outstanding balances.',
                              style: TextStyle(
                                fontSize: AppTypography.of(context).secondary,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 6,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 10,
                            runSpacing: 8,
                            children: actionButtons,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Container(
                  padding: EdgeInsets.all(isDesktop ? 22 : 18),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(AppConstants.radiusLg),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Verified Livelihood Summary',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: AppTypography.of(context).cardHeading,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (isMobile)
                        ResponsiveGrid(
                          mobileColumns: 2,
                          tabletColumns: 2,
                          desktopColumns: 2,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _kpiPill('Collected', '${d.collectedQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sold', '${d.soldQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Available Stock', '${d.availableInventoryKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sales Revenue', 'INR ${d.salesRevenueInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Scrap Purchases', 'INR ${d.purchaseCostInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Op. Expenses', 'INR ${d.operatingExpensesInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Receivables', 'INR ${d.receivableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Payables', 'INR ${d.payableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Net Cash', 'INR ${d.netProfitInr.toStringAsFixed(2)}', fullWidth: true),
                          ],
                        )
                      else if (isDesktop) ...[
                        ResponsiveGrid(
                          mobileColumns: 2,
                          tabletColumns: 3,
                          desktopColumns: 5,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _kpiPill('Collected', '${d.collectedQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sold', '${d.soldQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Available Stock', '${d.availableInventoryKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sales Revenue', 'INR ${d.salesRevenueInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Net Cash', 'INR ${d.netProfitInr.toStringAsFixed(2)}', fullWidth: true),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ResponsiveGrid(
                          mobileColumns: 2,
                          tabletColumns: 2,
                          desktopColumns: 4,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _kpiPill('Scrap Purchases', 'INR ${d.purchaseCostInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Op. Expenses', 'INR ${d.operatingExpensesInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Receivables', 'INR ${d.receivableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Payables', 'INR ${d.payableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                          ],
                        ),
                      ] else
                        ResponsiveGrid(
                          mobileColumns: 2,
                          tabletColumns: 3,
                          desktopColumns: 3,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            _kpiPill('Collected', '${d.collectedQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sold', '${d.soldQuantityKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Available Stock', '${d.availableInventoryKg.toStringAsFixed(1)} kg', fullWidth: true),
                            _kpiPill('Sales Revenue', 'INR ${d.salesRevenueInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Scrap Purchases', 'INR ${d.purchaseCostInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Op. Expenses', 'INR ${d.operatingExpensesInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Receivables', 'INR ${d.receivableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Payables', 'INR ${d.payableBalanceInr.toStringAsFixed(2)}', fullWidth: true),
                            _kpiPill('Net Cash', 'INR ${d.netProfitInr.toStringAsFixed(2)}', fullWidth: true),
                          ],
                        ),
                    ],
                  ),
                ),
                if (!isDesktop) ...[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: actionButtons,
                  ),
                ],
                const SizedBox(height: 22),
                Text(
                  'Available Inventory by Material',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                if (d.inventoryByMaterial.isEmpty)
                  const AppCard(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      'No collector inventory yet. Complete pickups or add opening stock.',
                    ),
                  )
                else
                  ResponsiveGrid(
                    mobileColumns: 1,
                    tabletColumns: 2,
                    desktopColumns: 3,
                    spacing: 14,
                    runSpacing: 14,
                    children: d.inventoryByMaterial
                        .map(
                          (item) => AppCard(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${item.materialCategory} (${item.lotCount} lots)',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${item.availableQuantity.toStringAsFixed(1)} ${item.unit}',
                                  style: const TextStyle(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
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

  Widget _kpiPill(String label, String value, {bool fullWidth = false}) {
    return Container(
      width: fullWidth ? null : 155,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Builder(
        builder: (context) {
          final t = AppTypography.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: t.secondary,
                  color: Colors.white.withValues(alpha: 0.88),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: TextStyle(
                  fontSize: t.cardHeading,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildInventoryTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Stock Lots (${_inventory.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: _showAddInventoryDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Stock'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_inventory.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(14),
                  child: Text('No stock lots recorded yet.'),
                )
              else if (isDesktop)
                DesktopDataTableCard(
                  minTableWidth: 1020,
                  columns: const [
                    DataColumn(label: Text('Material')),
                    DataColumn(label: Text('Unit')),
                    DataColumn(label: Text('Available')),
                    DataColumn(label: Text('Initial')),
                    DataColumn(label: Text('Source')),
                    DataColumn(label: Text('Contact')),
                    DataColumn(label: Text('Acquired Date')),
                    DataColumn(label: Text('Action')),
                  ],
                  rows: _inventory
                      .map(
                        (lot) => DataRow(
                          cells: [
                            DataCell(
                              Text(
                                lot.materialCategory,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            DataCell(Text(lot.unit)),
                            DataCell(
                              Text(
                                '${lot.availableQuantity.toStringAsFixed(2)} ${lot.unit}',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${lot.initialQuantity.toStringAsFixed(2)} ${lot.unit}',
                              ),
                            ),
                            DataCell(Text(lot.acquisitionSource)),
                            DataCell(Text(lot.contactName ?? '-')),
                            DataCell(
                              Text(
                                lot.acquiredAt != null
                                    ? lot.acquiredAt!
                                        .toLocal()
                                        .toString()
                                        .split(' ')
                                        .first
                                    : '-',
                              ),
                            ),
                            DataCell(
                              lot.availableQuantity > 0
                                  ? OutlinedButton(
                                      style: AdaptiveButtonStyles.inlineOutlined,
                                      onPressed: () async {
                                        await Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => AuctionsScreen(
                                              prefillInventoryId: lot.id,
                                              openCreateAuction: true,
                                            ),
                                          ),
                                        );
                                        if (mounted) _loadAll();
                                      },
                                      child: const Text('Sell to Recyclers'),
                                    )
                                  : const Text('Allocated'),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._inventory.map(
                  (lot) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  lot.materialCategory,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: AppTypography.of(
                                      context,
                                    ).cardHeading,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${lot.availableQuantity.toStringAsFixed(2)} / ${lot.initialQuantity.toStringAsFixed(2)} ${lot.unit}',
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Source: ${lot.acquisitionSource}'
                            '${lot.contactName != null ? ' • ${lot.contactName}' : ''}'
                            '${lot.acquiredAt != null ? ' • ${lot.acquiredAt!.toLocal().toString().split(' ').first}' : ''}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (lot.availableQuantity > 0) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: OutlinedButton.icon(
                                style: AdaptiveButtonStyles.inlineOutlined,
                                onPressed: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => AuctionsScreen(
                                        prefillInventoryId: lot.id,
                                        openCreateAuction: true,
                                      ),
                                    ),
                                  );
                                  if (mounted) _loadAll();
                                },
                                icon: const Icon(Icons.sell_outlined, size: 16),
                                label: const Text('Sell to Recyclers'),
                              ),
                            ),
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
      ),
    );
  }

  Widget _buildLedgerTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    final filterControls = Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: isDesktop ? 160 : 145,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _filterType,
            decoration: const InputDecoration(
              labelText: 'Type',
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(
                value: '',
                child: Text('All', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: 'sale',
                child: Text('Sales', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: 'purchase',
                child: Text('Purchases', overflow: TextOverflow.ellipsis),
              ),
            ],
            onChanged: (v) {
              setState(() => _filterType = v ?? '');
              _loadAll();
            },
          ),
        ),
        SizedBox(
          width: isDesktop ? 210 : 155,
          child: TextField(
            controller: _filterMaterialCtrl,
            decoration: const InputDecoration(
              labelText: 'Material Filter',
              isDense: true,
            ),
            onSubmitted: (v) {
              setState(() => _filterMaterial = v.trim());
              _loadAll();
            },
          ),
        ),
        SizedBox(
          width: isDesktop ? 230 : 190,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _filterContactId,
            decoration: const InputDecoration(
              labelText: 'Customer',
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('All Contacts', overflow: TextOverflow.ellipsis),
              ),
              ..._contacts.map(
                (c) => DropdownMenuItem(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: (v) {
              setState(() => _filterContactId = v ?? '');
              _loadAll();
            },
          ),
        ),
        OutlinedButton.icon(
          style: AdaptiveButtonStyles.inlineOutlined,
          onPressed: () async {
            final picked = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2024),
              lastDate: DateTime(2030),
            );
            if (picked != null) {
              setState(() {
                _filterStartDate =
                    picked.start.toIso8601String().split('T').first;
                _filterEndDate = picked.end.toIso8601String().split('T').first;
              });
              _loadAll();
            }
          },
          icon: const Icon(Icons.date_range_outlined, size: 16),
          label: Text(
            _filterStartDate.isEmpty
                ? 'Date Range'
                : '$_filterStartDate..$_filterEndDate',
          ),
        ),
        if (_filterStartDate.isNotEmpty ||
            _filterType.isNotEmpty ||
            _filterMaterial.isNotEmpty ||
            _filterContactId.isNotEmpty)
          TextButton(
            onPressed: () {
              _filterMaterialCtrl.clear();
              setState(() {
                _filterType = '';
                _filterMaterial = '';
                _filterContactId = '';
                _filterStartDate = '';
                _filterEndDate = '';
              });
              _loadAll();
            },
            child: const Text('Clear Filters'),
          ),
      ],
    );

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Ledger & History (${_ledger.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () => _showLedgerDialog(initialType: 'sale'),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('New Entry'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (isDesktop)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppConstants.radiusMd),
                    border: Border.all(color: AppColors.borderLight),
                  ),
                  child: filterControls,
                )
              else
                filterControls,
              const SizedBox(height: 14),
              if (_ledger.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(14),
                  child: Text('No ledger transactions match the selected filters.'),
                )
              else if (isDesktop)
                DesktopDataTableCard(
                  minTableWidth: 1000,
                  columns: const [
                    DataColumn(label: Text('Date')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Material')),
                    DataColumn(label: Text('Quantity')),
                    DataColumn(label: Text('Rate (INR)')),
                    DataColumn(label: Text('Contact')),
                    DataColumn(label: Text('Total (INR)')),
                    DataColumn(label: Text('Due (INR)')),
                    DataColumn(label: Text('Action')),
                  ],
                  rows: _ledger
                      .map(
                        (entry) => DataRow(
                          cells: [
                            DataCell(Text(entry.entryDate)),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: entry.entryType == 'sale'
                                      ? AppColors.successContainer
                                      : AppColors.surfaceVariant,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  entry.entryType.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).statusChip,
                                    fontWeight: FontWeight.w700,
                                    color: entry.entryType == 'sale'
                                        ? AppColors.success
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(Text(entry.materialCategory)),
                            DataCell(
                              Text(
                                '${entry.quantity.toStringAsFixed(1)} ${entry.unit}',
                              ),
                            ),
                            DataCell(
                              Text(entry.ratePerUnit.toStringAsFixed(2)),
                            ),
                            DataCell(Text(entry.contactName ?? '-')),
                            DataCell(
                              Text(
                                entry.totalAmount.toStringAsFixed(2),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: entry.entryType == 'sale'
                                      ? AppColors.success
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                entry.balanceDue.toStringAsFixed(2),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: entry.balanceDue > 0
                                      ? AppColors.warning
                                      : AppColors.success,
                                ),
                              ),
                            ),
                            DataCell(
                              entry.balanceDue > 0
                                  ? TextButton(
                                      onPressed: () =>
                                          _showSettlePaymentDialog(entry),
                                      child: const Text('Settle Due'),
                                    )
                                  : const Text('Settled'),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._ledger.map(
                  (entry) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${entry.entryType.toUpperCase()} • ${entry.materialCategory}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'INR ${entry.totalAmount.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: entry.entryType == 'sale'
                                      ? AppColors.success
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${entry.entryDate} • ${entry.quantity.toStringAsFixed(1)} ${entry.unit} @ INR ${entry.ratePerUnit.toStringAsFixed(2)}'
                            '${entry.contactName != null ? ' • ${entry.contactName}' : ''}',
                            style: TextStyle(
                              fontSize: AppTypography.of(context).secondary,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'Paid: INR ${entry.amountPaid.toStringAsFixed(2)} | Due: INR ${entry.balanceDue.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    color: entry.balanceDue > 0
                                        ? AppColors.warning
                                        : AppColors.success,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (entry.balanceDue > 0)
                                TextButton(
                                  onPressed: () =>
                                      _showSettlePaymentDialog(entry),
                                  child: const Text('Settle Due'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_history.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Unified Timeline (${_history.length})',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                ResponsiveGrid(
                  mobileColumns: 1,
                  tabletColumns: 2,
                  desktopColumns: 3,
                  children: _history
                      .take(12)
                      .map(
                        (h) => AppCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${h.entryDate} • ${h.sourceType} • ${h.materialCategory ?? h.categoryOrMode}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                  ),
                                ),
                              ),
                              Text(
                                'INR ${h.totalAmount.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: AppTypography.of(
                                    context,
                                  ).secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ],
          ),
        ),
      ],
      ),
    );
  }

  Widget _buildCustomersTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Customers & Buyers (${_contacts.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: _showAddContactDialog,
                    icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                    label: const Text('Add Contact'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_contacts.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(14),
                  child: Text('No customers or buyers saved yet.'),
                )
              else if (isDesktop)
                DesktopDataTableCard(
                  minTableWidth: 920,
                  columns: const [
                    DataColumn(label: Text('Name')),
                    DataColumn(label: Text('Type')),
                    DataColumn(label: Text('Phone')),
                    DataColumn(label: Text('City / Area')),
                    DataColumn(label: Text('Transactions')),
                    DataColumn(label: Text('Balance')),
                    DataColumn(label: Text('History')),
                  ],
                  rows: _contacts
                      .map(
                        (c) => DataRow(
                          cells: [
                            DataCell(
                              Text(
                                c.name,
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                            DataCell(Text(c.contactType.toUpperCase())),
                            DataCell(Text(c.phone ?? 'No phone')),
                            DataCell(
                              Text(
                                [c.area, c.city]
                                    .where((s) => s != null && s.isNotEmpty)
                                    .join(', ')
                                    .ifEmpty('-'),
                              ),
                            ),
                            DataCell(Text('${c.transactionCount} txns')),
                            DataCell(
                              Text(
                                c.receivableBalance > 0
                                    ? 'Get INR ${c.receivableBalance.toStringAsFixed(2)}'
                                    : c.payableBalance > 0
                                        ? 'Pay INR ${c.payableBalance.toStringAsFixed(2)}'
                                        : 'Settled',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: c.receivableBalance > 0
                                      ? AppColors.success
                                      : c.payableBalance > 0
                                          ? AppColors.warning
                                          : AppColors.textSecondary,
                                ),
                              ),
                            ),
                            DataCell(
                              TextButton(
                                onPressed: () => _showContactHistory(c),
                                child: const Text('View'),
                              ),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._contacts.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      onTap: () => _showContactHistory(c),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  c.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${c.contactType.toUpperCase()} • ${c.phone ?? 'No phone'} • ${c.transactionCount} txns',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (c.receivableBalance > 0)
                                Text(
                                  'Get INR ${c.receivableBalance.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    color: AppColors.success,
                                    fontWeight: FontWeight.bold,
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                  ),
                                ),
                              if (c.payableBalance > 0)
                                Text(
                                  'Pay INR ${c.payableBalance.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    color: AppColors.warning,
                                    fontWeight: FontWeight.bold,
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                  ),
                                ),
                              if (c.receivableBalance == 0 &&
                                  c.payableBalance == 0)
                                Text(
                                  'Settled',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                  ),
                                ),
                            ],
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
    );
  }

  Widget _buildCashbookTab() {
    final isDesktop = ScreenSize.of(context) == ScreenSize.desktop;
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          0,
          AppConstants.spacingMd,
          0,
          AppConstants.floatingOverlayBottomClearance,
        ),
        children: [
          ResponsivePageContainer(
            desktopMaxWidth: 1400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Daily Income & Expenses (${_cashbook.length})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: AdaptiveButtonStyles.inlinePrimary,
                    onPressed: () =>
                        _showCashbookDialog(initialKind: 'expense'),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Entry'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_cashbook.isEmpty)
                const AppCard(
                  padding: EdgeInsets.all(14),
                  child: Text('No daily operating income or expense records yet.'),
                )
              else if (isDesktop)
                DesktopDataTableCard(
                  minTableWidth: 920,
                  columns: const [
                    DataColumn(label: Text('Date')),
                    DataColumn(label: Text('Kind')),
                    DataColumn(label: Text('Category')),
                    DataColumn(label: Text('Description')),
                    DataColumn(label: Text('Amount (INR)')),
                  ],
                  rows: _cashbook
                      .map(
                        (cb) => DataRow(
                          cells: [
                            DataCell(Text(cb.entryDate)),
                            DataCell(
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: cb.kind == 'income'
                                      ? AppColors.successContainer
                                      : AppColors.errorContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  cb.kind.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).statusChip,
                                    fontWeight: FontWeight.w700,
                                    color: cb.kind == 'income'
                                        ? AppColors.success
                                        : AppColors.error,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(Text(cb.category)),
                            DataCell(Text(cb.description ?? '-')),
                            DataCell(
                              Text(
                                'INR ${cb.amount.toStringAsFixed(2)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: cb.kind == 'income'
                                      ? AppColors.success
                                      : AppColors.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                      .toList(),
                )
              else
                ..._cashbook.map(
                  (cb) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            cb.kind == 'income'
                                ? Icons.arrow_downward_rounded
                                : Icons.arrow_upward_rounded,
                            color: cb.kind == 'income'
                                ? AppColors.success
                                : AppColors.error,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${cb.kind.toUpperCase()} • ${cb.category}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  '${cb.entryDate}${cb.description != null ? ' • ${cb.description}' : ''}',
                                  style: TextStyle(
                                    fontSize: AppTypography.of(
                                      context,
                                    ).secondary,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            'INR ${cb.amount.toStringAsFixed(2)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: cb.kind == 'income'
                                  ? AppColors.success
                                  : AppColors.error,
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
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
