import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/app_constants.dart';
import '../models/collector_business_models.dart';
import 'auth_service.dart';
import 'collector_business_service.dart';
import 'voice_command_parser.dart';

/// Persistent offline voice operation queued per collector account.
class QueuedVoiceOperation {
  final String clientOperationId;
  final String ownerUserId;
  final String operationType; // collection | purchase | sale | expense | income
  final String language;
  final String clientCreatedAtIso;
  final String entryDateIso;
  final String? materialCategory;
  final String? quantity;
  final String unit;
  final String? ratePerUnit;
  final String? amount;
  final String paymentMode;
  final String? category;
  final String? contactId;
  final String? contactName;
  final String? notes;
  final String syncStatus; // pending | failed | synced
  final String? errorDetail;
  final String? resourceId;

  const QueuedVoiceOperation({
    required this.clientOperationId,
    required this.ownerUserId,
    required this.operationType,
    required this.language,
    required this.clientCreatedAtIso,
    required this.entryDateIso,
    this.materialCategory,
    this.quantity,
    this.unit = 'kg',
    this.ratePerUnit,
    this.amount,
    this.paymentMode = 'cash',
    this.category,
    this.contactId,
    this.contactName,
    this.notes,
    this.syncStatus = 'pending',
    this.errorDetail,
    this.resourceId,
  });

  QueuedVoiceOperation copyWith({
    String? operationType,
    String? materialCategory,
    String? quantity,
    String? unit,
    String? ratePerUnit,
    String? amount,
    String? paymentMode,
    String? category,
    String? contactName,
    String? notes,
    String? syncStatus,
    String? errorDetail,
    String? resourceId,
  }) {
    return QueuedVoiceOperation(
      clientOperationId: clientOperationId,
      ownerUserId: ownerUserId,
      operationType: operationType ?? this.operationType,
      language: language,
      clientCreatedAtIso: clientCreatedAtIso,
      entryDateIso: entryDateIso,
      materialCategory: materialCategory ?? this.materialCategory,
      quantity: quantity ?? this.quantity,
      unit: unit ?? this.unit,
      ratePerUnit: ratePerUnit ?? this.ratePerUnit,
      amount: amount ?? this.amount,
      paymentMode: paymentMode ?? this.paymentMode,
      category: category ?? this.category,
      contactId: contactId,
      contactName: contactName ?? this.contactName,
      notes: notes ?? this.notes,
      syncStatus: syncStatus ?? this.syncStatus,
      errorDetail: errorDetail,
      resourceId: resourceId ?? this.resourceId,
    );
  }

  Map<String, dynamic> toApiPayload() => {
        'client_operation_id': clientOperationId,
        'operation_type': operationType,
        'language': language,
        'client_created_at': clientCreatedAtIso,
        'entry_date': entryDateIso,
        if (materialCategory != null) 'material_category': materialCategory,
        if (quantity != null) 'quantity': quantity,
        'unit': unit,
        if (ratePerUnit != null) 'rate_per_unit': ratePerUnit,
        if (amount != null) 'amount': amount,
        'payment_mode': paymentMode,
        if (category != null) 'category': category,
        if (contactId != null) 'contact_id': contactId,
        if (contactName != null && contactName!.isNotEmpty) 'contact_name': contactName,
        if (notes != null && notes!.isNotEmpty) 'notes': notes,
      };

  Map<String, dynamic> toStorageJson() => {
        'client_operation_id': clientOperationId,
        'owner_user_id': ownerUserId,
        'operation_type': operationType,
        'language': language,
        'client_created_at': clientCreatedAtIso,
        'entry_date': entryDateIso,
        'material_category': materialCategory,
        'quantity': quantity,
        'unit': unit,
        'rate_per_unit': ratePerUnit,
        'amount': amount,
        'payment_mode': paymentMode,
        'category': category,
        'contact_id': contactId,
        'contact_name': contactName,
        'notes': notes,
        'sync_status': syncStatus,
        'error_detail': errorDetail,
        'resource_id': resourceId,
      };

