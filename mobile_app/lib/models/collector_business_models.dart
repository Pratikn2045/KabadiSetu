// Models for Collector Livelihood & Business Management (Phase 1).

double _parseDecimalDouble(dynamic value, [double fallback = 0.0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

class CollectorContactModel {
  final String id;
  final String name;
  final String contactType;
  final String? phone;
  final String? email;
  final String? city;
  final String? area;
  final String? address;
  final String? notes;
  final bool isActive;
  final int transactionCount;
  final double totalPurchasesAmount;
  final double totalSalesAmount;
  final double receivableBalance;
  final double payableBalance;
  final double netBalance;

  const CollectorContactModel({
    required this.id,
    required this.name,
    required this.contactType,
    this.phone,
    this.email,
    this.city,
    this.area,
    this.address,
    this.notes,
    this.isActive = true,
    this.transactionCount = 0,
    this.totalPurchasesAmount = 0,
    this.totalSalesAmount = 0,
    this.receivableBalance = 0,
    this.payableBalance = 0,
    this.netBalance = 0,
  });

  factory CollectorContactModel.fromJson(Map<String, dynamic> json) {
    return CollectorContactModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      contactType: (json['contact_type'] ?? 'supplier').toString(),
      phone: json['phone'] as String?,
      email: json['email'] as String?,
      city: json['city'] as String?,
      area: json['area'] as String?,
      address: json['address'] as String?,
      notes: json['notes'] as String?,
      isActive: (json['is_active'] as bool?) ?? true,
      transactionCount: (json['transaction_count'] as num?)?.toInt() ?? 0,
      totalPurchasesAmount: _parseDecimalDouble(json['total_purchases_amount']),
      totalSalesAmount: _parseDecimalDouble(json['total_sales_amount']),
      receivableBalance: _parseDecimalDouble(json['receivable_balance']),
      payableBalance: _parseDecimalDouble(json['payable_balance']),
      netBalance: _parseDecimalDouble(json['net_balance']),
    );
  }
}

class CollectorInventoryItemModel {
  final String id;
  final String materialCategory;
  final String unit;
  final double initialQuantity;
  final double availableQuantity;
  final String acquisitionSource;
  final String? pickupId;
  final String? contactId;
  final String? contactName;
  final DateTime? acquiredAt;
  final String? notes;

  const CollectorInventoryItemModel({
    required this.id,
    required this.materialCategory,
    required this.unit,
    required this.initialQuantity,
    required this.availableQuantity,
    required this.acquisitionSource,
    this.pickupId,
    this.contactId,
    this.contactName,
    this.acquiredAt,
    this.notes,
  });

  factory CollectorInventoryItemModel.fromJson(Map<String, dynamic> json) {
    return CollectorInventoryItemModel(
      id: (json['id'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      initialQuantity: _parseDecimalDouble(json['initial_quantity']),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      acquisitionSource: (json['acquisition_source'] ?? 'direct_purchase').toString(),
      pickupId: json['pickup_id'] as String?,
      contactId: json['contact_id'] as String?,
      contactName: json['contact_name'] as String?,
      acquiredAt: json['acquired_at'] != null
          ? DateTime.tryParse(json['acquired_at'].toString())
          : null,
      notes: json['notes'] as String?,
    );
  }
}

class CollectorInventorySummaryModel {
  final String materialCategory;
  final String unit;
  final double availableQuantity;
  final double initialQuantity;
  final int lotCount;

  const CollectorInventorySummaryModel({
    required this.materialCategory,
    required this.unit,
    required this.availableQuantity,
    required this.initialQuantity,
    required this.lotCount,
  });

  factory CollectorInventorySummaryModel.fromJson(Map<String, dynamic> json) {
    return CollectorInventorySummaryModel(
      materialCategory: (json['material_category'] ?? '').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      initialQuantity: _parseDecimalDouble(json['initial_quantity']),
      lotCount: (json['lot_count'] as num?)?.toInt() ?? 0,
    );
  }
}

class CollectorLedgerEntryModel {
  final String id;
  final String entryType;
  final String? contactId;
  final String? contactName;
  final String? pickupId;
  final String? transactionId;
  final String materialCategory;
  final double quantity;
  final String unit;
  final double ratePerUnit;
  final double totalAmount;
  final double amountPaid;
  final double balanceDue;
  final String paymentMode;
  final String entryDate;
  final String? notes;

  const CollectorLedgerEntryModel({
    required this.id,
    required this.entryType,
    this.contactId,
    this.contactName,
    this.pickupId,
    this.transactionId,
    required this.materialCategory,
    required this.quantity,
    required this.unit,
    required this.ratePerUnit,
    required this.totalAmount,
    required this.amountPaid,
    required this.balanceDue,
    required this.paymentMode,
    required this.entryDate,
    this.notes,
  });

  factory CollectorLedgerEntryModel.fromJson(Map<String, dynamic> json) {
    return CollectorLedgerEntryModel(
      id: (json['id'] ?? '').toString(),
      entryType: (json['entry_type'] ?? 'purchase').toString(),
      contactId: json['contact_id'] as String?,
      contactName: json['contact_name'] as String?,
      pickupId: json['pickup_id'] as String?,
      transactionId: json['transaction_id'] as String?,
      materialCategory: (json['material_category'] ?? '').toString(),
      quantity: _parseDecimalDouble(json['quantity']),
      unit: (json['unit'] ?? 'kg').toString(),
      ratePerUnit: _parseDecimalDouble(json['rate_per_unit']),
      totalAmount: _parseDecimalDouble(json['total_amount']),
      amountPaid: _parseDecimalDouble(json['amount_paid']),
      balanceDue: _parseDecimalDouble(json['balance_due']),
      paymentMode: (json['payment_mode'] ?? 'cash').toString(),
      entryDate: (json['entry_date'] ?? '').toString(),
      notes: json['notes'] as String?,
    );
  }
}

class CollectorCashbookEntryModel {
  final String id;
  final String kind;
  final String category;
  final double amount;
  final String entryDate;
  final String? description;
  final String? contactId;
  final String? contactName;

  const CollectorCashbookEntryModel({
    required this.id,
    required this.kind,
    required this.category,
    required this.amount,
    required this.entryDate,
    this.description,
    this.contactId,
    this.contactName,
  });

  factory CollectorCashbookEntryModel.fromJson(Map<String, dynamic> json) {
    return CollectorCashbookEntryModel(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] ?? 'expense').toString(),
      category: (json['category'] ?? '').toString(),
      amount: _parseDecimalDouble(json['amount']),
      entryDate: (json['entry_date'] ?? '').toString(),
      description: json['description'] as String?,
      contactId: json['contact_id'] as String?,
      contactName: json['contact_name'] as String?,
    );
  }
}

class CollectorTransactionHistoryItemModel {
  final String id;
  final String sourceType;
  final String entryDate;
  final String? materialCategory;
  final String? contactId;
  final String? contactName;
  final String? pickupId;
  final String? transactionId;
  final double? quantity;
  final String? unit;
  final double? ratePerUnit;
  final double totalAmount;
  final double amountPaid;
  final double balanceDue;
  final String categoryOrMode;
  final String? notes;

  const CollectorTransactionHistoryItemModel({
    required this.id,
    required this.sourceType,
    required this.entryDate,
    this.materialCategory,
    this.contactId,
    this.contactName,
    this.pickupId,
    this.transactionId,
    this.quantity,
    this.unit,
    this.ratePerUnit,
    required this.totalAmount,
    required this.amountPaid,
    required this.balanceDue,
    required this.categoryOrMode,
    this.notes,
  });

  factory CollectorTransactionHistoryItemModel.fromJson(Map<String, dynamic> json) {
    return CollectorTransactionHistoryItemModel(
      id: (json['id'] ?? '').toString(),
      sourceType: (json['source_type'] ?? '').toString(),
      entryDate: (json['entry_date'] ?? '').toString(),
      materialCategory: json['material_category'] as String?,
      contactId: json['contact_id'] as String?,
      contactName: json['contact_name'] as String?,
      pickupId: json['pickup_id'] as String?,
      transactionId: json['transaction_id'] as String?,
      quantity: json['quantity'] != null ? _parseDecimalDouble(json['quantity']) : null,
      unit: json['unit'] as String?,
      ratePerUnit: json['rate_per_unit'] != null
          ? _parseDecimalDouble(json['rate_per_unit'])
          : null,
      totalAmount: _parseDecimalDouble(json['total_amount']),
      amountPaid: _parseDecimalDouble(json['amount_paid']),
      balanceDue: _parseDecimalDouble(json['balance_due']),
      categoryOrMode: (json['category_or_mode'] ?? '').toString(),
      notes: json['notes'] as String?,
    );
  }
}

class CollectorContactDetailModel {
  final CollectorContactModel contact;
  final List<CollectorLedgerEntryModel> transactions;

  const CollectorContactDetailModel({
    required this.contact,
    this.transactions = const [],
  });

  factory CollectorContactDetailModel.fromJson(Map<String, dynamic> json) {
    final rawTxs = json['transactions'];
    return CollectorContactDetailModel(
      contact: CollectorContactModel.fromJson(
        (json['contact'] as Map<String, dynamic>?) ?? const {},
      ),
      transactions: rawTxs is List
          ? rawTxs
              .whereType<Map<String, dynamic>>()
              .map(CollectorLedgerEntryModel.fromJson)
              .toList()
          : const [],
    );
  }
}

class PickupSyncResultModel {
  final int inventoryLotsCreated;
  final int ledgerEntriesCreated;
  final int ledgerEntriesUpdated;

  const PickupSyncResultModel({
    this.inventoryLotsCreated = 0,
    this.ledgerEntriesCreated = 0,
    this.ledgerEntriesUpdated = 0,
  });

  factory PickupSyncResultModel.fromJson(Map<String, dynamic> json) {
    return PickupSyncResultModel(
      inventoryLotsCreated: (json['inventory_lots_created'] as num?)?.toInt() ?? 0,
      ledgerEntriesCreated: (json['ledger_entries_created'] as num?)?.toInt() ?? 0,
      ledgerEntriesUpdated: (json['ledger_entries_updated'] as num?)?.toInt() ?? 0,
    );
  }
}

class CollectorDashboardModel {
  final double collectedQuantityKg;
  final double soldQuantityKg;
  final double availableInventoryKg;
  final double salesRevenueInr;
  final double otherIncomeInr;
  final double totalRevenueInr;
  final double purchaseCostInr;
  final double operatingExpensesInr;
  final double totalExpensesInr;
  final double netProfitInr;
  final double receivableBalanceInr;
  final double payableBalanceInr;
  final int contactsCount;
  final int inventoryLotsCount;
  final int ledgerEntriesCount;
  final int cashbookEntriesCount;
  final PickupSyncResultModel syncSummary;
  final List<CollectorInventorySummaryModel> inventoryByMaterial;
  final List<CollectorTransactionHistoryItemModel> recentTransactions;

  const CollectorDashboardModel({
    required this.collectedQuantityKg,
    required this.soldQuantityKg,
    required this.availableInventoryKg,
    required this.salesRevenueInr,
    required this.otherIncomeInr,
    required this.totalRevenueInr,
    required this.purchaseCostInr,
    required this.operatingExpensesInr,
    required this.totalExpensesInr,
    required this.netProfitInr,
    required this.receivableBalanceInr,
    required this.payableBalanceInr,
    required this.contactsCount,
    required this.inventoryLotsCount,
    required this.ledgerEntriesCount,
    required this.cashbookEntriesCount,
    required this.syncSummary,
    this.inventoryByMaterial = const [],
    this.recentTransactions = const [],
  });

  factory CollectorDashboardModel.fromJson(Map<String, dynamic> json) {
    final invList = json['inventory_by_material'];
    final recentList = json['recent_transactions'];
    return CollectorDashboardModel(
      collectedQuantityKg: _parseDecimalDouble(json['collected_quantity_kg']),
      soldQuantityKg: _parseDecimalDouble(json['sold_quantity_kg']),
      availableInventoryKg: _parseDecimalDouble(json['available_inventory_kg']),
      salesRevenueInr: _parseDecimalDouble(json['sales_revenue_inr']),
      otherIncomeInr: _parseDecimalDouble(json['other_income_inr']),
      totalRevenueInr: _parseDecimalDouble(json['total_revenue_inr']),
      purchaseCostInr: _parseDecimalDouble(json['purchase_cost_inr']),
      operatingExpensesInr: _parseDecimalDouble(json['operating_expenses_inr']),
      totalExpensesInr: _parseDecimalDouble(json['total_expenses_inr']),
      netProfitInr: _parseDecimalDouble(json['net_profit_inr']),
      receivableBalanceInr: _parseDecimalDouble(json['receivable_balance_inr']),
      payableBalanceInr: _parseDecimalDouble(json['payable_balance_inr']),
      contactsCount: (json['contacts_count'] as num?)?.toInt() ?? 0,
      inventoryLotsCount: (json['inventory_lots_count'] as num?)?.toInt() ?? 0,
      ledgerEntriesCount: (json['ledger_entries_count'] as num?)?.toInt() ?? 0,
      cashbookEntriesCount: (json['cashbook_entries_count'] as num?)?.toInt() ?? 0,
      syncSummary: PickupSyncResultModel.fromJson(
        (json['sync_summary'] as Map<String, dynamic>?) ?? const {},
      ),
      inventoryByMaterial: invList is List
          ? invList
              .whereType<Map<String, dynamic>>()
              .map(CollectorInventorySummaryModel.fromJson)
              .toList()
          : const [],
      recentTransactions: recentList is List
          ? recentList
              .whereType<Map<String, dynamic>>()
              .map(CollectorTransactionHistoryItemModel.fromJson)
              .toList()
          : const [],
    );
  }
}
