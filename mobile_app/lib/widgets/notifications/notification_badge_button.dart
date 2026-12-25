import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/notification_model.dart';
import '../../providers/notification_provider.dart';
import 'notification_centre_sheet.dart';

/// Persistent unread-badge bell button shared across all four KabadiSetu dashboards.
class NotificationBadgeButton extends StatelessWidget {
  final NotificationProvider? provider;
  final int extraBadgeCount;
  final String tooltip;
  final VoidCallback? onOpenOfflineVoice;
  final Future<void> Function(UserNotificationModel item)? onNotificationOpened;
  final bool outlined;

  const NotificationBadgeButton({
    super.key,
    this.provider,
    this.extraBadgeCount = 0,
    this.tooltip = 'Notifications',
    this.onOpenOfflineVoice,
    this.onNotificationOpened,
    this.outlined = true,
  });

  @override
  Widget build(BuildContext context) {
    final targetProvider = provider ?? NotificationProvider.instance;
    return ListenableBuilder(
      listenable: targetProvider,
      builder: (context, _) {
        final totalCount = targetProvider.unreadCount + extraBadgeCount;
        final badgeText = totalCount > 99 ? '99+' : '$totalCount';
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (outlined)
              IconButton.outlined(
                tooltip: tooltip,
                onPressed: () => NotificationCentreSheet.show(
                  context,
                  provider: targetProvider,
                  pendingOfflineVoiceOpsCount: extraBadgeCount,
                  onOpenOfflineVoice: onOpenOfflineVoice,
                  onNotificationOpened: onNotificationOpened,
                ),
                icon: const Icon(Icons.notifications_outlined),
              )
            else
              IconButton(
                tooltip: tooltip,
                onPressed: () => NotificationCentreSheet.show(
                  context,
                  provider: targetProvider,
                  pendingOfflineVoiceOpsCount: extraBadgeCount,
                  onOpenOfflineVoice: onOpenOfflineVoice,
                  onNotificationOpened: onNotificationOpened,
                ),
                icon: const Icon(Icons.notifications_outlined),
                color: AppColors.textPrimary,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.borderLight),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            if (totalCount > 0)
              Positioned(
                top: -2,
                right: -2,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.error,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: AppTypography.of(context).statusChip,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
