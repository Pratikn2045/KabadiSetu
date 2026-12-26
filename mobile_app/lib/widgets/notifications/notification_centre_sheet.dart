import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/utils/page_transitions.dart';
import '../../models/notification_model.dart';
import '../../models/user_model.dart';
import '../../providers/notification_provider.dart';
import '../../screens/admin/admin_dashboard_screen.dart';
import '../../screens/auctions/auctions_screen.dart';
import '../../screens/collector_business/collector_business_screen.dart';
import '../../screens/collector_routes/collector_route_screen.dart';
import '../../screens/disputes/dispute_centre_screen.dart';
import '../../screens/kabadi_ai/kabadi_ai_screen.dart';
import '../../screens/listings/waste_listings_screen.dart';
import '../../screens/pickups/pickups_screen.dart';
import '../../screens/recyclers/recyclers_screen.dart';
import '../../services/auth_service.dart';
import '../../widgets/payments/receipt_viewer_sheet.dart';
import '../responsive_layout.dart';

/// Routes safely from a persistent notification using actual resource_type/event_type.
class NotificationNavigator {
  NotificationNavigator._();

  static Widget? resolveDestination(
    UserNotificationModel item, {
    UserRole? currentRole,
  }) {
    final resType = (item.resourceType ?? '').trim().toLowerCase();
    final eventType = item.eventType.trim().toLowerCase();

    if (resType == 'dispute_case' || eventType.startsWith('dispute.')) {
      return const DisputeCentreScreen();
    }
    if (resType == 'payment_gateway_order' || eventType.startsWith('payment.')) {
      return const PickupsScreen();
    }
    if (resType == 'digital_receipt' || eventType.startsWith('receipt.')) {
      return const DigitalReceiptsScreen();
    }
    if (resType == 'collector_route' || eventType.startsWith('route.')) {
      if (currentRole == UserRole.kabadiwala) {
        return const CollectorRouteScreen();
      }
      return const PickupsScreen();
    }
    if (resType == 'pickup_request' || eventType.startsWith('pickup.') || eventType.startsWith('trip.')) {
      return const PickupsScreen();
    }
    if (resType == 'pickup_offer' ||
        resType == 'waste_listing' ||
        eventType.startsWith('offer.')) {
      return const WasteListingsScreen();
    }
    if (resType == 'scrap_auction' || eventType.startsWith('auction.')) {
      if (eventType.contains('payout') && currentRole == UserRole.kabadiwala) {
        return const CollectorBusinessScreen();
      }
      return const AuctionsScreen();
    }
    if (resType == 'recycler_profile' || eventType.startsWith('recycler.')) {
      if (currentRole == UserRole.admin) {
        return const AdminDashboardScreen();
      }
      return const RecyclersScreen();
    }
    return null;
  }

  static Future<void> openNotification(
    BuildContext context,
    UserNotificationModel item, {
    NotificationProvider? provider,
  }) async {
    final targetProvider = provider ?? NotificationProvider.instance;
    if (!item.isRead) {
      await targetProvider.markRead(item.id);
    }
    if (!context.mounted) return;
    final dest = resolveDestination(
      item,
      currentRole: AuthService.instance.currentUser?.role,
    );
    if (dest != null) {
      await Navigator.of(context).push(PageTransitions.slideFadeRoute(dest));
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.body),
            const SizedBox(height: 12),
            Text(
              'Category: ${item.category} • Priority: ${item.priority}',
              style: TextStyle(
                fontSize: AppTypography.of(ctx).secondary,
                color: AppColors.textSecondary,
              ),
            ),
            if (item.resourceType != null) ...[
              const SizedBox(height: 4),
              Text(
                'Reference: ${item.resourceType}${item.resourceId != null ? ' (${item.resourceId})' : ''}',
                style: TextStyle(
                  fontSize: AppTypography.of(ctx).statusChip,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

/// Persistent Smart Notification Centre sheet/dialog backed by [NotificationProvider].
class NotificationCentreSheet extends StatefulWidget {
  final NotificationProvider? provider;
  final int pendingOfflineVoiceOpsCount;
  final VoidCallback? onOpenOfflineVoice;
  final Future<void> Function(UserNotificationModel item)? onNotificationOpened;

  const NotificationCentreSheet({
    super.key,
    this.provider,
    this.pendingOfflineVoiceOpsCount = 0,
    this.onOpenOfflineVoice,
    this.onNotificationOpened,
  });

  static Future<void> show(
    BuildContext context, {
    NotificationProvider? provider,
    int pendingOfflineVoiceOpsCount = 0,
    VoidCallback? onOpenOfflineVoice,
    Future<void> Function(UserNotificationModel item)? onNotificationOpened,
  }) {
    final screen = ScreenSize.of(context);
    if (screen == ScreenSize.mobile) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.85,
          child: NotificationCentreSheet(
            provider: provider,
            pendingOfflineVoiceOpsCount: pendingOfflineVoiceOpsCount,
            onOpenOfflineVoice: onOpenOfflineVoice,
            onNotificationOpened: onNotificationOpened,
          ),
        ),
      );
    }

    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
          child: NotificationCentreSheet(
            provider: provider,
            pendingOfflineVoiceOpsCount: pendingOfflineVoiceOpsCount,
            onOpenOfflineVoice: onOpenOfflineVoice,
            onNotificationOpened: onNotificationOpened,
          ),
        ),
      ),
    );
  }

  @override
  State<NotificationCentreSheet> createState() =>
      _NotificationCentreSheetState();
}

