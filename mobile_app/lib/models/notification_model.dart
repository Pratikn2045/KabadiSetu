/// Persistent role-aware notification models synchronized with /api/v1/notifications.
class UserNotificationModel {
  final String id;
  final String userId;
  final String eventType;
  final String title;
  final String body;
  final String category;
  final String? resourceType;
  final String? resourceId;
  final String priority;
  final bool isRead;
  final DateTime? readAt;
  final DateTime? createdAt;

  const UserNotificationModel({
    required this.id,
    required this.userId,
    required this.eventType,
    required this.title,
    required this.body,
    required this.category,
    this.resourceType,
    this.resourceId,
    this.priority = 'normal',
    this.isRead = false,
    this.readAt,
    this.createdAt,
  });

  UserNotificationModel copyWith({
    bool? isRead,
    DateTime? readAt,
  }) {
    return UserNotificationModel(
      id: id,
      userId: userId,
      eventType: eventType,
      title: title,
      body: body,
      category: category,
      resourceType: resourceType,
      resourceId: resourceId,
      priority: priority,
      isRead: isRead ?? this.isRead,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt,
    );
  }

  factory UserNotificationModel.fromJson(Map<String, dynamic> json) {
    return UserNotificationModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      eventType: (json['event_type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      body: (json['body'] ?? '').toString(),
      category: (json['category'] ?? 'system').toString(),
      resourceType: json['resource_type'] as String?,
      resourceId: json['resource_id'] as String?,
      priority: (json['priority'] ?? 'normal').toString(),
      isRead: (json['is_read'] as bool?) ?? false,
      readAt: json['read_at'] != null
          ? DateTime.tryParse(json['read_at'].toString())
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

class NotificationListResponseModel {
  final List<UserNotificationModel> items;
  final int unreadCount;
  final int total;

  const NotificationListResponseModel({
    this.items = const [],
    this.unreadCount = 0,
    this.total = 0,
  });

  factory NotificationListResponseModel.fromJson(Map<String, dynamic> json) {
    final raw = json['items'] as List<dynamic>? ?? const [];
    return NotificationListResponseModel(
      items: raw
          .map((e) => UserNotificationModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
    );
  }
}

class MarkAllReadResponseModel {
  final int markedCount;
  final int unreadCount;

  const MarkAllReadResponseModel({
    this.markedCount = 0,
    this.unreadCount = 0,
  });

  factory MarkAllReadResponseModel.fromJson(Map<String, dynamic> json) {
    return MarkAllReadResponseModel(
      markedCount: (json['marked_count'] as num?)?.toInt() ?? 0,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
    );
  }
}
