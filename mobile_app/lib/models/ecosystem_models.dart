import 'location_model.dart';

/// Financial settlement transaction returned by /api/v1/pickups/transactions.
class TransactionModel {
  final String id;
  final String pickupId;
  final String listingId;
  final String materialCategory;
  final double verifiedWeightKg;
  final double ratePerKg;
  final double totalAmountInr;
  final String paymentStatus;
  final String? referenceCode;
  final DateTime? createdAt;

  const TransactionModel({
    required this.id,
    required this.pickupId,
    required this.listingId,
    required this.materialCategory,
    required this.verifiedWeightKg,
    required this.ratePerKg,
    required this.totalAmountInr,
    required this.paymentStatus,
    this.referenceCode,
    this.createdAt,
  });

  factory TransactionModel.fromJson(Map<String, dynamic> json) {
    return TransactionModel(
      id: (json['id'] ?? '').toString(),
      pickupId: (json['pickup_id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      verifiedWeightKg: ((json['verified_weight_kg'] as num?) ?? 0).toDouble(),
      ratePerKg: ((json['rate_per_kg'] as num?) ?? 0).toDouble(),
      totalAmountInr: ((json['total_amount_inr'] as num?) ?? 0).toDouble(),
      paymentStatus: (json['payment_status'] ?? 'recorded').toString(),
      referenceCode: json['reference_code'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

/// Single immutable state transition in a pickup's history.
class PickupStatusHistoryModel {
  final String id;
  final String? fromStatus;
  final String toStatus;
  final String? actorUserId;
  final String? notes;
  final DateTime? createdAt;

  const PickupStatusHistoryModel({
    required this.id,
    this.fromStatus,
    required this.toStatus,
    this.actorUserId,
    this.notes,
    this.createdAt,
  });

  factory PickupStatusHistoryModel.fromJson(Map<String, dynamic> json) {
    return PickupStatusHistoryModel(
      id: (json['id'] ?? '').toString(),
      fromStatus: json['from_status'] as String?,
      toStatus: (json['to_status'] ?? '').toString(),
      actorUserId: json['actor_user_id'] as String?,
      notes: json['notes'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

/// Pickup request synchronized with /api/v1/pickups.
class PickupRequestModel {
  final String id;
  final String listingId;
  final String householdId;
  final String? kabadiwalaId;
  final String? listingTitle;
  final String? listingCategory;
  final String? scheduledWindow;
  final String? scheduledFor;
  final String? pickupNotes;
  final String status;
  final double? actualWeightKg;
  final double? agreedRatePerKg;
  final double? totalPayoutInr;
  final bool householdHandoverConfirmed;
  final bool collectorHandoverConfirmed;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? collectedAt;
  final DateTime? completedAt;
  final TransactionModel? transaction;
  final List<PickupStatusHistoryModel> statusHistory;

  const PickupRequestModel({
    required this.id,
    required this.listingId,
    required this.householdId,
    this.kabadiwalaId,
    this.listingTitle,
    this.listingCategory,
    this.scheduledWindow,
    this.scheduledFor,
    this.pickupNotes,
    required this.status,
    this.actualWeightKg,
    this.agreedRatePerKg,
    this.totalPayoutInr,
    this.householdHandoverConfirmed = false,
    this.collectorHandoverConfirmed = false,
    this.createdAt,
    this.updatedAt,
    this.collectedAt,
    this.completedAt,
    this.transaction,
    this.statusHistory = const [],
  });

  factory PickupRequestModel.fromJson(Map<String, dynamic> json) {
    final txJson = json['transaction'];
    final histJson = json['status_history'];
    return PickupRequestModel(
      id: (json['id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      householdId: (json['household_id'] ?? '').toString(),
      kabadiwalaId: json['kabadiwala_id'] as String?,
      listingTitle: json['listing_title'] as String?,
      listingCategory: json['listing_category'] as String?,
      scheduledWindow: json['scheduled_window'] as String?,
      scheduledFor: json['scheduled_for'] as String?,
      pickupNotes: json['pickup_notes'] as String?,
      status: (json['status'] ?? 'requested').toString(),
      actualWeightKg: (json['actual_weight_kg'] as num?)?.toDouble(),
      agreedRatePerKg: (json['agreed_rate_per_kg'] as num?)?.toDouble(),
      totalPayoutInr: (json['total_payout_inr'] as num?)?.toDouble(),
      householdHandoverConfirmed:
          (json['household_handover_confirmed'] as bool?) ?? false,
      collectorHandoverConfirmed:
          (json['collector_handover_confirmed'] as bool?) ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : null,
      collectedAt: json['collected_at'] != null
          ? DateTime.tryParse(json['collected_at'].toString())
          : null,
      completedAt: json['completed_at'] != null
          ? DateTime.tryParse(json['completed_at'].toString())
          : null,
      transaction: txJson is Map<String, dynamic>
          ? TransactionModel.fromJson(txJson)
          : null,
      statusHistory: histJson is List
          ? histJson
                .whereType<Map<String, dynamic>>()
                .map(PickupStatusHistoryModel.fromJson)
                .toList()
          : const [],
    );
  }
}

/// Live recycler directory profile returned by /api/v1/recyclers.
class RecyclerProfileModel {
  final String id;
  final String userId;
  final String facilityName;
  final String? city;
  final String? area;
  final String? addressLine;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;
  final List<String> acceptedCategories;
  final String? operatingHours;
  final bool doorstepPickup;
  final bool isVerified;
  final String verificationStatus;
  final String? adminRemarks;
  final bool hasEvidence;
  final String? licenseNumber;

  const RecyclerProfileModel({
    required this.id,
    required this.userId,
    required this.facilityName,
    this.city,
    this.area,
    this.addressLine,
    this.latitude,
    this.longitude,
    this.distanceKm,
    this.acceptedCategories = const [],
    this.operatingHours,
    this.doorstepPickup = true,
    this.isVerified = false,
    this.verificationStatus = 'submitted',
    this.adminRemarks,
    this.hasEvidence = false,
    this.licenseNumber,
  });

  bool get hasCoordinates => latitude != null && longitude != null;

  KabadiMapMarkerData toMapMarkerData() {
    final areaCity = [
      area,
      city,
    ].whereType<String>().where((s) => s.trim().isNotEmpty).join(', ');
    return KabadiMapMarkerData(
      id: id,
      title: facilityName,
      subtitle: areaCity.isNotEmpty ? areaCity : 'Recycler Facility',
      roleTag: 'recycler',
      latitude: latitude,
      longitude: longitude,
      locationPrecision: hasCoordinates ? 'exact' : 'none',
      distanceKm: distanceKm,
    );
  }

  factory RecyclerProfileModel.fromJson(Map<String, dynamic> json) {
    final rawCats = json['accepted_categories'];
    final isVer = (json['is_verified'] as bool?) ?? false;
    return RecyclerProfileModel(
      id: (json['id'] ?? '').toString(),
      userId: (json['user_id'] ?? '').toString(),
      facilityName: (json['facility_name'] ?? '').toString(),
      city: json['city'] as String?,
      area: json['area'] as String?,
      addressLine: json['address_line'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      acceptedCategories: rawCats is List
          ? rawCats.map((e) => e.toString()).toList()
          : const [],
      operatingHours: json['operating_hours'] as String?,
      doorstepPickup: (json['doorstep_pickup'] as bool?) ?? true,
      isVerified: isVer,
      verificationStatus:
          (json['verification_status'] as String?) ??
          (isVer ? 'verified' : 'submitted'),
      adminRemarks: json['admin_remarks'] as String?,
      hasEvidence: (json['has_evidence'] as bool?) ?? false,
      licenseNumber: json['license_number'] as String?,
    );
  }
}

class ScrapDnaEventModel {
  final String id;
  final int sequenceNo;
  final String eventType;
  final String? actorName;
  final String? actorRole;
  final String stage;
  final String? recordedQuantity;
  final String verificationStatus;
  final String? location;
  final String? notes;
  final String? eventHash;
  final DateTime? createdAt;

  const ScrapDnaEventModel({
    required this.id,
    this.sequenceNo = 1,
    this.eventType = 'custody_checkpoint',
    this.actorName,
    this.actorRole,
    required this.stage,
    this.recordedQuantity,
    this.verificationStatus = 'verified',
    this.location,
    this.notes,
    this.eventHash,
    this.createdAt,
  });

  factory ScrapDnaEventModel.fromJson(Map<String, dynamic> json) {
    return ScrapDnaEventModel(
      id: (json['id'] ?? '').toString(),
      sequenceNo: (json['sequence_no'] as num?)?.toInt() ?? 1,
      eventType: (json['event_type'] ?? 'custody_checkpoint').toString(),
      actorName: json['actor_name']?.toString(),
      actorRole: json['actor_role']?.toString(),
      stage: (json['stage'] ?? '').toString(),
      recordedQuantity: json['recorded_quantity']?.toString(),
      verificationStatus: (json['verification_status'] ?? 'verified')
          .toString(),
      location: json['location'] as String?,
      notes: json['notes'] as String?,
      eventHash: json['event_hash']?.toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

class ScrapDnaProvenanceLinkModel {
  final String id;
  final String childPassportId;
  final String? parentPassportId;
  final String? scrapPoolId;
  final String contributorUserId;
  final String? contributorName;
  final String contributedQuantity;
  final String unit;
  final String sharePercentage;

  const ScrapDnaProvenanceLinkModel({
    required this.id,
    required this.childPassportId,
    this.parentPassportId,
    this.scrapPoolId,
    required this.contributorUserId,
    this.contributorName,
    required this.contributedQuantity,
    this.unit = 'kg',
    required this.sharePercentage,
  });

  factory ScrapDnaProvenanceLinkModel.fromJson(Map<String, dynamic> json) {
    return ScrapDnaProvenanceLinkModel(
      id: (json['id'] ?? '').toString(),
      childPassportId: (json['child_passport_id'] ?? '').toString(),
      parentPassportId: json['parent_passport_id']?.toString(),
      scrapPoolId: json['scrap_pool_id']?.toString(),
      contributorUserId: (json['contributor_user_id'] ?? '').toString(),
      contributorName: json['contributor_name']?.toString(),
      contributedQuantity: (json['contributed_quantity'] ?? '0').toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      sharePercentage: (json['share_percentage'] ?? '0').toString(),
    );
  }
}

class ScrapDnaEvidenceModel {
  final String id;
  final String passportId;
  final String evidenceType;
  final String title;
  final String contentType;
  final int fileSizeBytes;
  final String sha256Digest;
  final bool isPrivate;
  final String fileUrl;
  final String? uploadedByRole;
  final String? notes;

  const ScrapDnaEvidenceModel({
    required this.id,
    required this.passportId,
    required this.evidenceType,
    required this.title,
    required this.contentType,
    required this.fileSizeBytes,
    required this.sha256Digest,
    this.isPrivate = true,
    required this.fileUrl,
    this.uploadedByRole,
    this.notes,
  });

  factory ScrapDnaEvidenceModel.fromJson(Map<String, dynamic> json) {
    return ScrapDnaEvidenceModel(
      id: (json['id'] ?? '').toString(),
      passportId: (json['passport_id'] ?? '').toString(),
      evidenceType: (json['evidence_type'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      contentType: (json['content_type'] ?? '').toString(),
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt() ?? 0,
      sha256Digest: (json['sha256_digest'] ?? '').toString(),
      isPrivate: json['is_private'] != false,
      fileUrl: (json['file_url'] ?? '').toString(),
      uploadedByRole: json['uploaded_by_role']?.toString(),
      notes: json['notes']?.toString(),
    );
  }
}

/// Traceable QR ScrapDNA passport returned by /api/v1/scrap-dna.
class ScrapDnaPassportModel {
  final String id;
  final String passportCode;
  final String qrPayload;
  final String sourceType;
  final String? listingId;
  final String? pickupId;
  final String materialCategory;
  final String? materialGrade;
  final String quality;
  final double weightKg;
  final String? initialQuantity;
  final String? currentQuantity;
  final String unit;
  final String? originCity;
  final String? currentCustodianName;
  final String currentStage;
  final String verificationStatus;
  final String processingStatus;
  final String processingClaimLevel;
  final String? auctionCode;
  final String? auctionPaymentStatus;
  final String? declaredVsReceivedDiffKg;
  final int evidenceCount;
  final int contributorCount;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final bool isExpired;
  final bool signatureValid;
  final bool eventChainValid;
  final List<ScrapDnaEventModel> events;
  final List<ScrapDnaProvenanceLinkModel> provenanceLinks;
  final List<ScrapDnaEvidenceModel> evidences;

  const ScrapDnaPassportModel({
    required this.id,
    required this.passportCode,
    required this.qrPayload,
    this.sourceType = 'manual',
    this.listingId,
    this.pickupId,
    required this.materialCategory,
    this.materialGrade,
    this.quality = 'clean',
    required this.weightKg,
    this.initialQuantity,
    this.currentQuantity,
    this.unit = 'kg',
    this.originCity,
    this.currentCustodianName,
    required this.currentStage,
    this.verificationStatus = 'unverified',
    this.processingStatus = 'not_started',
    this.processingClaimLevel = 'none',
    this.auctionCode,
    this.auctionPaymentStatus,
    this.declaredVsReceivedDiffKg,
    this.evidenceCount = 0,
    this.contributorCount = 0,
    this.expiresAt,
    this.createdAt,
    this.isExpired = false,
    this.signatureValid = true,
    this.eventChainValid = true,
    this.events = const [],
    this.provenanceLinks = const [],
    this.evidences = const [],
  });

  factory ScrapDnaPassportModel.fromJson(Map<String, dynamic> json) {
    final rawEvents = json['events'];
    final rawProv = json['provenance_links'];
    final rawEvs = json['evidences'];
    final provList = rawProv is List
        ? rawProv
              .whereType<Map<String, dynamic>>()
              .map(ScrapDnaProvenanceLinkModel.fromJson)
              .toList()
        : const <ScrapDnaProvenanceLinkModel>[];
    final evList = rawEvs is List
        ? rawEvs
              .whereType<Map<String, dynamic>>()
              .map(ScrapDnaEvidenceModel.fromJson)
              .toList()
        : const <ScrapDnaEvidenceModel>[];
    return ScrapDnaPassportModel(
      id: (json['id'] ?? '').toString(),
      passportCode: (json['passport_code'] ?? '').toString(),
      qrPayload: (json['qr_payload'] ?? '').toString(),
      sourceType: (json['source_type'] ?? 'manual').toString(),
      listingId: json['listing_id']?.toString(),
      pickupId: json['pickup_id']?.toString(),
      materialCategory: (json['material_category'] ?? '').toString(),
      materialGrade: json['material_grade']?.toString(),
      quality: (json['quality'] ?? 'clean').toString(),
      weightKg: ((json['weight_kg'] as num?) ?? 0).toDouble(),
      initialQuantity: json['initial_quantity']?.toString(),
      currentQuantity: json['current_quantity']?.toString(),
      unit: (json['unit'] ?? 'kg').toString(),
      originCity: json['origin_city'] as String?,
      currentCustodianName: json['current_custodian_name']?.toString(),
      currentStage: (json['current_stage'] ?? 'listed').toString(),
      verificationStatus: (json['verification_status'] ?? 'unverified')
          .toString(),
      processingStatus: (json['processing_status'] ?? 'not_started').toString(),
      processingClaimLevel: (json['processing_claim_level'] ?? 'none')
          .toString(),
      auctionCode: json['auction_code']?.toString(),
      auctionPaymentStatus: json['auction_payment_status']?.toString(),
      declaredVsReceivedDiffKg: json['declared_vs_received_diff_kg']
          ?.toString(),
      evidenceCount: (json['evidence_count'] as num?)?.toInt() ?? evList.length,
      contributorCount:
          (json['contributor_count'] as num?)?.toInt() ?? provList.length,
      expiresAt: json['expires_at'] != null
          ? DateTime.tryParse(json['expires_at'].toString())
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      isExpired: (json['is_expired'] as bool?) ?? false,
      signatureValid: (json['signature_valid'] as bool?) ?? true,
      eventChainValid: (json['event_chain_valid'] as bool?) ?? true,
      events: rawEvents is List
          ? rawEvents
                .whereType<Map<String, dynamic>>()
                .map(ScrapDnaEventModel.fromJson)
                .toList()
          : const [],
      provenanceLinks: provList,
      evidences: evList,
    );
  }
}

class RecentActivityRecordModel {
  final String id;
  final String kind;
  final String title;
  final String status;
  final double? weightKg;
  final double? amountInr;
  final DateTime? createdAt;

  const RecentActivityRecordModel({
    required this.id,
    required this.kind,
    required this.title,
    required this.status,
    this.weightKg,
    this.amountInr,
    this.createdAt,
  });

  factory RecentActivityRecordModel.fromJson(Map<String, dynamic> json) {
    return RecentActivityRecordModel(
      id: (json['id'] ?? '').toString(),
      kind: (json['kind'] ?? 'activity').toString(),
      title: (json['title'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      weightKg: (json['weight_kg'] as num?)?.toDouble(),
      amountInr: (json['amount_inr'] as num?)?.toDouble(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}

/// Real SQL analytics summary returned by /api/v1/analytics/summary.
class AnalyticsSummaryModel {
  final String scope;
  final int totalListings;
  final int openListings;
  final int completedPickups;
  final double totalVerifiedWeightKg;
  final double totalTransactionAmountInr;
  final double estimatedCo2SavedKg;
  final bool hasReportedCo2Saved;
  final double? co2FactorKgPerKg;
  final String co2MethodologyNote;
  final int totalVisionScans;
  final int totalScrapDnaPassports;
  final int verifiedRecyclersCount;
  final int totalRecyclerBatches;
  final List<RecentActivityRecordModel> recentActivities;

  const AnalyticsSummaryModel({
    required this.scope,
    required this.totalListings,
    required this.openListings,
    required this.completedPickups,
    required this.totalVerifiedWeightKg,
    required this.totalTransactionAmountInr,
    this.estimatedCo2SavedKg = 0.0,
    this.hasReportedCo2Saved = false,
    this.co2FactorKgPerKg,
    this.co2MethodologyNote = '',
    required this.totalVisionScans,
    required this.totalScrapDnaPassports,
    required this.verifiedRecyclersCount,
    required this.totalRecyclerBatches,
    this.recentActivities = const [],
  });

  factory AnalyticsSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawCo2 = (json['estimated_co2_saved_kg'] as num?)?.toDouble();
    final rawFactor = (json['co2_factor_kg_per_kg'] as num?)?.toDouble();
    return AnalyticsSummaryModel(
      scope: (json['scope'] ?? 'user').toString(),
      totalListings: (json['total_listings'] as num?)?.toInt() ?? 0,
      openListings: (json['open_listings'] as num?)?.toInt() ?? 0,
      completedPickups: (json['completed_pickups'] as num?)?.toInt() ?? 0,
      totalVerifiedWeightKg: ((json['total_verified_weight_kg'] as num?) ?? 0)
          .toDouble(),
      totalTransactionAmountInr:
          ((json['total_transaction_amount_inr'] as num?) ?? 0).toDouble(),
      estimatedCo2SavedKg: rawCo2 ?? 0.0,
      hasReportedCo2Saved: rawCo2 != null && rawFactor != null,
      co2FactorKgPerKg: rawFactor,
      co2MethodologyNote: (json['co2_methodology_note'] ?? '').toString(),
      totalVisionScans: (json['total_vision_scans'] as num?)?.toInt() ?? 0,
      totalScrapDnaPassports:
          (json['total_scrap_dna_passports'] as num?)?.toInt() ?? 0,
      verifiedRecyclersCount:
          (json['verified_recyclers_count'] as num?)?.toInt() ?? 0,
      totalRecyclerBatches:
          (json['total_recycler_batches'] as num?)?.toInt() ?? 0,
      recentActivities:
          (json['recent_activities'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(RecentActivityRecordModel.fromJson)
              .toList() ??
          const [],
    );
  }
}

/// Kabadiwala rate offer submitted against an open waste listing.
class PickupOfferModel {
  final String id;
  final String listingId;
  final String kabadiwalaId;
  final String? kabadiwalaName;
  final String? listingTitle;
  final double offeredRatePerKg;
  final double estimatedTotalInr;
  final String? proposedPickupWindow;
  final String? message;
  final String status;
  final String? pickupId;

  const PickupOfferModel({
    required this.id,
    required this.listingId,
    required this.kabadiwalaId,
    this.kabadiwalaName,
    this.listingTitle,
    required this.offeredRatePerKg,
    required this.estimatedTotalInr,
    this.proposedPickupWindow,
    this.message,
    required this.status,
    this.pickupId,
  });

  factory PickupOfferModel.fromJson(Map<String, dynamic> json) {
    return PickupOfferModel(
      id: (json['id'] ?? '').toString(),
      listingId: (json['listing_id'] ?? '').toString(),
      kabadiwalaId: (json['kabadiwala_id'] ?? '').toString(),
      kabadiwalaName: json['kabadiwala_name'] as String?,
      listingTitle: json['listing_title'] as String?,
      offeredRatePerKg: ((json['offered_rate_per_kg'] as num?) ?? 0).toDouble(),
      estimatedTotalInr: ((json['estimated_total_inr'] as num?) ?? 0)
          .toDouble(),
      proposedPickupWindow: json['proposed_pickup_window'] as String?,
      message: json['message'] as String?,
      status: (json['status'] ?? 'pending').toString(),
      pickupId: json['pickup_id'] as String?,
    );
  }
}

/// Inventory batch processed by a Recycler facility.
class RecyclerBatchModel {
  final String id;
  final String recyclerUserId;
  final String? pickupId;
  final String? transactionId;
  final String materialCategory;
  final double intakeWeightKg;
  final String processingStage;
  final String? notes;

  const RecyclerBatchModel({
    required this.id,
    required this.recyclerUserId,
    this.pickupId,
    this.transactionId,
    required this.materialCategory,
    required this.intakeWeightKg,
    required this.processingStage,
    this.notes,
  });

  factory RecyclerBatchModel.fromJson(Map<String, dynamic> json) {
    return RecyclerBatchModel(
      id: (json['id'] ?? '').toString(),
      recyclerUserId: (json['recycler_user_id'] ?? '').toString(),
      pickupId: json['pickup_id'] as String?,
      transactionId: json['transaction_id'] as String?,
      materialCategory: (json['material_category'] ?? '').toString(),
      intakeWeightKg: ((json['intake_weight_kg'] as num?) ?? 0).toDouble(),
      processingStage: (json['processing_stage'] ?? 'received').toString(),
      notes: json['notes'] as String?,
    );
  }
}

/// Explainable recycler suitability match returned by /api/v1/matching.
class MatchedRecyclerModel {
  final String recyclerId;
  final String facilityName;
  final String? city;
  final String? area;
  final double? latitude;
  final double? longitude;
  final double? distanceKm;
  final List<String> acceptedCategories;
  final String? operatingHours;
  final bool doorstepPickup;
  final bool isVerified;
  final int suitabilityScore;
  final bool eligible;
  final List<String> matchReasons;

  const MatchedRecyclerModel({
    required this.recyclerId,
    required this.facilityName,
    this.city,
    this.area,
    this.latitude,
    this.longitude,
    this.distanceKm,
    this.acceptedCategories = const [],
    this.operatingHours,
    this.doorstepPickup = false,
    this.isVerified = false,
    required this.suitabilityScore,
    required this.eligible,
    this.matchReasons = const [],
  });

  factory MatchedRecyclerModel.fromJson(Map<String, dynamic> json) {
    return MatchedRecyclerModel(
      recyclerId: (json['recycler_id'] ?? '').toString(),
      facilityName: (json['facility_name'] ?? '').toString(),
      city: json['city'] as String?,
      area: json['area'] as String?,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      distanceKm: (json['distance_km'] as num?)?.toDouble(),
      acceptedCategories:
          (json['accepted_categories'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      operatingHours: json['operating_hours'] as String?,
      doorstepPickup: (json['doorstep_pickup'] as bool?) ?? false,
      isVerified: (json['is_verified'] as bool?) ?? false,
      suitabilityScore: (json['suitability_score'] as num?)?.toInt() ?? 0,
      eligible: (json['eligible'] as bool?) ?? false,
      matchReasons:
          (json['match_reasons'] as List?)?.map((e) => e.toString()).toList() ??
          const [],
    );
  }
}

class MatchingResultModel {
  final String listingId;
  final String listingCategory;
  final String? listingCity;
  final bool geolocationAvailable;
  final String distanceNote;
  final List<MatchedRecyclerModel> matches;

  const MatchingResultModel({
    required this.listingId,
    required this.listingCategory,
    this.listingCity,
    required this.geolocationAvailable,
    required this.distanceNote,
    this.matches = const [],
  });

  factory MatchingResultModel.fromJson(Map<String, dynamic> json) {
    return MatchingResultModel(
      listingId: (json['listing_id'] ?? '').toString(),
      listingCategory: (json['listing_category'] ?? '').toString(),
      listingCity: json['listing_city'] as String?,
      geolocationAvailable: (json['geolocation_available'] as bool?) ?? false,
      distanceNote: (json['distance_note'] ?? '').toString(),
      matches:
          (json['matches'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(MatchedRecyclerModel.fromJson)
              .toList() ??
          const [],
    );
  }
}

/// Admin view of material category + active rate configuration.
class AdminMaterialRateModel {
  final String id;
  final String name;
  final String categoryId;
  final bool recyclable;
  final double? ratePerKg;
  final String currency;
  final String? pricingSource;

  const AdminMaterialRateModel({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.recyclable,
    this.ratePerKg,
    this.currency = 'INR',
    this.pricingSource,
  });

  factory AdminMaterialRateModel.fromJson(Map<String, dynamic> json) {
    return AdminMaterialRateModel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      categoryId: (json['category_id'] ?? '').toString(),
      recyclable: (json['recyclable'] as bool?) ?? true,
      ratePerKg: (json['rate_per_kg'] as num?)?.toDouble(),
      currency: (json['currency'] as String?) ?? 'INR',
      pricingSource: json['pricing_source'] as String?,
    );
  }
}

/// Security and workflow audit record from /api/v1/admin/audit-logs.
class AuditLogModel {
  final String id;
  final String? actorUserId;
  final String action;
  final String resourceType;
  final String? resourceId;
  final String? detail;
  final DateTime? createdAt;

  const AuditLogModel({
    required this.id,
    this.actorUserId,
    required this.action,
    required this.resourceType,
    this.resourceId,
    this.detail,
    this.createdAt,
  });

  factory AuditLogModel.fromJson(Map<String, dynamic> json) {
    return AuditLogModel(
      id: (json['id'] ?? '').toString(),
      actorUserId: json['actor_user_id'] as String?,
      action: (json['action'] ?? '').toString(),
      resourceType: (json['resource_type'] ?? '').toString(),
      resourceId: json['resource_id'] as String?,
      detail: json['detail'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
    );
  }
}
