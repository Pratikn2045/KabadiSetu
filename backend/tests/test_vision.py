"""Tests for AI Vision YOLOv8 detector and FastAPI /api/v1/vision endpoints."""

import io
import sys
import time
import unittest
from pathlib import Path
from types import SimpleNamespace

from PIL import Image
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from ai_vision.src.detector import WasteDetectorConfig, WasteYoloDetector  # noqa: E402
from app.main import app  # noqa: E402
from app.services.vision_service import VisionService, get_vision_service  # noqa: E402


def _make_png_bytes(width: int = 320, height: int = 240) -> bytes:
    img = Image.new("RGB", (width, height), color=(23, 107, 69))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


class _FakeBoxes:
    def __init__(self, xyxy, conf, cls):
        self.xyxy = xyxy
        self.conf = conf
        self.cls = cls


class _FakeYoloModel:
    def __init__(self, boxes_data, names=None, delay_seconds: float = 0.0):
        self._boxes_data = boxes_data
        self.names = names or {0: "plastic", 1: "metal", 2: "paper"}
        self._delay = delay_seconds

    def predict(self, source, conf=0.5, verbose=False):
        if self._delay > 0:
            time.sleep(self._delay)
        if not self._boxes_data:
            return [SimpleNamespace(boxes=_FakeBoxes([], [], []), names=self.names)]
        xyxy = [d["xyxy"] for d in self._boxes_data]
        confs = [d["conf"] for d in self._boxes_data]
        clss = [d["cls"] for d in self._boxes_data]
        return [SimpleNamespace(boxes=_FakeBoxes(xyxy, confs, clss), names=self.names)]


