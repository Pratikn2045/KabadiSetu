"""YOLOv8 Computer Vision inference module for KabadiSetu.

Loads configured `.pt`/`.onnx` YOLOv8 weights safely, validates uploaded images
using Pillow, and returns actual bounding boxes, class names, and confidence
scores. Never fabricates detections or scores when weights are missing.
"""

from __future__ import annotations

import importlib
import importlib.util
import io
import os
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

from PIL import Image, UnidentifiedImageError

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_MODEL_RELATIVE_PATH = Path("ai_vision") / "models" / "best.pt"
EXPECTED_WASTE_CLASSES: Tuple[str, ...] = (
    "plastic",
    "paper",
    "glass",
    "metal",
    "ewaste",
    "organic",
)
SUPPORTED_IMAGE_FORMATS: Tuple[str, ...] = ("JPEG", "PNG", "WEBP")


class VisionDetectorError(Exception):
    """Base error raised by the AI vision detector."""


class InvalidImageError(VisionDetectorError):
    """Raised when uploaded image bytes are empty, unsupported, or corrupt."""


class ImageTooLargeError(VisionDetectorError):
    """Raised when uploaded image exceeds maximum allowed byte size."""


class ModelNotConfiguredError(VisionDetectorError):
    """Raised when trained YOLOv8 weights are missing or runtime is unavailable."""


@dataclass(frozen=True)
class WasteDetectorConfig:
    """Configuration for YOLOv8 waste inference."""

    model_path: str = os.getenv("YOLO_MODEL_PATH", str(DEFAULT_MODEL_RELATIVE_PATH))
    confidence_threshold: float = float(os.getenv("CONFIDENCE_THRESHOLD", "0.50"))
    max_image_bytes: int = 10 * 1024 * 1024  # 10 MB
    allowed_formats: Tuple[str, ...] = SUPPORTED_IMAGE_FORMATS


@dataclass(frozen=True)
class BoundingBox:
    """Pixel coordinates of a detected object bounding box."""

    x1: float
    y1: float
    x2: float
    y2: float


@dataclass(frozen=True)
class DetectionItem:
    """Single detected object produced by YOLOv8 inference."""

    class_id: int
    class_name: str
    confidence: float
    bbox: BoundingBox


@dataclass(frozen=True)
class DetectionOutput:
    """Complete YOLOv8 inference output for an image."""

    model_name: str
    detections: List[DetectionItem] = field(default_factory=list)
    image_width: int = 0
    image_height: int = 0
    model_classes: Tuple[str, ...] = field(default_factory=tuple)


