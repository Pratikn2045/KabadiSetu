/// Strongly typed Flutter models for Individual & Collective Scrap Auctions (Phase 3).
class EligibleListingSourceModel {
  final String id;
  final String title;
  final String category;
  final String estimatedWeightKg;
  final String condition;
  final String city;
  final String? area;
  final String? imageUrl;

  const EligibleListingSourceModel({
    required this.id,
    required this.title,
    required this.category,
    required this.estimatedWeightKg,
    required this.condition,
    required this.city,
    this.area,
    this.imageUrl,
  });

  factory EligibleListingSourceModel.fromJson(Map<String, dynamic> json) {
    return EligibleListingSourceModel(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      category: (json['category'] ?? '').toString(),
      estimatedWeightKg: (json['estimated_weight_kg'] ?? '0').toString(),
      condition: (json['condition'] ?? 'clean').toString(),
      city: (json['city'] ?? '').toString(),
      area: json['area']?.toString(),
      imageUrl: json['image_url']?.toString(),
    );
  }
}

class EligibleInventorySourceModel {
  final String id;
  final String materialCategory;
  final String availableQuantity;
  final String unit;
  final String sourceType;
  final String? notes;

  const EligibleInventorySourceModel({
    required this.id,
    required this.materialCategory,
    required this.availableQuantity,
    required this.unit,
    required this.sourceType,
    this.notes,
  });

