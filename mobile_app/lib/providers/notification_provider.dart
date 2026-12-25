import 'package:flutter/foundation.dart';

import '../models/notification_model.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';

/// Shared state holder for persistent user-scoped notifications across dashboards.
///
/// Clears immediately on logout/user switch and deduplicates redundant API polls
/// across widget rebuilds.
class NotificationProvider extends ChangeNotifier {
  NotificationProvider({NotificationService? service})
      : _service = service ?? NotificationService.instance;

  static final NotificationProvider instance = NotificationProvider();

  final NotificationService _service;
  bool _boundToAuth = false;

  void bindToAuthSession() {
    if (_boundToAuth) return;
    _boundToAuth = true;
    AuthService.instance.addSessionListener(_handleAuthSessionChanged);
    _handleAuthSessionChanged();
  }

  void _handleAuthSessionChanged() {
    final user = AuthService.instance.currentUser;
    syncForUser(user != null && user.isAuthenticated ? user.id : null);
  }

  static const int _pageSize = 20;

  String? _activeUserId;
  List<UserNotificationModel> _items = const [];
  int _unreadCount = 0;
  int _total = 0;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  bool _unreadOnly = false;
  String? _categoryFilter;

  String? get activeUserId => _activeUserId;
  List<UserNotificationModel> get items => _items;
  int get unreadCount => _unreadCount;
  int get total => _total;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  String? get error => _error;
  bool get unreadOnly => _unreadOnly;
  String? get categoryFilter => _categoryFilter;
  bool get hasMore => _items.length < _total;

  /// Clears state immediately on logout or loads once for a newly signed-in user.
  Future<void> syncForUser(String? userId) async {
    if (userId == null || userId.isEmpty) {
      if (_activeUserId != null ||
          _items.isNotEmpty ||
          _unreadCount != 0 ||
          _error != null) {
        clearSession();
      }
      return;
    }
    if (_activeUserId == userId) {
      return;
    }
    _activeUserId = userId;
    _items = const [];
    _unreadCount = 0;
    _total = 0;
    _error = null;
    notifyListeners();
    await refresh(silent: true);
  }

  void clearSession() {
    _activeUserId = null;
    _items = const [];
    _unreadCount = 0;
    _total = 0;
    _isLoading = false;
    _isLoadingMore = false;
    _error = null;
    _unreadOnly = false;
    _categoryFilter = null;
    notifyListeners();
  }

  Future<void> refreshUnreadCount() async {
    if (_activeUserId == null) return;
    try {
      final count = await _service.fetchUnreadCount();
      _unreadCount = count;
      notifyListeners();
    } catch (_) {
      // Keep existing count if lightweight badge refresh fails.
    }
  }

  Future<void> setFilters({bool? unreadOnly, String? category}) async {
    _unreadOnly = unreadOnly ?? _unreadOnly;
    _categoryFilter = category;
    await refresh();
  }

  Future<void> refresh({bool silent = false}) async {
    if (_activeUserId == null || _isLoading) return;
    final requestUserId = _activeUserId;
    _isLoading = true;
    if (!silent) {
      _error = null;
    }
    notifyListeners();

    try {
      final page = await _service.fetchNotifications(
        unreadOnly: _unreadOnly,
        category: _categoryFilter,
        limit: _pageSize,
        offset: 0,
      );
      if (_activeUserId != requestUserId) return;
      _items = page.items;
      _unreadCount = page.unreadCount;
      _total = page.total;
      _error = null;
    } on NotificationApiException catch (e) {
      if (_activeUserId != requestUserId) return;
      _error = e.message;
    } finally {
      if (_activeUserId == requestUserId) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (_activeUserId == null || _isLoadingMore || _isLoading || !hasMore) {
      return;
    }
    final requestUserId = _activeUserId;
    _isLoadingMore = true;
    notifyListeners();

    try {
      final page = await _service.fetchNotifications(
        unreadOnly: _unreadOnly,
        category: _categoryFilter,
        limit: _pageSize,
        offset: _items.length,
      );
      if (_activeUserId != requestUserId) return;
      final existingIds = _items.map((e) => e.id).toSet();
      final merged = [
        ..._items,
        ...page.items.where((e) => !existingIds.contains(e.id)),
      ];
      _items = merged;
      _unreadCount = page.unreadCount;
      _total = page.total;
      _error = null;
    } on NotificationApiException catch (e) {
      if (_activeUserId != requestUserId) return;
      _error = e.message;
    } finally {
      if (_activeUserId == requestUserId) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<bool> markRead(String notificationId) async {
    final targetIndex = _items.indexWhere((e) => e.id == notificationId);
    final wasUnread = targetIndex >= 0 && !_items[targetIndex].isRead;
    try {
      final updated = await _service.markAsRead(notificationId);
      if (targetIndex >= 0) {
        final copy = [..._items];
        copy[targetIndex] = updated;
        _items = copy;
      }
      if (wasUnread && _unreadCount > 0) {
        _unreadCount -= 1;
      }
      notifyListeners();
      await refreshUnreadCount();
      return true;
    } on NotificationApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> markAllRead() async {
    try {
      final res = await _service.markAllAsRead();
      final now = DateTime.now().toUtc();
      _items = _items
          .map(
            (e) => e.isRead ? e : e.copyWith(isRead: true, readAt: e.readAt ?? now),
          )
          .toList();
      _unreadCount = res.unreadCount;
      _error = null;
      notifyListeners();
      return true;
    } on NotificationApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }
}
