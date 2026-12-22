"""AI Computer Vision waste detection, private scan confirmation, and protected storage endpoints."""

from __future__ import annotations

import io
import json
from datetime import datetime, timezone
from pathlib import Path
from typing import List

from fastapi import APIRouter, Depends, File, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse
from PIL import Image
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT, settings
from app.core.rate_limit import rate_limit_dependency
from app.core.security import get_current_user, get_optional_current_user
from app.db.session import get_db
from app.models.listing import VisionScan
from app.models.user import AuditLog, User, UserRole
from app.schemas.listing import VisionScanOut
from app.schemas.vision import (
    VisionDetectResponse,
    VisionScanConfirmRequest,
    VisionStatusResponse,
)
from app.services.vision_service import (
    ImageTooLargeError,
    InferenceTimeoutError,
    InvalidImageError,
    ModelNotConfiguredError,
    VisionService,
    get_vision_service,
)

router = APIRouter()

VISION_UPLOAD_DIR = BACKEND_ROOT / "uploads" / "vision_scans"
ALLOWED_CONTENT_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "application/octet-stream",
}
FORMAT_TO_EXT = {
    "JPEG": (".jpg", "image/jpeg"),
    "PNG": (".png", "image/png"),
    "WEBP": (".webp", "image/webp"),
}


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _serialize_scan(scan: VisionScan) -> VisionScanOut:
    out = VisionScanOut.model_validate(scan)
    out.has_stored_image = bool(scan.stored_image_path)
    return out


def _persist_private_scan_image(scan_id: str, image_bytes: bytes) -> tuple[str, str]:
    with Image.open(io.BytesIO(image_bytes)) as img:
        fmt = (img.format or "JPEG").upper()
    ext, media_type = FORMAT_TO_EXT.get(fmt, (".jpg", "image/jpeg"))
    VISION_UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
    rel_path = f"vision_scans/{scan_id}{ext}"
    (VISION_UPLOAD_DIR / f"{scan_id}{ext}").write_bytes(image_bytes)
    return rel_path, media_type


@router.get(
    "/status",
    response_model=VisionStatusResponse,
    summary="Check YOLOv8 Model Status",
)
async def get_vision_status(
    vision_service: VisionService = Depends(get_vision_service),
):
    """Reports whether YOLOv8 model weights and runtime are configured."""
    return vision_service.get_status()


@router.post(
    "/detect",
    response_model=VisionDetectResponse,
    summary="Detect Recyclable Waste Items",
    dependencies=[
        Depends(
            rate_limit_dependency(
                "vision_detect", lambda: settings.RATE_LIMIT_PER_MINUTE
            )
        )
    ],
)
async def detect_waste_items(
    file: UploadFile = File(...),
    vision_service: VisionService = Depends(get_vision_service),
    current_user: User | None = Depends(get_optional_current_user),
    db: Session = Depends(get_db),
):
    """Accepts a multipart image upload and runs YOLOv8 waste detection."""
    content_type = (file.content_type or "").split(";")[0].strip().lower()
    if content_type and content_type not in ALLOWED_CONTENT_TYPES:
        raise HTTPException(
            status_code=status.HTTP_415_UNSUPPORTED_MEDIA_TYPE,
            detail={
                "error_code": "unsupported_media_type",
                "message": (
                    f"Unsupported media type '{content_type}'. "
                    "Upload a JPG, PNG, or WEBP image."
                ),
            },
        )

    max_bytes = settings.VISION_MAX_IMAGE_BYTES
    image_bytes = await file.read(max_bytes + 1)
    if len(image_bytes) > max_bytes:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail={
                "error_code": "payload_too_large",
                "message": (
                    f"Image file exceeds maximum allowed size of "
                    f"{max_bytes // (1024 * 1024)} MB."
                ),
            },
        )

    try:
        raw_result = await vision_service.detect_waste(image_bytes)
        result = (
            raw_result
            if isinstance(raw_result, VisionDetectResponse)
            else VisionDetectResponse.model_validate(raw_result)
        )
        if current_user is not None:
            detections_payload = [d.model_dump() for d in result.detections]
            top_detection = (
                max(result.detections, key=lambda d: d.confidence)
                if result.detections
                else None
            )
            scan = VisionScan(
                user_id=current_user.id,
                filename=Path(file.filename or "upload.jpg").name,
                content_type=content_type or None,
                image_width=result.image_width,
                image_height=result.image_height,
                model_version=result.model,
                model_classes_json=json.dumps(result.model_classes),
                detections_json=json.dumps(detections_payload),
                detection_count=result.detection_count,
                primary_category=top_detection.class_name if top_detection else None,
                top_confidence=top_detection.confidence if top_detection else None,
                confidence_tier=result.confidence_tier,
                recognition_status=result.recognition_status,
            )
            db.add(scan)
            db.flush()
            rel_path, media_type = _persist_private_scan_image(scan.id, image_bytes)
            scan.stored_image_path = rel_path
            scan.content_type = media_type
            db.commit()
            db.refresh(scan)
            result.scan_id = scan.id
        return result
    except ImageTooLargeError as exc:
        raise HTTPException(
            status_code=status.HTTP_413_CONTENT_TOO_LARGE,
            detail={"error_code": "payload_too_large", "message": str(exc)},
        ) from exc
    except InvalidImageError as exc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail={"error_code": "invalid_image", "message": str(exc)},
        ) from exc
    except ModelNotConfiguredError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={
                "error_code": "model_not_configured",
                "message": str(exc),
                "expected_weights_path": settings.YOLO_MODEL_PATH,
            },
        ) from exc
    except InferenceTimeoutError as exc:
        raise HTTPException(
            status_code=status.HTTP_504_GATEWAY_TIMEOUT,
            detail={"error_code": "inference_timeout", "message": str(exc)},
        ) from exc
    except Exception as exc:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail={
                "error_code": "inference_failed",
                "message": "Unexpected error while running waste detection.",
            },
        ) from exc