  factory EligibleInventorySourceModel.fromJson(Map<String, dynamic> json) {
    return EligibleInventorySourceModel(
      id: (json['id'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      availableQuantity: (json['available_quantity'] ?? '0').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      sourceType: (json['source_type'] ?? '').toString(),
      notes: json['notes']?.toString(),
    );
  }
}

class EligiblePoolSourceModel {
  final String id;
  final String groupId;
  final String groupName;
  final String title;
  final String materialCategory;
  final String? materialGrade;
  final String acceptedQuality;
  final String completedQuantity;
  final String unit;
  final String? city;
  final String? area;
  final int contributorCount;
  final bool allContributorsApproved;

  const EligiblePoolSourceModel({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.title,
    required this.materialCategory,
    this.materialGrade,
    required this.acceptedQuality,
    required this.completedQuantity,
    required this.unit,
    this.city,
    this.area,
    required this.contributorCount,
    required this.allContributorsApproved,
  });

  factory EligiblePoolSourceModel.fromJson(Map<String, dynamic> json) {
    return EligiblePoolSourceModel(
      id: (json['id'] ?? '').toString(),
      groupId: (json['group_id'] ?? '').toString(),
      groupName: (json['group_name'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade']?.toString(),
      acceptedQuality: (json['accepted_quality'] ?? 'any').toString(),
      completedQuantity: (json['completed_quantity'] ?? '0').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      city: json['city']?.toString(),
      area: json['area']?.toString(),
      contributorCount: (json['contributor_count'] as num?)?.toInt() ?? 0,
      allContributorsApproved: json['all_contributors_approved'] == true,
    );
  }
}

class AuctionEligibleSourcesModel {
  final List<EligibleListingSourceModel> listings;
  final List<EligibleInventorySourceModel> inventoryItems;
  final List<EligiblePoolSourceModel> completedPools;

  const AuctionEligibleSourcesModel({
    required this.listings,
    required this.inventoryItems,
    required this.completedPools,
  });

  factory AuctionEligibleSourcesModel.fromJson(Map<String, dynamic> json) {
    return AuctionEligibleSourcesModel(
      listings: ((json['listings'] as List?) ?? [])
          .map((e) => EligibleListingSourceModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      inventoryItems: ((json['inventory_items'] as List?) ?? [])
          .map((e) => EligibleInventorySourceModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      completedPools: ((json['completed_pools'] as List?) ?? [])
          .map((e) => EligiblePoolSourceModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class AuctionBidModel {
  final String id;
  final String auctionId;
  final String recyclerUserId;
  final String? recyclerProfileId;
  final String? recyclerName;
  final String? facilityName;
  final String? facilityCity;
  final bool? facilityVerified;
  final bool? doorstepPickup;
  final String bidAmountTotal;
  final String bidRatePerUnit;
  final String? conditionsNote;
  final String? pickupWindow;
  final int revisionNumber;
  final String status;
  final int? rank;
  final bool isTiedTop;
  final bool isTiedWithAnother;
  final String submittedAt;
  final String updatedAt;
  final String? decidedAt;
  final String? decisionNote;

  const AuctionBidModel({
    required this.id,
    required this.auctionId,
    required this.recyclerUserId,
    required this.recyclerProfileId,
    this.recyclerName,
    this.facilityName,
    this.facilityCity,
    this.facilityVerified,
    this.doorstepPickup,
    required this.bidAmountTotal,
    required this.bidRatePerUnit,
    this.conditionsNote,
    this.pickupWindow,
    required this.revisionNumber,
    required this.status,
    this.rank,
    required this.isTiedTop,
    required this.isTiedWithAnother,
    required this.submittedAt,
    required this.updatedAt,
    this.decidedAt,
    this.decisionNote,
  });

  factory AuctionBidModel.fromJson(Map<String, dynamic> json) {
    return AuctionBidModel(
      id: (json['id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      recyclerUserId: (json['recycler_user_id'] ?? '').toString(),
      recyclerProfileId: json['recycler_profile_id']?.toString(),
      recyclerName: json['recycler_name']?.toString(),
      facilityName: json['facility_name']?.toString(),
      facilityCity: json['facility_city']?.toString(),
      facilityVerified: json['facility_verified'] as bool?,
      doorstepPickup: json['doorstep_pickup'] as bool?,
      bidAmountTotal: (json['bid_amount_total'] ?? '0.00').toString(),
      bidRatePerUnit: (json['bid_rate_per_unit'] ?? '0.00').toString(),
      conditionsNote: json['conditions_note']?.toString(),
      pickupWindow: json['pickup_window']?.toString(),
      revisionNumber: (json['revision_number'] as num?)?.toInt() ?? 1,
      status: (json['status'] ?? 'submitted').toString(),
      rank: (json['rank'] as num?)?.toInt(),
      isTiedTop: json['is_tied_top'] == true,
      isTiedWithAnother: json['is_tied_with_another'] == true,
      submittedAt: (json['submitted_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      decidedAt: json['decided_at']?.toString(),
      decisionNote: json['decision_note']?.toString(),
    );
  }
}

class AuctionBidHistoryModel {
  final String id;
  final String bidId;
  final String auctionId;
  final String recyclerUserId;
  final int revisionNumber;
  final String bidAmountTotal;
  final String bidRatePerUnit;
  final String? conditionsNote;
  final String action;
  final String createdAt;

  const AuctionBidHistoryModel({
    required this.id,
    required this.bidId,
    required this.auctionId,
    required this.recyclerUserId,
    required this.revisionNumber,
    required this.bidAmountTotal,
    required this.bidRatePerUnit,
    this.conditionsNote,
    required this.action,
    required this.createdAt,
  });

  factory AuctionBidHistoryModel.fromJson(Map<String, dynamic> json) {
    return AuctionBidHistoryModel(
      id: (json['id'] ?? '').toString(),
      bidId: (json['bid_id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      recyclerUserId: (json['recycler_user_id'] ?? '').toString(),
      revisionNumber: (json['revision_number'] as num?)?.toInt() ?? 1,
      bidAmountTotal: (json['bid_amount_total'] ?? '0.00').toString(),
      bidRatePerUnit: (json['bid_rate_per_unit'] ?? '0.00').toString(),
      conditionsNote: json['conditions_note']?.toString(),
      action: (json['action'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class AuctionSettlementPaymentModel {
  final String id;
  final String awardId;
  final String auctionId;
  final String? recordedByUserId;
  final String? recordedByName;
  final String amount;
  final String paymentChannel;
  final String? referenceCode;
  final bool isVerifiedGateway;
  final String? notes;
  final String paidAt;
  final String createdAt;

  const AuctionSettlementPaymentModel({
    required this.id,
    required this.awardId,
    required this.auctionId,
    this.recordedByUserId,
    this.recordedByName,
    required this.amount,
    required this.paymentChannel,
    this.referenceCode,
    required this.isVerifiedGateway,
    this.notes,
    required this.paidAt,
    required this.createdAt,
  });

  factory AuctionSettlementPaymentModel.fromJson(Map<String, dynamic> json) {
    return AuctionSettlementPaymentModel(
      id: (json['id'] ?? '').toString(),
      awardId: (json['award_id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      recordedByUserId: json['recorded_by_user_id']?.toString(),
      recordedByName: json['recorded_by_name']?.toString(),
      amount: (json['amount'] ?? '0.00').toString(),
      paymentChannel: (json['payment_channel'] ?? '').toString(),
      referenceCode: json['reference_code']?.toString(),
      isVerifiedGateway: json['is_verified_gateway'] == true,
      notes: json['notes']?.toString(),
      paidAt: (json['paid_at'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class AuctionContributorPayoutModel {
  final String id;
  final String awardId;
  final String auctionId;
  final String scrapPoolId;
  final String collectorUserId;
  final String? collectorName;
  final String contributedQuantity;
  final String sharePercentage;
  final String grossAllocatedAmount;
  final String paidAmount;
  final String outstandingAmount;
  final String payoutStatus;
  final String? paymentChannel;
  final String? payoutReference;
  final String? confirmedByUserId;
  final String? paidAt;
  final String createdAt;
  final String updatedAt;

  const AuctionContributorPayoutModel({
    required this.id,
    required this.awardId,
    required this.auctionId,
    required this.scrapPoolId,
    required this.collectorUserId,
    this.collectorName,
    required this.contributedQuantity,
    required this.sharePercentage,
    required this.grossAllocatedAmount,
    required this.paidAmount,
    required this.outstandingAmount,
    required this.payoutStatus,
    this.paymentChannel,
    this.payoutReference,
    this.confirmedByUserId,
    this.paidAt,
    required this.createdAt,
    required this.updatedAt,
  });

  factory AuctionContributorPayoutModel.fromJson(Map<String, dynamic> json) {
    return AuctionContributorPayoutModel(
      id: (json['id'] ?? '').toString(),
      awardId: (json['award_id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      scrapPoolId: (json['scrap_pool_id'] ?? '').toString(),
      collectorUserId: (json['collector_user_id'] ?? '').toString(),
      collectorName: json['collector_name']?.toString(),
      contributedQuantity: (json['contributed_quantity'] ?? '0.000').toString(),
      sharePercentage: (json['share_percentage'] ?? '0.00').toString(),
      grossAllocatedAmount: (json['gross_allocated_amount'] ?? '0.00').toString(),
      paidAmount: (json['paid_amount'] ?? '0.00').toString(),
      outstandingAmount: (json['outstanding_amount'] ?? '0.00').toString(),
      payoutStatus: (json['payout_status'] ?? 'pending_settlement').toString(),
      paymentChannel: json['payment_channel']?.toString(),
      payoutReference: json['payout_reference']?.toString(),
      confirmedByUserId: json['confirmed_by_user_id']?.toString(),
      paidAt: json['paid_at']?.toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
    );
  }
}

class AuctionAwardModel {
  final String id;
  final String auctionId;
  final String winningBidId;
  final String sellerUserId;
  final String? sellerName;
  final String recyclerUserId;
  final String? recyclerName;
  final String? facilityName;
  final String? awardedByUserId;
  final String agreedAmountTotal;
  final String agreedRatePerUnit;
  final String awardedQuantity;
  final String unit;
  final String fulfillmentStatus;
  final String? measuredWeightKg;
  final String paymentStatus;
  final String totalPaidAmount;
  final String outstandingAmount;
  final String? recyclerBatchId;
  final bool ledgerSynced;
  final String? selectionNote;
  final String? disputeNote;
  final String awardedAt;
  final String? receivedAt;
  final String? settledAt;
  final List<AuctionSettlementPaymentModel> payments;
  final List<AuctionContributorPayoutModel> contributorPayouts;

  const AuctionAwardModel({
    required this.id,
    required this.auctionId,
    required this.winningBidId,
    required this.sellerUserId,
    this.sellerName,
    required this.recyclerUserId,
    this.recyclerName,
    this.facilityName,
    this.awardedByUserId,
    required this.agreedAmountTotal,
    required this.agreedRatePerUnit,
    required this.awardedQuantity,
    required this.unit,
    required this.fulfillmentStatus,
    this.measuredWeightKg,
    required this.paymentStatus,
    required this.totalPaidAmount,
    required this.outstandingAmount,
    this.recyclerBatchId,
    required this.ledgerSynced,
    this.selectionNote,
    this.disputeNote,
    required this.awardedAt,
    this.receivedAt,
    this.settledAt,
    required this.payments,
    required this.contributorPayouts,
  });

  factory AuctionAwardModel.fromJson(Map<String, dynamic> json) {
    return AuctionAwardModel(
      id: (json['id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      winningBidId: (json['winning_bid_id'] ?? '').toString(),
      sellerUserId: (json['seller_user_id'] ?? '').toString(),
      sellerName: json['seller_name']?.toString(),
      recyclerUserId: (json['recycler_user_id'] ?? '').toString(),
      recyclerName: json['recycler_name']?.toString(),
      facilityName: json['facility_name']?.toString(),
      awardedByUserId: json['awarded_by_user_id']?.toString(),
      agreedAmountTotal: (json['agreed_amount_total'] ?? '0.00').toString(),
      agreedRatePerUnit: (json['agreed_rate_per_unit'] ?? '0.00').toString(),
      awardedQuantity: (json['awarded_quantity'] ?? '0.000').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      fulfillmentStatus: (json['fulfillment_status'] ?? 'awarded').toString(),
      measuredWeightKg: json['measured_weight_kg']?.toString(),
      paymentStatus: (json['payment_status'] ?? 'unpaid').toString(),
      totalPaidAmount: (json['total_paid_amount'] ?? '0.00').toString(),
      outstandingAmount: (json['outstanding_amount'] ?? '0.00').toString(),
      recyclerBatchId: json['recycler_batch_id']?.toString(),
      ledgerSynced: json['ledger_synced'] == true,
      selectionNote: json['selection_note']?.toString(),
      disputeNote: json['dispute_note']?.toString(),
      awardedAt: (json['awarded_at'] ?? '').toString(),
      receivedAt: json['received_at']?.toString(),
      settledAt: json['settled_at']?.toString(),
      payments: ((json['payments'] as List?) ?? [])
          .map((e) => AuctionSettlementPaymentModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      contributorPayouts: ((json['contributor_payouts'] as List?) ?? [])
          .map((e) => AuctionContributorPayoutModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class AuctionAuditEventModel {
  final String id;
  final String auctionId;
  final String? actorUserId;
  final String? actorName;
  final String eventType;
  final String? fromStatus;
  final String? toStatus;
  final String? notes;
  final String createdAt;

  const AuctionAuditEventModel({
    required this.id,
    required this.auctionId,
    this.actorUserId,
    this.actorName,
    required this.eventType,
    this.fromStatus,
    this.toStatus,
    this.notes,
    required this.createdAt,
  });

  factory AuctionAuditEventModel.fromJson(Map<String, dynamic> json) {
    return AuctionAuditEventModel(
      id: (json['id'] ?? '').toString(),
      auctionId: (json['auction_id'] ?? '').toString(),
      actorUserId: json['actor_user_id']?.toString(),
      actorName: json['actor_name']?.toString(),
      eventType: (json['event_type'] ?? '').toString(),
      fromStatus: json['from_status']?.toString(),
      toStatus: json['to_status']?.toString(),
      notes: json['notes']?.toString(),
      createdAt: (json['created_at'] ?? '').toString(),
    );
  }
}

class ScrapAuctionModel {
  final String id;
  final String auctionCode;
  final String auctionKind;
  final String sellerUserId;
  final String? sellerName;
  final String? sellerRole;
  final String? collectorGroupId;
  final String? groupName;
  final String? scrapPoolId;
  final String? wasteListingId;
  final String? collectorInventoryItemId;
  final String title;
  final String? description;
  final String materialCategory;
  final String? materialGrade;
  final String quality;
  final String quantity;
  final String unit;
  final String reservePriceTotal;
  final String reservePricePerUnit;
  final String? city;
  final String? area;
  final List<String> allowedCities;
  final String? imageUrl;
  final String status;
  final bool allowBidRevision;
  final bool authorizationConfirmed;
  final bool lotLocked;
  final bool sealedBidsHidden;
  final int bidCount;
  final bool hasBids;
  final String startsAt;
  final String closesAt;
  final String? closedAt;
  final String? awardedAt;
  final String? settledAt;
  final String? cancelledAt;
  final String? cancellationReason;
  final String createdAt;
  final String updatedAt;
  final AuctionBidModel? myBid;

  // Detail-only optional fields
  final List<AuctionBidModel> bids;
  final List<AuctionBidHistoryModel> myBidHistory;
  final AuctionAwardModel? award;
  final List<AuctionAuditEventModel> auditEvents;
  final bool hasTopTie;

  const ScrapAuctionModel({
    required this.id,
    required this.auctionCode,
    required this.auctionKind,
    required this.sellerUserId,
    this.sellerName,
    this.sellerRole,
    this.collectorGroupId,
    this.groupName,
    this.scrapPoolId,
    this.wasteListingId,
    this.collectorInventoryItemId,
    required this.title,
    this.description,
    required this.materialCategory,
    this.materialGrade,
    required this.quality,
    required this.quantity,
    required this.unit,
    required this.reservePriceTotal,
    required this.reservePricePerUnit,
    this.city,
    this.area,
    required this.allowedCities,
    this.imageUrl,
    required this.status,
    required this.allowBidRevision,
    required this.authorizationConfirmed,
    required this.lotLocked,
    required this.sealedBidsHidden,
    required this.bidCount,
    required this.hasBids,
    required this.startsAt,
    required this.closesAt,
    this.closedAt,
    this.awardedAt,
    this.settledAt,
    this.cancelledAt,
    this.cancellationReason,
    required this.createdAt,
    required this.updatedAt,
    this.myBid,
    this.bids = const [],
    this.myBidHistory = const [],
    this.award,
    this.auditEvents = const [],
    this.hasTopTie = false,
  });

  bool get isHouseholdOrigin =>
      sellerRole == 'household' ||
      (wasteListingId != null && wasteListingId!.isNotEmpty);

  factory ScrapAuctionModel.fromJson(Map<String, dynamic> json) {
    return ScrapAuctionModel(
      id: (json['id'] ?? '').toString(),
      auctionCode: (json['auction_code'] ?? '').toString(),
      auctionKind: (json['auction_kind'] ?? 'individual').toString(),
      sellerUserId: (json['seller_user_id'] ?? '').toString(),
      sellerName: json['seller_name']?.toString(),
      sellerRole: json['seller_role']?.toString(),
      collectorGroupId: json['collector_group_id']?.toString(),
      groupName: json['group_name']?.toString(),
      scrapPoolId: json['scrap_pool_id']?.toString(),
      wasteListingId: json['waste_listing_id']?.toString(),
      collectorInventoryItemId: json['collector_inventory_item_id']?.toString(),
      title: (json['title'] ?? '').toString(),
      description: json['description']?.toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade']?.toString(),
      quality: (json['quality'] ?? 'clean').toString(),
      quantity: (json['quantity'] ?? '0.000').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      reservePriceTotal: (json['reserve_price_total'] ?? '0.00').toString(),
      reservePricePerUnit: (json['reserve_price_per_unit'] ?? '0.00').toString(),
      city: json['city']?.toString(),
      area: json['area']?.toString(),
      allowedCities: ((json['allowed_cities'] as List?) ?? [])
          .map((e) => e.toString())
          .toList(),
      imageUrl: json['image_url']?.toString(),
      status: (json['status'] ?? 'open').toString(),
      allowBidRevision: json['allow_bid_revision'] != false,
      authorizationConfirmed: json['authorization_confirmed'] != false,
      lotLocked: json['lot_locked'] == true,
      sealedBidsHidden: json['sealed_bids_hidden'] != false,
      bidCount: (json['bid_count'] as num?)?.toInt() ?? 0,
      hasBids: json['has_bids'] == true,
      startsAt: (json['starts_at'] ?? '').toString(),
      closesAt: (json['closes_at'] ?? '').toString(),
      closedAt: json['closed_at']?.toString(),
      awardedAt: json['awarded_at']?.toString(),
      settledAt: json['settled_at']?.toString(),
      cancelledAt: json['cancelled_at']?.toString(),
      cancellationReason: json['cancellation_reason']?.toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      updatedAt: (json['updated_at'] ?? '').toString(),
      myBid: json['my_bid'] is Map<String, dynamic>
          ? AuctionBidModel.fromJson(json['my_bid'] as Map<String, dynamic>)
          : null,
      bids: ((json['bids'] as List?) ?? [])
          .map((e) => AuctionBidModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      myBidHistory: ((json['my_bid_history'] as List?) ?? [])
          .map((e) => AuctionBidHistoryModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      award: json['award'] is Map<String, dynamic>
          ? AuctionAwardModel.fromJson(json['award'] as Map<String, dynamic>)
          : null,
      auditEvents: ((json['audit_events'] as List?) ?? [])
          .map((e) => AuctionAuditEventModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      hasTopTie: json['has_top_tie'] == true,
    );
  }
}

class MyAwardsSummaryModel {
  final List<AuctionAwardModel> sellerAwards;
  final List<AuctionAwardModel> recyclerAwards;
  final List<AuctionContributorPayoutModel> contributorPayouts;

  const MyAwardsSummaryModel({
    required this.sellerAwards,
    required this.recyclerAwards,
    required this.contributorPayouts,
  });

  factory MyAwardsSummaryModel.fromJson(Map<String, dynamic> json) {
    return MyAwardsSummaryModel(
      sellerAwards: ((json['seller_awards'] as List?) ?? [])
          .map((e) => AuctionAwardModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      recyclerAwards: ((json['recycler_awards'] as List?) ?? [])
          .map((e) => AuctionAwardModel.fromJson(e as Map<String, dynamic>))
          .toList(),
      contributorPayouts: ((json['contributor_payouts'] as List?) ?? [])
          .map((e) => AuctionContributorPayoutModel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}