  factory QueuedVoiceOperation.fromStorageJson(Map<String, dynamic> json) {
    return QueuedVoiceOperation(
      clientOperationId: (json['client_operation_id'] ?? '').toString(),
      ownerUserId: (json['owner_user_id'] ?? '').toString(),
      operationType: (json['operation_type'] ?? 'collection').toString(),
      language: (json['language'] ?? 'en').toString(),
      clientCreatedAtIso: (json['client_created_at'] ?? '').toString(),
      entryDateIso: (json['entry_date'] ?? '').toString(),
      materialCategory: json['material_category']?.toString(),
      quantity: json['quantity']?.toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      ratePerUnit: json['rate_per_unit']?.toString(),
      amount: json['amount']?.toString(),
      paymentMode: (json['payment_mode'] ?? 'cash').toString(),
      category: json['category']?.toString(),
      contactId: json['contact_id']?.toString(),
      contactName: json['contact_name']?.toString(),
      notes: json['notes']?.toString(),
      syncStatus: (json['sync_status'] ?? 'pending').toString(),
      errorDetail: json['error_detail']?.toString(),
      resourceId: json['resource_id']?.toString(),
    );
  }
}

class OfflineBusinessSnapshot {
  final CollectorDashboardModel? dashboard;
  final List<CollectorContactModel> contacts;
  final String? syncedAtIso;

  const OfflineBusinessSnapshot({
    this.dashboard,
    this.contacts = const [],
    this.syncedAtIso,
  });
}

/// Manages persistent user-scoped local queue, business snapshots, and idempotent backend sync.
class OfflineVoiceStore {
  OfflineVoiceStore._();

  static final OfflineVoiceStore instance = OfflineVoiceStore._();

  static const int _schemaVersion = 1;
  http.Client _client = http.Client();

