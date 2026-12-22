import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../core/constants/app_constants.dart';
import '../models/collector_business_models.dart';
import 'auth_service.dart';
import 'ecosystem_service.dart';

/// HTTP client for Collector Livelihood & Business Management endpoints.
class CollectorBusinessService {
  CollectorBusinessService._();

  static final CollectorBusinessService instance = CollectorBusinessService._();

  http.Client _client = http.Client();

  @visibleForTesting
  void setHttpClientForTest(http.Client client) {
    _client = client;
  }

  @visibleForTesting
  void resetHttpClientForTest() {
    _client = http.Client();
  }

  Uri _uri(String suffix, [Map<String, String>? query]) {
    final base = AppConstants.apiV1Uri('/collector/business$suffix');
    if (query == null || query.isEmpty) return base;
    return base.replace(queryParameters: query);
  }

  Map<String, String> _authHeaders() {
    final token = AuthService.instance.accessToken;
    if (token == null || token.isEmpty) {
      throw const EcosystemException('Sign in to access collector business tools.', statusCode: 401);
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  String _extractError(http.Response response, String fallback) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic> && decoded['detail'] != null) {
        return decoded['detail'].toString();
      }
    } catch (_) {}
    return fallback;
  }

  Future<http.Response> _authed(
    Future<http.Response> Function(Map<String, String> headers) fn,
  ) async {
    var resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    if (resp.statusCode == 401 && await AuthService.instance.refreshSession()) {
      resp = await fn(_authHeaders()).timeout(AppConstants.apiTimeout);
    }
    return resp;
  }

  Future<CollectorDashboardModel> fetchDashboard({bool autoSync = true}) async {
    try {
      final resp = await _authed(
        (h) => _client.get(_uri('/dashboard', {'auto_sync': autoSync.toString()}), headers: h),
      );
      if (resp.statusCode == 200) {
        return CollectorDashboardModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
      }
      throw EcosystemException(_extractError(resp, 'Failed to load business dashboard.'), statusCode: resp.statusCode);
    } on EcosystemException {
      rethrow;
    } on TimeoutException {
      throw const EcosystemException('Timed out loading business dashboard.');
    } catch (_) {
      throw EcosystemException('Could not reach backend at ${AppConstants.effectiveApiBaseUrl}.');
    }
  }

  Future<PickupSyncResultModel> syncPickups() async {
    final resp = await _authed((h) => _client.post(_uri('/sync-pickups'), headers: h));
    if (resp.statusCode == 200) {
      return PickupSyncResultModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to sync pickups.'), statusCode: resp.statusCode);
  }

  Future<List<CollectorContactModel>> fetchContacts({String? contactType, String? query}) async {
    final params = <String, String>{};
    if (contactType != null && contactType.isNotEmpty) params['contact_type'] = contactType;
    if (query != null && query.isNotEmpty) params['q'] = query;
    final resp = await _authed((h) => _client.get(_uri('/contacts', params), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.map((e) => CollectorContactModel.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw EcosystemException(_extractError(resp, 'Failed to load contacts.'), statusCode: resp.statusCode);
  }

  Future<CollectorContactModel> createContact({
    required String name,
    required String contactType,
    String? phone,
    String? city,
    String? area,
    String? notes,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/contacts'),
        headers: h,
        body: jsonEncode({
          'name': name,
          'contact_type': contactType,
          if (phone != null && phone.isNotEmpty) 'phone': phone,
          if (city != null && city.isNotEmpty) 'city': city,
          if (area != null && area.isNotEmpty) 'area': area,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      ),
    );
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      return CollectorContactModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to create contact.'), statusCode: resp.statusCode);
  }

  Future<CollectorContactDetailModel> fetchContactTransactions(String contactId) async {
    final resp = await _authed((h) => _client.get(_uri('/contacts/$contactId/transactions'), headers: h));
    if (resp.statusCode == 200) {
      return CollectorContactDetailModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to load contact history.'), statusCode: resp.statusCode);
  }

  Future<List<CollectorInventoryItemModel>> fetchInventory({String? material, bool availableOnly = false}) async {
    final params = <String, String>{};
    if (material != null && material.isNotEmpty) params['material'] = material;
    if (availableOnly) params['available_only'] = 'true';
    final resp = await _authed((h) => _client.get(_uri('/inventory', params), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.map((e) => CollectorInventoryItemModel.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw EcosystemException(_extractError(resp, 'Failed to load inventory.'), statusCode: resp.statusCode);
  }

  Future<CollectorInventoryItemModel> addInventory({
    required String materialCategory,
    required double quantity,
    String unit = 'kg',
    String acquisitionSource = 'opening_stock',
    String? contactId,
    double? ratePerUnit,
    double? amountPaid,
    String paymentMode = 'cash',
    String? notes,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/inventory'),
        headers: h,
        body: jsonEncode({
          'material_category': materialCategory,
          'quantity': quantity.toStringAsFixed(3),
          'unit': unit,
          'acquisition_source': acquisitionSource,
          if (contactId != null && contactId.isNotEmpty) 'contact_id': contactId,
          if (ratePerUnit != null) 'rate_per_unit': ratePerUnit.toStringAsFixed(2),
          if (amountPaid != null) 'amount_paid': amountPaid.toStringAsFixed(2),
          'payment_mode': paymentMode,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      ),
    );
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      return CollectorInventoryItemModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to add inventory.'), statusCode: resp.statusCode);
  }

  Future<List<CollectorLedgerEntryModel>> fetchLedger({
    String? entryType,
    String? material,
    String? contactId,
    String? startDate,
    String? endDate,
    bool outstandingOnly = false,
  }) async {
    final params = <String, String>{};
    if (entryType != null && entryType.isNotEmpty) params['entry_type'] = entryType;
    if (material != null && material.isNotEmpty) params['material'] = material;
    if (contactId != null && contactId.isNotEmpty) params['contact_id'] = contactId;
    if (startDate != null && startDate.isNotEmpty) params['start_date'] = startDate;
    if (endDate != null && endDate.isNotEmpty) params['end_date'] = endDate;
    if (outstandingOnly) params['outstanding_only'] = 'true';
    final resp = await _authed((h) => _client.get(_uri('/ledger', params), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.map((e) => CollectorLedgerEntryModel.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw EcosystemException(_extractError(resp, 'Failed to load ledger.'), statusCode: resp.statusCode);
  }

  Future<CollectorLedgerEntryModel> createLedgerEntry({
    required String entryType,
    required String materialCategory,
    required double quantity,
    String unit = 'kg',
    required double ratePerUnit,
    double? amountPaid,
    String paymentMode = 'cash',
    String? contactId,
    String? entryDate,
    String? notes,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/ledger'),
        headers: h,
        body: jsonEncode({
          'entry_type': entryType,
          'material_category': materialCategory,
          'quantity': quantity.toStringAsFixed(3),
          'unit': unit,
          'rate_per_unit': ratePerUnit.toStringAsFixed(2),
          if (amountPaid != null) 'amount_paid': amountPaid.toStringAsFixed(2),
          'payment_mode': paymentMode,
          if (contactId != null && contactId.isNotEmpty) 'contact_id': contactId,
          if (entryDate != null && entryDate.isNotEmpty) 'entry_date': entryDate,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      ),
    );
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      return CollectorLedgerEntryModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to save ledger entry.'), statusCode: resp.statusCode);
  }

  Future<CollectorLedgerEntryModel> settleLedgerPayment({
    required String entryId,
    required double amount,
    String paymentMode = 'cash',
    String? notes,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/ledger/$entryId/payments'),
        headers: h,
        body: jsonEncode({
          'amount': amount.toStringAsFixed(2),
          'payment_mode': paymentMode,
          if (notes != null && notes.isNotEmpty) 'notes': notes,
        }),
      ),
    );
    if (resp.statusCode == 200) {
      return CollectorLedgerEntryModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to record payment.'), statusCode: resp.statusCode);
  }

  Future<List<CollectorCashbookEntryModel>> fetchCashbook({
    String? kind,
    String? category,
    String? startDate,
    String? endDate,
  }) async {
    final params = <String, String>{};
    if (kind != null && kind.isNotEmpty) params['kind'] = kind;
    if (category != null && category.isNotEmpty) params['category'] = category;
    if (startDate != null && startDate.isNotEmpty) params['start_date'] = startDate;
    if (endDate != null && endDate.isNotEmpty) params['end_date'] = endDate;
    final resp = await _authed((h) => _client.get(_uri('/cashbook', params), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list.map((e) => CollectorCashbookEntryModel.fromJson(e as Map<String, dynamic>)).toList();
    }
    throw EcosystemException(_extractError(resp, 'Failed to load cashbook.'), statusCode: resp.statusCode);
  }

  Future<CollectorCashbookEntryModel> createCashbookEntry({
    required String kind,
    required String category,
    required double amount,
    String? entryDate,
    String? description,
    String? contactId,
  }) async {
    final resp = await _authed(
      (h) => _client.post(
        _uri('/cashbook'),
        headers: h,
        body: jsonEncode({
          'kind': kind,
          'category': category,
          'amount': amount.toStringAsFixed(2),
          if (entryDate != null && entryDate.isNotEmpty) 'entry_date': entryDate,
          if (description != null && description.isNotEmpty) 'description': description,
          if (contactId != null && contactId.isNotEmpty) 'contact_id': contactId,
        }),
      ),
    );
    if (resp.statusCode == 201 || resp.statusCode == 200) {
      return CollectorCashbookEntryModel.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
    }
    throw EcosystemException(_extractError(resp, 'Failed to record cashbook entry.'), statusCode: resp.statusCode);
  }

  Future<List<CollectorTransactionHistoryItemModel>> fetchTransactionHistory({
    String? startDate,
    String? endDate,
    String? material,
    String? contactId,
    String? sourceType,
  }) async {
    final params = <String, String>{};
    if (startDate != null && startDate.isNotEmpty) params['start_date'] = startDate;
    if (endDate != null && endDate.isNotEmpty) params['end_date'] = endDate;
    if (material != null && material.isNotEmpty) params['material'] = material;
    if (contactId != null && contactId.isNotEmpty) params['contact_id'] = contactId;
    if (sourceType != null && sourceType.isNotEmpty) params['source_type'] = sourceType;
    final resp = await _authed((h) => _client.get(_uri('/transactions', params), headers: h));
    if (resp.statusCode == 200) {
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list
          .map((e) => CollectorTransactionHistoryItemModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw EcosystemException(_extractError(resp, 'Failed to load transaction history.'), statusCode: resp.statusCode);
  }
}