class _NotificationCentreSheetState extends State<NotificationCentreSheet> {
  static const List<MapEntry<String?, String>> _categoryChips = [
    MapEntry(null, 'All'),
    MapEntry('pickup', 'Pickups'),
    MapEntry('offer', 'Offers'),
    MapEntry('auction', 'Auctions'),
    MapEntry('verification', 'Verification'),
  ];

  NotificationProvider get _provider =>
      widget.provider ?? NotificationProvider.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _provider.activeUserId != null) {
        _provider.refresh(silent: _provider.items.isNotEmpty);
      }
    });
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} $hh:$mm';
  }

  Color _priorityColor(String priority) {
    switch (priority.toLowerCase()) {
      case 'high':
        return AppColors.error;
      case 'low':
        return AppColors.textSecondary;
      default:
        return AppColors.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final typography = AppTypography.of(context);
    return ListenableBuilder(
      listenable: _provider,
      builder: (context, _) {
        final isSignedIn = _provider.activeUserId != null;
        return Material(
          color: AppColors.background,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_outlined,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Notifications',
                            style: TextStyle(
                              fontSize: typography.sectionHeading,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Chip(
                            label: Text('${_provider.unreadCount} unread'),
                            backgroundColor: _provider.unreadCount > 0
                                ? AppColors.warningContainer
                                : AppColors.surfaceVariant,
                            labelStyle: TextStyle(
                              fontSize: typography.statusChip,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isSignedIn && _provider.unreadCount > 0)
                      TextButton(
                        onPressed: () => _provider.markAllRead(),
                        child: const Text('Mark all read'),
                      ),
                    if (isSignedIn)
                      IconButton(
                        tooltip: 'Refresh notifications',
                        onPressed: _provider.isLoading
                            ? null
                            : () => _provider.refresh(),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                      ),
                    IconButton(
                      tooltip: 'Close notifications',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              if (isSignedIn)
                SizedBox(
                  height: 46,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: const Text('Unread'),
                          selected: _provider.unreadOnly,
                          onSelected: (v) => _provider.setFilters(
                            unreadOnly: v,
                            category: _provider.categoryFilter,
                          ),
                        ),
                      ),
                      ..._categoryChips.map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(entry.value),
                            selected: _provider.categoryFilter == entry.key,
                            onSelected: (_) => _provider.setFilters(
                              unreadOnly: _provider.unreadOnly,
                              category: entry.key,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1),
              if (widget.pendingOfflineVoiceOpsCount > 0)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.cloud_upload_outlined,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${widget.pendingOfflineVoiceOpsCount} offline voice record(s) queued for sync.',
                          style: TextStyle(fontSize: typography.secondary),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          if (widget.onOpenOfflineVoice != null) {
                            widget.onOpenOfflineVoice!();
                          } else {
                            Navigator.of(context).push(
                              PageTransitions.slideFadeRoute(
                                const KabadiAIScreen(),
                              ),
                            );
                          }
                        },
                        child: const Text('Open Voice'),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: !isSignedIn
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Sign in to receive persistent offer, pickup, auction, and verification updates.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: typography.body,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : _provider.isLoading && _provider.items.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : _provider.error != null && _provider.items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _provider.error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.error),
                              ),
                              const SizedBox(height: 12),
                              ElevatedButton(
                                style: AdaptiveButtonStyles.inlinePrimary,
                                onPressed: () => _provider.refresh(),
                                child: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _provider.items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'No notifications found for the current filter.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: typography.body,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _provider.refresh(),
                        child: ListView.separated(
                          padding: const EdgeInsets.all(14),
                          itemCount:
                              _provider.items.length +
                              (_provider.hasMore ? 1 : 0),
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            if (index >= _provider.items.length) {
                              return Center(
                                child: OutlinedButton(
                                  style: AdaptiveButtonStyles.inlineOutlined,
                                  onPressed: _provider.isLoadingMore
                                      ? null
                                      : () => _provider.loadMore(),
                                  child: Text(
                                    _provider.isLoadingMore
                                        ? 'Loading more...'
                                        : 'Load more (${_provider.total - _provider.items.length} remaining)',
                                  ),
                                ),
                              );
                            }

                            final n = _provider.items[index];
                            final pColor = _priorityColor(n.priority);
                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () async {
                                if (widget.onNotificationOpened != null) {
                                  await widget.onNotificationOpened!(n);
                                } else {
                                  await NotificationNavigator.openNotification(
                                    context,
                                    n,
                                    provider: _provider,
                                  );
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: n.isRead
                                      ? AppColors.surface
                                      : AppColors.secondaryLight.withValues(
                                          alpha: 0.45,
                                        ),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: n.isRead
                                        ? AppColors.borderLight
                                        : AppColors.primary.withValues(
                                            alpha: 0.45,
                                          ),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: n.isRead
                                                ? Colors.transparent
                                                : pColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            n.title,
                                            style: TextStyle(
                                              fontSize: typography.cardHeading,
                                              fontWeight: n.isRead
                                                  ? FontWeight.w600
                                                  : FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        Chip(
                                          label: Text(n.category.toUpperCase()),
                                          backgroundColor:
                                              AppColors.surfaceVariant,
                                          labelStyle: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      n.body,
                                      style: TextStyle(
                                        fontSize: typography.secondary,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Wrap(
                                            spacing: 8,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Text(
                                                _formatDateTime(n.createdAt),
                                                style: TextStyle(
                                                  fontSize:
                                                      typography.statusChip,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                              if (n.priority == 'high')
                                                const Text(
                                                  'HIGH PRIORITY',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: AppColors.error,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (!n.isRead)
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              minimumSize: Size.zero,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 6,
                                                  ),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            onPressed: () =>
                                                _provider.markRead(n.id),
                                            child: const Text('Mark read'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
