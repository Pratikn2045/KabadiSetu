// Models for Collective Scrap Pooling & Smart Matching (Phase 2).

double _parseDecimalDouble(dynamic value, [double fallback = 0.0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString()) ?? fallback;
}

class CollectorGroupMemberModel {
  final String id;
  final String groupId;
  final String userId;
  final String collectorName;
  final String? collectorCity;
  final String? collectorArea;
  final String memberRole;
  final String status;
  final String? invitedByUserId;
  final DateTime? joinedAt;
  final DateTime? leftAt;
  final DateTime? createdAt;

  const CollectorGroupMemberModel({
    required this.id,
    required this.groupId,
    required this.userId,
    required this.collectorName,
    this.collectorCity,
    this.collectorArea,
    required this.memberRole,
    required this.status,
    this.invitedByUserId,
    this.joinedAt,
    this.leftAt,
    this.createdAt,
  });

  factory CollectorGroupMemberModel.fromJson(Map<String, dynamic> json) {
    return CollectorGroupMemberModel(
      id: (json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      collectorName: (json['collector_name'] ?? 'Collector').toString(),
      collectorCity: json['collector_city'] as String?,
      collectorArea: json['collector_area'] as String?,
      memberRole: (json['member_role'] ?? 'member').toString(),
      status: (json['status'] ?? 'active').toString(),
      invitedByUserId: json['invited_by_user_id'] as String?,
      joinedAt: DateTime.tryParse((json['joined_at'] ?? '').toString()),
      leftAt: DateTime.tryParse((json['left_at'] ?? '').toString()),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class CollectorGroupModel {
  final String id;
  final String name;
  final String? description;
  final String leaderUserId;
  final String leaderName;
  final String? city;
  final String? area;
  final String? primaryMaterial;
  final bool isActive;
  final int activeMemberCount;
  final int activePoolCount;
  final String? myMembershipStatus;
  final String? myMemberRole;
  final List<CollectorGroupMemberModel> members;

  const CollectorGroupModel({
    required this.id,
    required this.name,
    this.description,
    required this.leaderUserId,
    required this.leaderName,
    this.city,
    this.area,
    this.primaryMaterial,
    this.isActive = true,
    this.activeMemberCount = 0,
    this.activePoolCount = 0,
    this.myMembershipStatus,
    this.myMemberRole,
    this.members = const [],
  });

  factory CollectorGroupModel.fromJson(Map<String, dynamic> json) {
    final rawMembers = json['members'] as List<dynamic>? ?? const [];
    return CollectorGroupModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: json['description'] as String?,
      leaderUserId: (json['leader_user_id'] ?? '').toString(),
      leaderName: (json['leader_name'] ?? 'Collector').toString(),
      city: json['city'] as String?,
      area: json['area'] as String?,
      primaryMaterial: json['primary_material'] as String?,
      isActive: (json['is_active'] as bool?) ?? true,
      activeMemberCount: (json['active_member_count'] as num?)?.toInt() ?? 0,
      activePoolCount: (json['active_pool_count'] as num?)?.toInt() ?? 0,
      myMembershipStatus: json['my_membership_status'] as String?,
      myMemberRole: json['my_member_role'] as String?,
      members: rawMembers
          .map((e) => CollectorGroupMemberModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class PoolContributionModel {
  final String id;
  final String poolId;
  final String collectorUserId;
  final String collectorName;
  final String? inventoryItemId;
  final String materialCategory;
  final String? materialGrade;
  final String quality;
  final double quantity;
  final String unit;
  final String sourceType;
  final String? location;
  final String contributionDate;
  final bool consentConfirmed;
  final String status;
  final bool memberApprovedForCommit;
  final DateTime? approvedAt;
  final String? notes;

  const PoolContributionModel({
    required this.id,
    required this.poolId,
    required this.collectorUserId,
    required this.collectorName,
    this.inventoryItemId,
    required this.materialCategory,
    this.materialGrade,
    required this.quality,
    required this.quantity,
    required this.unit,
    required this.sourceType,
    this.location,
    required this.contributionDate,
    this.consentConfirmed = true,
    required this.status,
    this.memberApprovedForCommit = false,
    this.approvedAt,
    this.notes,
  });

  factory PoolContributionModel.fromJson(Map<String, dynamic> json) {
    return PoolContributionModel(
      id: (json['id'] ?? '').toString(),
      poolId: (json['pool_id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      collectorName: (json['collector_name'] ?? 'Collector').toString(),
      inventoryItemId: json['inventory_item_id'] as String?,
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade'] as String?,
      quality: (json['quality'] ?? 'clean').toString(),
      quantity: _parseDecimalDouble(json['quantity']),
      unit: (json['unit'] ?? 'kg').toString(),
      sourceType: (json['source_type'] ?? 'inventory_lot').toString(),
      location: json['location'] as String?,
      contributionDate: (json['contribution_date'] ?? '').toString(),
      consentConfirmed: (json['consent_confirmed'] as bool?) ?? false,
      status: (json['status'] ?? 'proposed').toString(),
      memberApprovedForCommit:
          (json['member_approved_for_commit'] as bool?) ?? false,
      approvedAt: json['approved_at'] != null
          ? DateTime.tryParse(json['approved_at'].toString())
          : null,
      notes: json['notes'] as String?,
    );
  }
}

class PoolContributorSummaryModel {
  final String collectorUserId;
  final String collectorName;
  final double proposedQuantity;
  final double availableQuantity;
  final double reservedQuantity;
  final double withdrawnQuantity;
  final double completedQuantity;
  final double activeQuantity;
  final double committedQuantity;
  final double sharePercentage;
  final bool allActiveApprovedForCommit;
  final DateTime? latestApprovedAt;

  const PoolContributorSummaryModel({
    required this.collectorUserId,
    required this.collectorName,
    this.proposedQuantity = 0,
    this.availableQuantity = 0,
    this.reservedQuantity = 0,
    this.withdrawnQuantity = 0,
    this.completedQuantity = 0,
    this.activeQuantity = 0,
    this.committedQuantity = 0,
    this.sharePercentage = 0,
    this.allActiveApprovedForCommit = false,
    this.latestApprovedAt,
  });

  factory PoolContributorSummaryModel.fromJson(Map<String, dynamic> json) {
    final activeQty = _parseDecimalDouble(json['active_quantity']);
    final completedQty = _parseDecimalDouble(json['completed_quantity']);
    final committedQty = json['committed_quantity'] != null
        ? _parseDecimalDouble(json['committed_quantity'])
        : (activeQty + completedQty);
    return PoolContributorSummaryModel(
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      collectorName: (json['collector_name'] ?? 'Collector').toString(),
      proposedQuantity: _parseDecimalDouble(json['proposed_quantity']),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      reservedQuantity: _parseDecimalDouble(json['reserved_quantity']),
      withdrawnQuantity: _parseDecimalDouble(json['withdrawn_quantity']),
      completedQuantity: completedQty,
      activeQuantity: activeQty,
      committedQuantity: committedQty,
      sharePercentage: _parseDecimalDouble(json['share_percentage']),
      allActiveApprovedForCommit:
          (json['all_active_approved_for_commit'] as bool?) ?? false,
      latestApprovedAt: json['latest_approved_at'] != null
          ? DateTime.tryParse(json['latest_approved_at'].toString())
          : null,
    );
  }
}

class PoolMaterialSummaryModel {
  final String materialCategory;
  final String? materialGrade;
  final String unit;
  final double proposedQuantity;
  final double availableQuantity;
  final double reservedQuantity;
  final double withdrawnQuantity;
  final double completedQuantity;
  final double totalActiveQuantity;

  const PoolMaterialSummaryModel({
    required this.materialCategory,
    this.materialGrade,
    required this.unit,
    this.proposedQuantity = 0,
    this.availableQuantity = 0,
    this.reservedQuantity = 0,
    this.withdrawnQuantity = 0,
    this.completedQuantity = 0,
    this.totalActiveQuantity = 0,
  });

  factory PoolMaterialSummaryModel.fromJson(Map<String, dynamic> json) {
    return PoolMaterialSummaryModel(
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade'] as String?,
      unit: (json['unit'] ?? 'kg').toString(),
      proposedQuantity: _parseDecimalDouble(json['proposed_quantity']),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      reservedQuantity: _parseDecimalDouble(json['reserved_quantity']),
      withdrawnQuantity: _parseDecimalDouble(json['withdrawn_quantity']),
      completedQuantity: _parseDecimalDouble(json['completed_quantity']),
      totalActiveQuantity: _parseDecimalDouble(json['total_active_quantity']),
    );
  }
}

class PoolInventoryBreakdownModel {
  final String poolId;
  final double targetQuantity;
  final double minThresholdQuantity;
  final double proposedQuantity;
  final double availableQuantity;
  final double reservedQuantity;
  final double withdrawnQuantity;
  final double completedQuantity;
  final double totalCommittedQuantity;
  final double remainingToTarget;
  final bool thresholdMet;
  final bool allContributorsApprovedForCommit;
  final List<PoolMaterialSummaryModel> materialBreakdown;
  final List<PoolContributorSummaryModel> contributorAttribution;

  const PoolInventoryBreakdownModel({
    required this.poolId,
    this.targetQuantity = 0,
    this.minThresholdQuantity = 0,
    this.proposedQuantity = 0,
    this.availableQuantity = 0,
    this.reservedQuantity = 0,
    this.withdrawnQuantity = 0,
    this.completedQuantity = 0,
    this.totalCommittedQuantity = 0,
    this.remainingToTarget = 0,
    this.thresholdMet = false,
    this.allContributorsApprovedForCommit = false,
    this.materialBreakdown = const [],
    this.contributorAttribution = const [],
  });

  factory PoolInventoryBreakdownModel.fromJson(Map<String, dynamic> json) {
    final mats = json['material_breakdown'] as List<dynamic>? ?? const [];
    final contribs = json['contributor_attribution'] as List<dynamic>? ?? const [];
    return PoolInventoryBreakdownModel(
      poolId: (json['pool_id'] ?? '').toString(),
      targetQuantity: _parseDecimalDouble(json['target_quantity']),
      minThresholdQuantity: _parseDecimalDouble(json['min_threshold_quantity']),
      proposedQuantity: _parseDecimalDouble(json['proposed_quantity']),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      reservedQuantity: _parseDecimalDouble(json['reserved_quantity']),
      withdrawnQuantity: _parseDecimalDouble(json['withdrawn_quantity']),
      completedQuantity: _parseDecimalDouble(json['completed_quantity']),
      totalCommittedQuantity: _parseDecimalDouble(json['total_committed_quantity']),
      remainingToTarget: _parseDecimalDouble(json['remaining_to_target']),
      thresholdMet: (json['threshold_met'] as bool?) ?? false,
      allContributorsApprovedForCommit:
          (json['all_contributors_approved_for_commit'] as bool?) ?? false,
      materialBreakdown: mats
          .map((e) => PoolMaterialSummaryModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      contributorAttribution: contribs
          .map((e) => PoolContributorSummaryModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class PoolLifecycleEventModel {
  final String id;
  final String poolId;
  final String? actorName;
  final String eventType;
  final String? fromStatus;
  final String? toStatus;
  final String? notes;
  final DateTime? createdAt;

  const PoolLifecycleEventModel({
    required this.id,
    required this.poolId,
    this.actorName,
    required this.eventType,
    this.fromStatus,
    this.toStatus,
    this.notes,
    this.createdAt,
  });

  factory PoolLifecycleEventModel.fromJson(Map<String, dynamic> json) {
    return PoolLifecycleEventModel(
      id: (json['id'] ?? '').toString(),
      poolId: (json['pool_id'] ?? '').toString(),
      actorName: json['actor_name'] as String?,
      eventType: (json['event_type'] ?? '').toString(),
      fromStatus: json['from_status'] as String?,
      toStatus: json['to_status'] as String?,
      notes: json['notes'] as String?,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
    );
  }
}

class ScrapPoolModel {
  final String id;
  final String groupId;
  final String groupName;
  final String createdByUserId;
  final String createdByName;
  final String title;
  final String materialCategory;
  final String? materialGrade;
  final String acceptedQuality;
  final String unit;
  final double targetQuantity;
  final double minThresholdQuantity;
  final String? city;
  final String? area;
  final String status;
  final String? notes;
  final String? completedReference;
  final double proposedQuantity;
  final double availableQuantity;
  final double reservedQuantity;
  final double withdrawnQuantity;
  final double completedQuantity;
  final double totalCommittedQuantity;
  final int contributorCount;
  final bool thresholdMet;
  final bool allContributorsApprovedForCommit;
  final PoolInventoryBreakdownModel? inventoryBreakdown;
  final List<PoolContributionModel> contributions;
  final List<PoolLifecycleEventModel> lifecycleEvents;

  const ScrapPoolModel({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.createdByUserId,
    required this.createdByName,
    required this.title,
    required this.materialCategory,
    this.materialGrade,
    required this.acceptedQuality,
    required this.unit,
    required this.targetQuantity,
    required this.minThresholdQuantity,
    this.city,
    this.area,
    required this.status,
    this.notes,
    this.completedReference,
    this.proposedQuantity = 0,
    this.availableQuantity = 0,
    this.reservedQuantity = 0,
    this.withdrawnQuantity = 0,
    this.completedQuantity = 0,
    this.totalCommittedQuantity = 0,
    this.contributorCount = 0,
    this.thresholdMet = false,
    this.allContributorsApprovedForCommit = false,
    this.inventoryBreakdown,
    this.contributions = const [],
    this.lifecycleEvents = const [],
  });

  factory ScrapPoolModel.fromJson(Map<String, dynamic> json) {
    final rawContribs = json['contributions'] as List<dynamic>? ?? const [];
    final rawEvents = json['lifecycle_events'] as List<dynamic>? ?? const [];
    final rawBreakdown = json['inventory_breakdown'] as Map<String, dynamic>?;
    return ScrapPoolModel(
      id: (json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      groupName: (json['group_name'] ?? 'Collector Group').toString(),
      createdByUserId: (json['created_by_user_id'] ?? '').toString(),
      createdByName: (json['created_by_name'] ?? 'Collector').toString(),
      title: (json['title'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade'] as String?,
      acceptedQuality: (json['accepted_quality'] ?? 'any').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      targetQuantity: _parseDecimalDouble(json['target_quantity']),
      minThresholdQuantity: _parseDecimalDouble(json['min_threshold_quantity']),
      city: json['city'] as String?,
      area: json['area'] as String?,
      status: (json['status'] ?? 'draft').toString(),
      notes: json['notes'] as String?,
      completedReference: json['completed_reference'] as String?,
      proposedQuantity: _parseDecimalDouble(json['proposed_quantity']),
      availableQuantity: _parseDecimalDouble(json['available_quantity']),
      reservedQuantity: _parseDecimalDouble(json['reserved_quantity']),
      withdrawnQuantity: _parseDecimalDouble(json['withdrawn_quantity']),
      completedQuantity: _parseDecimalDouble(json['completed_quantity']),
      totalCommittedQuantity:
          _parseDecimalDouble(json['total_committed_quantity']),
      contributorCount: (json['contributor_count'] as num?)?.toInt() ?? 0,
      thresholdMet: (json['threshold_met'] as bool?) ?? false,
      allContributorsApprovedForCommit:
          (json['all_contributors_approved_for_commit'] as bool?) ?? false,
      inventoryBreakdown: rawBreakdown == null
          ? null
          : PoolInventoryBreakdownModel.fromJson(rawBreakdown),
      contributions: rawContribs
          .map((e) => PoolContributionModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      lifecycleEvents: rawEvents
          .map((e) => PoolLifecycleEventModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class PoolCandidateCollectorModel {
  final String collectorUserId;
  final String collectorName;
  final String? city;
  final String? area;
  final String participationStatus;
  final double compatibleAvailableQuantity;
  final String unit;
  final int compatibleLotCount;
  final double? distanceKm;
  final double suitabilityScore;
  final List<String> matchReasons;

  const PoolCandidateCollectorModel({
    required this.collectorUserId,
    required this.collectorName,
    this.city,
    this.area,
    required this.participationStatus,
    this.compatibleAvailableQuantity = 0,
    required this.unit,
    this.compatibleLotCount = 0,
    this.distanceKm,
    this.suitabilityScore = 0,
    this.matchReasons = const [],
  });

  factory PoolCandidateCollectorModel.fromJson(Map<String, dynamic> json) {
    return PoolCandidateCollectorModel(
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      collectorName: (json['collector_name'] ?? 'Collector').toString(),
      city: json['city'] as String?,
      area: json['area'] as String?,
      participationStatus:
          (json['participation_status'] ?? 'recommended_candidate').toString(),
      compatibleAvailableQuantity:
          _parseDecimalDouble(json['compatible_available_quantity']),
      unit: (json['unit'] ?? 'kg').toString(),
      compatibleLotCount: (json['compatible_lot_count'] as num?)?.toInt() ?? 0,
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      suitabilityScore: _parseDecimalDouble(json['suitability_score']),
      matchReasons: (json['match_reasons'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class PoolCollectorMatchResponseModel {
  final String poolId;
  final String materialCategory;
  final String? materialGrade;
  final String unit;
  final double remainingToTarget;
  final bool geolocationAvailable;
  final String distanceNote;
  final List<PoolCandidateCollectorModel> recommendations;

  const PoolCollectorMatchResponseModel({
    required this.poolId,
    required this.materialCategory,
    this.materialGrade,
    required this.unit,
    this.remainingToTarget = 0,
    this.geolocationAvailable = false,
    required this.distanceNote,
    this.recommendations = const [],
  });

  factory PoolCollectorMatchResponseModel.fromJson(Map<String, dynamic> json) {
    final recs = json['recommendations'] as List<dynamic>? ?? const [];
    return PoolCollectorMatchResponseModel(
      poolId: (json['pool_id'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade'] as String?,
      unit: (json['unit'] ?? 'kg').toString(),
      remainingToTarget: _parseDecimalDouble(json['remaining_to_target']),
      geolocationAvailable: (json['geolocation_available'] as bool?) ?? false,
      distanceNote: (json['distance_note'] ?? '').toString(),
      recommendations: recs
          .map((e) => PoolCandidateCollectorModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class RecommendedPoolModel {
  final String poolId;
  final String groupId;
  final String groupName;
  final String title;
  final String materialCategory;
  final String? materialGrade;
  final String acceptedQuality;
  final String unit;
  final String status;
  final String? city;
  final String? area;
  final double targetQuantity;
  final double remainingToTarget;
  final double myCompatibleAvailableQuantity;
  final double? distanceKm;
  final String participationStatus;
  final double suitabilityScore;
  final List<String> matchReasons;

  const RecommendedPoolModel({
    required this.poolId,
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.materialCategory,
    this.materialGrade,
    required this.acceptedQuality,
    required this.unit,
    required this.status,
    this.city,
    this.area,
    this.targetQuantity = 0,
    this.remainingToTarget = 0,
    this.myCompatibleAvailableQuantity = 0,
    this.distanceKm,
    required this.participationStatus,
    this.suitabilityScore = 0,
    this.matchReasons = const [],
  });

  factory RecommendedPoolModel.fromJson(Map<String, dynamic> json) {
    return RecommendedPoolModel(
      poolId: (json['pool_id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      groupName: (json['group_name'] ?? 'Collector Group').toString(),
      title: (json['title'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade'] as String?,
      acceptedQuality: (json['accepted_quality'] ?? 'any').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      status: (json['status'] ?? 'open').toString(),
      city: json['city'] as String?,
      area: json['area'] as String?,
      targetQuantity: _parseDecimalDouble(json['target_quantity']),
      remainingToTarget: _parseDecimalDouble(json['remaining_to_target']),
      myCompatibleAvailableQuantity:
          _parseDecimalDouble(json['my_compatible_available_quantity']),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      participationStatus:
          (json['participation_status'] ?? 'recommended_candidate').toString(),
      suitabilityScore: _parseDecimalDouble(json['suitability_score']),
      matchReasons: (json['match_reasons'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class CollectorPoolMatchResponseModel {
  final String collectorUserId;
  final bool geolocationAvailable;
  final String distanceNote;
  final List<RecommendedPoolModel> recommendations;

  const CollectorPoolMatchResponseModel({
    required this.collectorUserId,
    this.geolocationAvailable = false,
    required this.distanceNote,
    this.recommendations = const [],
  });

  factory CollectorPoolMatchResponseModel.fromJson(Map<String, dynamic> json) {
    final recs = json['recommendations'] as List<dynamic>? ?? const [];
    return CollectorPoolMatchResponseModel(
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      geolocationAvailable: (json['geolocation_available'] as bool?) ?? false,
      distanceNote: (json['distance_note'] ?? '').toString(),
      recommendations: recs
          .map((e) => RecommendedPoolModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