@router.post(
    "/scans/{scan_id}/confirm",
    response_model=VisionScanOut,
    summary="Confirm or Manually Correct an AI Vision Scan",
)
def confirm_or_correct_scan(
    scan_id: str,
    payload: VisionScanConfirmRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> VisionScanOut:
    """Preserves original AI detection while saving authenticated user correction/confirmation."""
    scan = db.get(VisionScan, scan_id)
    if not scan:
        raise HTTPException(status_code=404, detail="Vision scan not found.")
    if scan.user_id != current_user.id and current_user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=403,
            detail="Only the scan owner or an admin may confirm or correct this scan.",
        )

    original = (scan.primary_category or "").strip().lower()
    corrected = original != payload.confirmed_category

    scan.confirmed_category = payload.confirmed_category
    scan.material_grade = payload.material_grade.strip() if payload.material_grade else None
    scan.declared_quality = payload.declared_quality
    scan.declared_weight_kg = payload.declared_weight_kg
    scan.weight_verified = payload.weight_verified
    scan.is_manually_corrected = corrected
    scan.recognition_status = "manually_corrected" if corrected else "ai_confirmed"
    scan.confirmed_by_user_id = current_user.id
    scan.confirmed_at = _utcnow()
    scan.correction_notes = (
        payload.correction_notes.strip() if payload.correction_notes else None
    )

    db.add(
        AuditLog(
            actor_user_id=current_user.id,
            action="vision.scan_corrected" if corrected else "vision.scan_confirmed",
            resource_type="vision_scan",
            resource_id=scan.id,
            detail=f"ai={original or 'none'};confirmed={payload.confirmed_category};weight={payload.declared_weight_kg}",
        )
    )
    db.commit()
    db.refresh(scan)
    return _serialize_scan(scan)


@router.get(
    "/scans/{scan_id}/image",
    summary="Fetch Protected Scan Image (Owner/Admin Only)",
)
def get_scan_image(
    scan_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    scan = db.get(VisionScan, scan_id)
    if not scan or not scan.stored_image_path:
        raise HTTPException(status_code=404, detail="Scan image not found.")
    if scan.user_id != current_user.id and current_user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=403,
            detail="Not authorized to access this private scan image.",
        )
    uploads_root = BACKEND_ROOT / "uploads"
    candidate = (uploads_root / scan.stored_image_path).resolve()
    if not str(candidate).startswith(str(uploads_root.resolve())) or not candidate.is_file():
        raise HTTPException(status_code=404, detail="Scan image file missing.")
    return FileResponse(path=str(candidate), media_type=scan.content_type or "image/jpeg")


@router.get(
    "/scans",
    response_model=List[VisionScanOut],
    summary="List Saved AI Vision Scans",
)
def list_my_vision_scans(
    limit: int = Query(default=25, ge=1, le=100),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[VisionScanOut]:
    """Returns persisted real vision scan history for the signed-in user."""
    scans = (
        db.query(VisionScan)
        .filter(VisionScan.user_id == current_user.id)
        .order_by(VisionScan.created_at.desc())
        .limit(limit)
        .all()
    )
    return [_serialize_scan(s) for s in scans]
