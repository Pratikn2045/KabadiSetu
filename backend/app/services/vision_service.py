"""Backend service bridging FastAPI to the ai_vision YOLOv8 detector."""

from __future__ import annotations

import logging
import sys
from pathlib import Path
from typing import List, Optional, Tuple

import anyio
from app.core.config import settings
from app.schemas.vision import (
    BoundingBoxSchema,
    DetectionSchema,
    VisionDetectResponse,
    VisionStatusResponse,
)

REPO_ROOT = Path(__file__).resolve().parents[3]
if str(REPO_ROOT) not in sys.path:
    sys.path.insert(0, str(REPO_ROOT))

from ai_vision.src.detector import (  # noqa: E402
    DetectionItem,
    DetectionOutput,
    ImageTooLargeError,
    InvalidImageError,
    ModelNotConfiguredError,
    WasteDetectorConfig,
    WasteYoloDetector,
)

logger = logging.getLogger("kabadisetu.vision")

HIGH_CONFIDENCE_THRESHOLD = 0.70
MEDIUM_CONFIDENCE_THRESHOLD = 0.50
AMBIGUITY_MARGIN = 0.15


class InferenceTimeoutError(Exception):
    """Raised when YOLOv8 inference exceeds configured server timeout."""


def _evaluate_confidence_and_quality(
    detections: List[DetectionItem],
) -> Tuple[str, str, bool, Optional[str]]:
    """Compute honest confidence tier, manual confirmation gate, and visual mix check."""
    if not detections:
        return (
            "none",
            "unknown_unconfirmed",
            True,
            "No recyclable object exceeded the model confidence threshold; classify manually.",
        )

    sorted_dets = sorted(detections, key=lambda d: d.confidence, reverse=True)
    top = sorted_dets[0]
    distinct_classes = {d.class_name.strip().lower() for d in sorted_dets}

    runner_up_other = next(
        (d for d in sorted_dets[1:] if d.class_name.strip().lower() != top.class_name.strip().lower()),
        None,
    )
    ambiguous = (
        runner_up_other is not None
        and (top.confidence - runner_up_other.confidence) < AMBIGUITY_MARGIN
    )

    quality_obs: Optional[str] = None
    if len(distinct_classes) > 1:
        quality_obs = (
            "Multiple material categories detected in this image "
            f"({', '.join(sorted(distinct_classes))}). Separate streams cleanly before weighing."
        )

    if top.confidence >= HIGH_CONFIDENCE_THRESHOLD and not ambiguous:
        return ("high", "ai_suggested", False, quality_obs)
    if top.confidence >= MEDIUM_CONFIDENCE_THRESHOLD:
        return (
            "medium",
            "manual_confirmation_required",
            True,
            quality_obs
            or "Moderate or close runner-up confidence; please review and confirm category.",
        )
    return (
        "low",
        "manual_confirmation_required",
        True,
        quality_obs or "Low detection confidence; manual category confirmation required.",
    )


class VisionService:
    """Coordinates image validation, timeout-guarded inference, and honest DTO mapping."""

    def __init__(
        self,
        detector: Optional[WasteYoloDetector] = None,
        timeout_seconds: Optional[float] = None,
    ) -> None:
        self._detector = detector or WasteYoloDetector(
            config=WasteDetectorConfig(
                model_path=settings.YOLO_MODEL_PATH,
                confidence_threshold=settings.CONFIDENCE_THRESHOLD,
                max_image_bytes=settings.VISION_MAX_IMAGE_BYTES,
            )
        )
        self._timeout_seconds = (
            timeout_seconds
            if timeout_seconds is not None
            else settings.VISION_INFERENCE_TIMEOUT_SECONDS
        )

    def get_status(self) -> VisionStatusResponse:
        """Returns current model weights and runtime status."""
        status = self._detector.get_status()
        return VisionStatusResponse(**status)

    async def detect_waste(self, image_bytes: bytes) -> VisionDetectResponse:
        """Runs timeout-bounded waste detection on validated image bytes."""
        try:
            with anyio.fail_after(self._timeout_seconds):
                output: DetectionOutput = await anyio.to_thread.run_sync(
                    self._detector.predict,
                    image_bytes,
                    abandon_on_cancel=True,
                )
        except TimeoutError as exc:
            logger.warning(
                "YOLOv8 inference timed out after %.1fs (payload_bytes=%d)",
                self._timeout_seconds,
                len(image_bytes),
            )
            raise InferenceTimeoutError(
                f"AI inference timed out after {self._timeout_seconds:.0f} seconds."
            ) from exc

        logger.info(
            "Vision inference completed: model=%s detections=%d size=%dx%d",
            output.model_name,
            len(output.detections),
            output.image_width,
            output.image_height,
        )

        tier, rec_status, needs_confirm, quality_obs = _evaluate_confidence_and_quality(
            output.detections
        )

        detections = [
            DetectionSchema(
                class_id=item.class_id,
                class_name=item.class_name,
                confidence=item.confidence,
                bbox=BoundingBoxSchema(
                    x1=item.bbox.x1,
                    y1=item.bbox.y1,
                    x2=item.bbox.x2,
                    y2=item.bbox.y2,
                ),
            )
            for item in output.detections
        ]

        return VisionDetectResponse(
            success=True,
            model=output.model_name,
            model_classes=list(output.model_classes),
            detections=detections,
            detection_count=len(detections),
            image_width=output.image_width,
            image_height=output.image_height,
            confidence_tier=tier,
            recognition_status=rec_status,
            requires_manual_confirmation=needs_confirm,
            quality_observation=quality_obs,
        )


_default_vision_service = VisionService()


def get_vision_service() -> VisionService:
    """FastAPI dependency provider for VisionService."""
    return _default_vision_service


__all__ = [
    "ImageTooLargeError",
    "InferenceTimeoutError",
    "InvalidImageError",
    "ModelNotConfiguredError",
    "VisionService",
    "get_vision_service",
]