  @visibleForTesting
  void setHttpClientForTest(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  void resetHttpClientForTest() {
    _client = http.Client();
  }

  String _queueKey(String userId) => 'kabadisetu_voice_queue_v${_schemaVersion}_$userId';
  String _cacheKey(String userId) => 'kabadisetu_voice_biz_cache_v${_schemaVersion}_$userId';

  Future<List<QueuedVoiceOperation>> loadQueue(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_queueKey(userId));
      if (raw == null || raw.isEmpty) return [];
      final envelope = jsonDecode(raw);
      if (envelope is! Map<String, dynamic>) return [];
      final items = (envelope['items'] as List?) ?? [];
      return items
          .whereType<Map<String, dynamic>>()
          .map(QueuedVoiceOperation.fromStorageJson)
          .where((op) => op.ownerUserId == userId)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveQueue(String userId, List<QueuedVoiceOperation> items) async {
    final prefs = await SharedPreferences.getInstance();
    final envelope = jsonEncode({
      'schema_version': _schemaVersion,
      'owner_user_id': userId,
      'items': items.map((e) => e.toStorageJson()).toList(),
    });
    await prefs.setString(_queueKey(userId), envelope);
  }

  Future<QueuedVoiceOperation> enqueueCommand({
    required String userId,
    required ParsedVoiceCommand command,
    String? customOpId,
  }) async {
    final items = await loadQueue(userId);
    final now = DateTime.now().toUtc();
    final opId = customOpId ?? 'vop-${now.microsecondsSinceEpoch}-${items.length}';
    final opType = switch (command.intent) {
      VoiceCommandIntent.collection => 'collection',
      VoiceCommandIntent.purchase => 'purchase',
      VoiceCommandIntent.sale => 'sale',
      VoiceCommandIntent.expense => 'expense',
      VoiceCommandIntent.income => 'income',
      _ => throw ArgumentError('Intent ${command.intent} is not a write operation.'),
    };

    final op = QueuedVoiceOperation(
      clientOperationId: opId,
      ownerUserId: userId,
      operationType: opType,
      language: command.language,
      clientCreatedAtIso: now.toIso8601String(),
      entryDateIso: command.entryDateIso ?? now.toIso8601String().substring(0, 10),
      materialCategory: command.materialCategory,
      quantity: command.quantity,
      unit: command.unit,
      ratePerUnit: command.ratePerUnit,
      amount: command.amount,
      paymentMode: command.paymentMode,
      category: command.expenseCategory,
      contactName: command.contactName,
      notes: command.rawText,
      syncStatus: 'pending',
    );
    items.add(op);
    await _saveQueue(userId, items);
    return op;
  }

  Future<void> updateQueuedOperation(String userId, QueuedVoiceOperation updated) async {
    final items = await loadQueue(userId);
    final idx = items.indexWhere((e) => e.clientOperationId == updated.clientOperationId);
    if (idx != -1) {
      items[idx] = updated.copyWith(syncStatus: 'pending', errorDetail: null);
      await _saveQueue(userId, items);
    }
  }

  Future<void> removeQueuedOperation(String userId, String clientOperationId) async {
    final items = await loadQueue(userId);
    items.removeWhere((e) => e.clientOperationId == clientOperationId);
    await _saveQueue(userId, items);
  }

  Future<OfflineBusinessSnapshot> loadBusinessSnapshot(String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(userId));
      if (raw == null || raw.isEmpty) return const OfflineBusinessSnapshot();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final dash = map['dashboard'] is Map<String, dynamic>
          ? CollectorDashboardModel.fromJson(map['dashboard'] as Map<String, dynamic>)
          : null;
      final contacts = ((map['contacts'] as List?) ?? [])
          .whereType<Map<String, dynamic>>()
          .map(CollectorContactModel.fromJson)
          .toList();
      return OfflineBusinessSnapshot(
        dashboard: dash,
        contacts: contacts,
        syncedAtIso: map['synced_at']?.toString(),
      );
    } catch (_) {
      return const OfflineBusinessSnapshot();
    }
  }

  Future<void> saveBusinessSnapshot(
    String userId, {
    required Map<String, dynamic> dashboardJson,
    required List<Map<String, dynamic>> contactsJson,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheKey(userId),
      jsonEncode({
        'schema_version': _schemaVersion,
        'synced_at': DateTime.now().toUtc().toIso8601String(),
        'dashboard': dashboardJson,
        'contacts': contactsJson,
      }),
    );
  }

  /// Fetch fresh collector dashboard + contacts from server and cache locally.
  Future<OfflineBusinessSnapshot> refreshFromServer(String userId) async {
    final dash = await CollectorBusinessService.instance.fetchDashboard(autoSync: true);
    final contacts = await CollectorBusinessService.instance.fetchContacts();

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _cacheKey(userId),
      jsonEncode({
        'schema_version': _schemaVersion,
        'synced_at': DateTime.now().toUtc().toIso8601String(),
        'dashboard': {
          'collected_quantity_kg': dash.collectedQuantityKg,
          'sold_quantity_kg': dash.soldQuantityKg,
          'available_inventory_kg': dash.availableInventoryKg,
          'sales_revenue_inr': dash.salesRevenueInr,
          'other_income_inr': dash.otherIncomeInr,
          'total_revenue_inr': dash.totalRevenueInr,
          'purchase_cost_inr': dash.purchaseCostInr,
          'operating_expenses_inr': dash.operatingExpensesInr,
          'total_expenses_inr': dash.totalExpensesInr,
          'net_profit_inr': dash.netProfitInr,
          'receivable_balance_inr': dash.receivableBalanceInr,
          'payable_balance_inr': dash.payableBalanceInr,
          'contacts_count': dash.contactsCount,
          'inventory_lots_count': dash.inventoryLotsCount,
          'ledger_entries_count': dash.ledgerEntriesCount,
          'cashbook_entries_count': dash.cashbookEntriesCount,
          'sync_summary': {
            'inventory_lots_created': dash.syncSummary.inventoryLotsCreated,
            'ledger_entries_created': dash.syncSummary.ledgerEntriesCreated,
            'ledger_entries_updated': dash.syncSummary.ledgerEntriesUpdated,
          },
          'inventory_by_material': dash.inventoryByMaterial
              .map((m) => {
                    'material_category': m.materialCategory,
                    'unit': m.unit,
                    'available_quantity': m.availableQuantity,
                    'initial_quantity': m.initialQuantity,
                    'lot_count': m.lotCount,
                  })
              .toList(),
          'recent_transactions': const [],
        },
        'contacts': contacts
            .map((c) => {
                  'id': c.id,
                  'name': c.name,
                  'contact_type': c.contactType,
                  'phone': c.phone,
                  'email': c.email,
                  'city': c.city,
                  'area': c.area,
                  'address': c.address,
                  'notes': c.notes,
                  'is_active': c.isActive,
                  'transaction_count': c.transactionCount,
                  'total_purchases_amount': c.totalPurchasesAmount,
                  'total_sales_amount': c.totalSalesAmount,
                  'receivable_balance': c.receivableBalance,
                  'payable_balance': c.payableBalance,
                  'net_balance': c.netBalance,
                })
            .toList(),
      }),
    );
    return OfflineBusinessSnapshot(
      dashboard: dash,
      contacts: contacts,
      syncedAtIso: DateTime.now().toUtc().toIso8601String(),
    );
  }

  /// Synchronize all pending & retryable failed operations idempotently with FastAPI.
  Future<List<QueuedVoiceOperation>> synchronizeQueue(String userId) async {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw StateError('Authentication token unavailable for synchronization.');
    }

    final items = await loadQueue(userId);
    final toSync = items
        .where((e) => e.syncStatus == 'pending' || e.syncStatus == 'failed')
        .toList();
    if (toSync.isEmpty) return items;

    final uri = AppConstants.apiV1Uri('/collector/business/voice-sync');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'operations': toSync.map((e) => e.toApiPayload()).toList(),
          }),
        )
        .timeout(AppConstants.apiTimeout);

    if (resp.statusCode != 200) {
      throw Exception('Sync failed with HTTP ${resp.statusCode}');
    }

    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final results = ((decoded['results'] as List?) ?? []).whereType<Map<String, dynamic>>();
    final resultMap = <String, Map<String, dynamic>>{
      for (final r in results) (r['client_operation_id'] ?? '').toString(): r,
    };

    final updatedList = items.map((op) {
      final res = resultMap[op.clientOperationId];
      if (res == null) return op;
      final status = (res['status'] ?? '').toString();
      if (status == 'synced' || status == 'already_synced') {
        return op.copyWith(
          syncStatus: 'synced',
          resourceId: res['resource_id']?.toString(),
          errorDetail: null,
        );
      }
      return op.copyWith(
        syncStatus: 'failed',
        errorDetail: res['error_detail']?.toString() ?? 'Validation failed during sync.',
      );
    }).toList();

    await _saveQueue(userId, updatedList);

    if (decoded['dashboard'] is Map<String, dynamic>) {
      final existing = await loadBusinessSnapshot(userId);
      await saveBusinessSnapshot(
        userId,
        dashboardJson: decoded['dashboard'] as Map<String, dynamic>,
        contactsJson: existing.contacts
            .map((c) => {
                  'id': c.id,
                  'name': c.name,
                  'contact_type': c.contactType,
                  'phone': c.phone,
                  'email': c.email,
                  'city': c.city,
                  'area': c.area,
                  'address': c.address,
                  'notes': c.notes,
                  'is_active': c.isActive,
                  'transaction_count': c.transactionCount,
                  'total_purchases_amount': c.totalPurchasesAmount,
                  'total_sales_amount': c.totalSalesAmount,
                  'receivable_balance': c.receivableBalance,
                  'payable_balance': c.payableBalance,
                  'net_balance': c.netBalance,
                })
            .toList(),
      );
    }
    return updatedList;
  }

  /// Computes honest stock per material = last server snapshot + pending local delta.
  Map<String, ({double serverQty, double pendingDelta})> computeEffectiveStock({
    required CollectorDashboardModel? snapshot,
    required List<QueuedVoiceOperation> queue,
  }) {
    final map = <String, ({double serverQty, double pendingDelta})>{};
    if (snapshot != null) {
      for (final item in snapshot.inventoryByMaterial) {
        final key = item.materialCategory.toLowerCase();
        final qty = item.availableQuantity;
        final prev = map[key];
        map[key] = (
          serverQty: (prev?.serverQty ?? 0.0) + qty,
          pendingDelta: prev?.pendingDelta ?? 0.0,
        );
      }
    }
    for (final op in queue) {
      if (op.syncStatus == 'synced' || op.materialCategory == null || op.quantity == null) {
        continue;
      }
      final key = op.materialCategory!.toLowerCase();
      final q = double.tryParse(op.quantity!) ?? 0.0;
      final delta = (op.operationType == 'sale') ? -q : q;
      final prev = map[key];
      map[key] = (
        serverQty: prev?.serverQty ?? 0.0,
        pendingDelta: (prev?.pendingDelta ?? 0.0) + delta,
      );
    }
    return map;
  }
}