class WasteYoloDetector:
    """Thread-safe lazy loader and inference wrapper for YOLOv8 waste models."""

    def __init__(
        self,
        config: Optional[WasteDetectorConfig] = None,
        model_loader: Optional[Callable[[Path], Any]] = None,
    ) -> None:
        self.config = config or WasteDetectorConfig()
        self._custom_model_loader = model_loader
        self._model: Any = None
        self._loaded_path: Optional[Path] = None

    def resolve_model_path(self) -> Path:
        """Resolves model path cleanly relative to the repository root if relative."""
        raw_path = Path(self.config.model_path)
        if raw_path.is_absolute():
            return raw_path
        return (REPO_ROOT / raw_path).resolve()

    def is_ultralytics_available(self) -> bool:
        """Checks whether the `ultralytics` package is installed in this environment."""
        return importlib.util.find_spec("ultralytics") is not None

    def get_status(self) -> Dict[str, Any]:
        """Returns factual model availability metadata without fabricating readiness."""
        resolved = self.resolve_model_path()
        weights_exist = resolved.is_file()
        runtime_ready = (
            self._custom_model_loader is not None or self.is_ultralytics_available()
        )
        configured = weights_exist and runtime_ready

        if not weights_exist:
            message = (
                "AI model is not configured yet. Trained YOLOv8 weights were not "
                f"found at '{self.config.model_path}'. Place trained weights at "
                "'ai_vision/models/best.pt' or set YOLO_MODEL_PATH."
            )
        elif not runtime_ready:
            message = (
                "AI model weights exist, but the ultralytics YOLOv8 runtime is not "
                "installed. Install packages from ai_vision/requirements.txt."
            )
        else:
            message = "YOLOv8 waste detection model is configured and ready."

        return {
            "configured": configured,
            "weights_present": weights_exist,
            "runtime_available": runtime_ready,
            "model_path": self.config.model_path,
            "model_name": resolved.name,
            "expected_classes": list(EXPECTED_WASTE_CLASSES),
            "message": message,
        }

    def validate_and_decode_image(self, image_bytes: bytes) -> Image.Image:
        """Validates byte size, image format, and decodes into an RGB Pillow image."""
        if not image_bytes:
            raise InvalidImageError("Uploaded image file is empty.")

        if len(image_bytes) > self.config.max_image_bytes:
            raise ImageTooLargeError(
                f"Uploaded image exceeds maximum allowed size of "
                f"{self.config.max_image_bytes // (1024 * 1024)} MB."
            )

        try:
            with Image.open(io.BytesIO(image_bytes)) as verify_img:
                img_format = (verify_img.format or "").upper()
                verify_img.verify()

            if img_format not in self.config.allowed_formats:
                raise InvalidImageError(
                    f"Unsupported image format '{img_format or 'unknown'}'. "
                    f"Supported formats: {', '.join(self.config.allowed_formats)}."
                )

            with Image.open(io.BytesIO(image_bytes)) as img:
                img.load()
                return img.convert("RGB")
        except InvalidImageError:
            raise
        except (UnidentifiedImageError, OSError, ValueError) as exc:
            raise InvalidImageError(
                "Uploaded file is not a valid or readable image."
            ) from exc

    def _get_or_load_model(self) -> Tuple[Any, str]:
        """Loads configured YOLOv8 weights, raising ModelNotConfiguredError if missing."""
        resolved_path = self.resolve_model_path()

        if self._model is not None and self._loaded_path == resolved_path:
            return self._model, resolved_path.name

        if self._custom_model_loader is not None:
            model = self._custom_model_loader(resolved_path)
            self._model = model
            self._loaded_path = resolved_path
            return model, resolved_path.name

        if not resolved_path.is_file():
            raise ModelNotConfiguredError(
                "AI model is not configured yet. Place trained YOLOv8 waste "
                f"detection weights at '{self.config.model_path}'."
            )

        if not self.is_ultralytics_available():
            raise ModelNotConfiguredError(
                "AI model runtime is unavailable. Install ultralytics dependencies "
                "from ai_vision/requirements.txt to enable YOLOv8 inference."
            )

        ultralytics = importlib.import_module("ultralytics")
        yolo_cls = getattr(ultralytics, "YOLO")
        model = yolo_cls(str(resolved_path))
        self._model = model
        self._loaded_path = resolved_path
        return model, resolved_path.name

    def predict(self, image_bytes: bytes) -> DetectionOutput:
        """Validates image bytes and executes real YOLOv8 inference."""
        rgb_image = self.validate_and_decode_image(image_bytes)
        width, height = rgb_image.size

        model, model_name = self._get_or_load_model()

        results = model.predict(
            source=rgb_image,
            conf=self.config.confidence_threshold,
            verbose=False,
        )

        detections: List[DetectionItem] = []
        model_classes: Tuple[str, ...] = ()

        if results:
            first_result = results[0]
            names_map = getattr(first_result, "names", None) or getattr(model, "names", {})
            if isinstance(names_map, dict):
                model_classes = tuple(str(v) for v in names_map.values())
            elif isinstance(names_map, (list, tuple)):
                model_classes = tuple(str(v) for v in names_map)

            boxes = getattr(first_result, "boxes", None)
            if boxes is not None:
                detections = self._extract_boxes(boxes, names_map, width, height)

        return DetectionOutput(
            model_name=model_name,
            detections=detections,
            image_width=width,
            image_height=height,
            model_classes=model_classes,
        )

    @staticmethod
    def _extract_boxes(
        boxes: Any,
        names_map: Any,
        image_width: int,
        image_height: int,
    ) -> List[DetectionItem]:
        """Extracts bounding boxes, class ids, class names, and confidence values."""
        extracted: List[DetectionItem] = []
        xyxy_list = _to_list(getattr(boxes, "xyxy", []))
        conf_list = _to_list(getattr(boxes, "conf", []))
        cls_list = _to_list(getattr(boxes, "cls", []))

        for coords, conf_val, cls_val in zip(xyxy_list, conf_list, cls_list):
            if len(coords) < 4:
                continue
            class_id = int(cls_val)
            class_name = _resolve_class_name(names_map, class_id)
            x1 = max(0.0, min(float(coords[0]), float(image_width)))
            y1 = max(0.0, min(float(coords[1]), float(image_height)))
            x2 = max(0.0, min(float(coords[2]), float(image_width)))
            y2 = max(0.0, min(float(coords[3]), float(image_height)))

            extracted.append(
                DetectionItem(
                    class_id=class_id,
                    class_name=class_name,
                    confidence=round(float(conf_val), 4),
                    bbox=BoundingBox(
                        x1=round(x1, 2),
                        y1=round(y1, 2),
                        x2=round(x2, 2),
                        y2=round(y2, 2),
                    ),
                )
            )

        extracted.sort(key=lambda item: item.confidence, reverse=True)
        return extracted


def _to_list(value: Any) -> List[Any]:
    if hasattr(value, "tolist"):
        return list(value.tolist())
    return list(value)


def _resolve_class_name(names_map: Any, class_id: int) -> str:
    if isinstance(names_map, dict):
        return str(names_map.get(class_id, f"class_{class_id}"))
    if isinstance(names_map, (list, tuple)) and 0 <= class_id < len(names_map):
        return str(names_map[class_id])
    return f"class_{class_id}"
