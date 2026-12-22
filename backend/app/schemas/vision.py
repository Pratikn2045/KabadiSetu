"""Pydantic schemas for AI waste detection, confirmation, and model status endpoints."""

from datetime import datetime
from decimal import Decimal
from typing import List, Literal, Optional
from pydantic import BaseModel, Field, field_validator


class BoundingBoxSchema(BaseModel):
    """Pixel coordinates [x1, y1, x2, y2] in the uploaded image."""

    x1: float = Field(..., ge=0)
    y1: float = Field(..., ge=0)
    x2: float = Field(..., ge=0)
    y2: float = Field(..., ge=0)


class DetectionSchema(BaseModel):
    """Single detected waste object returned by YOLOv8."""

    class_id: int
    class_name: str
    confidence: float = Field(..., ge=0.0, le=1.0)
    bbox: BoundingBoxSchema


class VisionDetectResponse(BaseModel):
    """Response contract for POST /api/v1/vision/detect."""

    success: bool = True
    model: str
    model_classes: List[str] = Field(default_factory=list)
    detections: List[DetectionSchema] = Field(default_factory=list)
    detection_count: int = 0
    image_width: int
    image_height: int
    confidence_tier: Literal["high", "medium", "low", "none"] = "none"
    recognition_status: Literal[
        "ai_suggested",
        "manual_confirmation_required",
        "unknown_unconfirmed",
    ] = "unknown_unconfirmed"
    requires_manual_confirmation: bool = True
    quality_observation: Optional[str] = None
    quantity_disclaimer: str = (
        "Visual inference identifies detected objects only; physical weighing is required for settlement."
    )
    scan_id: Optional[str] = None


class VisionScanConfirmRequest(BaseModel):
    """Authenticated user confirmation or manual correction of an AI vision scan."""

    confirmed_category: str = Field(..., min_length=2, max_length=64)
    material_grade: Optional[str] = Field(default=None, max_length=64)
    declared_quality: Optional[Literal["clean", "mixed", "contaminated", "graded"]] = None
    declared_weight_kg: Optional[Decimal] = Field(default=None, gt=0, le=Decimal("100000"))
    weight_verified: bool = False
    correction_notes: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("confirmed_category")
    @classmethod
    def _clean_cat(cls, v: str) -> str:
        cleaned = v.strip().lower()
        if not cleaned:
            raise ValueError("confirmed_category cannot be blank.")
        return cleaned


class VisionStatusResponse(BaseModel):
    """Model availability status returned by GET /api/v1/vision/status."""

    configured: bool
    weights_present: bool
    runtime_available: bool
    model_path: str
    model_name: str
    expected_classes: List[str]
    message: str
    last_verified_at: Optional[datetime] = None