class VisionEndpointTests(unittest.TestCase):
    def setUp(self) -> None:
        self.client = TestClient(app)
        app.dependency_overrides.clear()

    def tearDown(self) -> None:
        app.dependency_overrides.clear()

    def test_vision_status_reports_missing_weights(self):
        missing_detector = WasteYoloDetector(
            config=WasteDetectorConfig(model_path="ai_vision/models/does_not_exist.pt")
        )
        app.dependency_overrides[get_vision_service] = lambda: VisionService(
            detector=missing_detector
        )
        response = self.client.get("/api/v1/vision/status")
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertFalse(data["configured"])
        self.assertFalse(data["weights_present"])
        self.assertIn("AI model is not configured yet", data["message"])

    def test_detect_returns_503_when_weights_missing(self):
        missing_detector = WasteYoloDetector(
            config=WasteDetectorConfig(model_path="ai_vision/models/does_not_exist.pt")
        )
        app.dependency_overrides[get_vision_service] = lambda: VisionService(
            detector=missing_detector
        )
        png_bytes = _make_png_bytes()
        response = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("bottle.png", png_bytes, "image/png")},
        )
        self.assertEqual(response.status_code, 503)
        detail = response.json()["detail"]
        self.assertEqual(detail["error_code"], "model_not_configured")
        self.assertIn("AI model is not configured yet", detail["message"])

    def test_real_trained_model_loads_and_infers(self):
        weights = REPO_ROOT / "ai_vision" / "models" / "best.pt"
        if not weights.is_file():
            self.skipTest("Trained weights ai_vision/models/best.pt not present.")

        status_resp = self.client.get("/api/v1/vision/status")
        self.assertEqual(status_resp.status_code, 200)
        st = status_resp.json()
        self.assertTrue(st["configured"])
        self.assertTrue(st["weights_present"])
        self.assertTrue(st["runtime_available"])

        test_images_dir = REPO_ROOT / "ai_vision" / "dataset" / "images" / "test"
        sample_images = sorted(test_images_dir.glob("*")) if test_images_dir.is_dir() else []
        payload_bytes = sample_images[0].read_bytes() if sample_images else _make_png_bytes()
        fname = sample_images[0].name if sample_images else "sample.png"
        mime = "image/jpeg" if fname.lower().endswith((".jpg", ".jpeg")) else "image/png"

        detect_resp = self.client.post(
            "/api/v1/vision/detect",
            files={"file": (fname, payload_bytes, mime)},
        )
        self.assertEqual(detect_resp.status_code, 200)
        body = detect_resp.json()
        self.assertTrue(body["success"])
        self.assertEqual(body["model"], "best.pt")
        self.assertGreater(body["image_width"], 0)
        self.assertGreater(body["image_height"], 0)

    def test_detect_rejects_corrupt_and_unsupported_files(self):
        # Unsupported MIME type
        res_mime = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("notes.txt", b"hello world", "text/plain")},
        )
        self.assertEqual(res_mime.status_code, 415)

        # Corrupt bytes disguised as image/png
        res_corrupt = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("broken.png", b"not-a-real-png", "image/png")},
        )
        self.assertEqual(res_corrupt.status_code, 400)
        self.assertEqual(res_corrupt.json()["detail"]["error_code"], "invalid_image")

    def test_detect_rejects_oversized_upload(self):
        # Configure a small limit detector while testing upload bound directly
        oversized = b"\x89PNG\r\n\x1a\n" + (b"0" * (10 * 1024 * 1024 + 32))
        response = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("huge.png", oversized, "image/png")},
        )
        self.assertEqual(response.status_code, 413)
        self.assertEqual(response.json()["detail"]["error_code"], "payload_too_large")

    def test_detect_multiple_detections_with_bounding_boxes(self):
        fake_model = _FakeYoloModel(
            boxes_data=[
                {"xyxy": [10.0, 20.0, 120.0, 200.0], "conf": 0.78, "cls": 1},
                {"xyxy": [140.0, 30.0, 290.0, 210.0], "conf": 0.93, "cls": 0},
            ]
        )
        detector = WasteYoloDetector(model_loader=lambda _: fake_model)
        app.dependency_overrides[get_vision_service] = lambda: VisionService(
            detector=detector
        )

        png_bytes = _make_png_bytes(width=320, height=240)
        response = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("mixed.png", png_bytes, "image/png")},
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertTrue(data["success"])
        self.assertEqual(data["detection_count"], 2)
        self.assertEqual(data["image_width"], 320)
        self.assertEqual(data["image_height"], 240)
        # Sorted highest confidence first
        self.assertEqual(data["detections"][0]["class_name"], "plastic")
        self.assertAlmostEqual(data["detections"][0]["confidence"], 0.93)
        self.assertEqual(
            data["detections"][0]["bbox"],
            {"x1": 140.0, "y1": 30.0, "x2": 290.0, "y2": 210.0},
        )
        self.assertEqual(data["detections"][1]["class_name"], "metal")

    def test_detect_handles_zero_detections(self):
        fake_model = _FakeYoloModel(boxes_data=[])
        detector = WasteYoloDetector(model_loader=lambda _: fake_model)
        app.dependency_overrides[get_vision_service] = lambda: VisionService(
            detector=detector
        )

        png_bytes = _make_png_bytes()
        response = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("empty_desk.png", png_bytes, "image/png")},
        )
        self.assertEqual(response.status_code, 200)
        data = response.json()
        self.assertTrue(data["success"])
        self.assertEqual(data["detection_count"], 0)
        self.assertEqual(data["detections"], [])

    def test_detect_handles_inference_timeout(self):
        slow_model = _FakeYoloModel(boxes_data=[], delay_seconds=0.25)
        detector = WasteYoloDetector(
            config=WasteDetectorConfig(),
            model_loader=lambda _: slow_model,
        )
        app.dependency_overrides[get_vision_service] = lambda: VisionService(
            detector=detector,
            timeout_seconds=0.05,
        )

        png_bytes = _make_png_bytes()
        response = self.client.post(
            "/api/v1/vision/detect",
            files={"file": ("slow.png", png_bytes, "image/png")},
        )
        self.assertEqual(response.status_code, 504)
        self.assertEqual(response.json()["detail"]["error_code"], "inference_timeout")


if __name__ == "__main__":
    unittest.main()
