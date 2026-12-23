"""Phase 3 AI verification tests: Vision dataset/model loading, Kabadi AI LLM, RAG, multilingual, streaming."""

from __future__ import annotations

import io
import json
import sys
import urllib.error
from pathlib import Path
from types import SimpleNamespace
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from ai_vision.src.detector import (  # noqa: E402
    ModelNotConfiguredError,
    WasteDetectorConfig,
    WasteYoloDetector,
)
from ai_vision.src.prepare_dataset import map_source_label, prepare_coco_to_yolo  # noqa: E402
from ai_vision.src.train import evaluate_yolo_model, validate_yolo_dataset  # noqa: E402
from app.core.config import settings  # noqa: E402
from app.core.rate_limit import rate_limiter  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.services.vision_service import VisionService, get_vision_service  # noqa: E402
from kabadi_ai.src.assistant import (  # noqa: E402
    KabadiAiConfig,
    KabadiAiService,
    is_valid_api_key,
)


def _png_bytes(width: int = 120, height: int = 90) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (width, height), color=(30, 120, 60)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def ai_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "phase3_ai.db"
    engine = build_engine(f"sqlite:///{db_path.as_posix()}")
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    Base.metadata.create_all(bind=engine)

    def _override_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_db
    try:
        with TestClient(app) as client:
            yield client
    finally:
        app.dependency_overrides.clear()
        rate_limiter.reset()
        engine.dispose()


def test_dataset_validation_checks_corrupt_images_and_class_balance(tmp_path: Path):
    ds = tmp_path / "dataset"
    for split in ("train", "val"):
        (ds / "images" / split).mkdir(parents=True)
        (ds / "labels" / split).mkdir(parents=True)

    Image.new("RGB", (64, 64)).save(ds / "images" / "train" / "img1.png")
    (ds / "labels" / "train" / "img1.txt").write_text("0 0.5 0.5 0.4 0.4\n", encoding="utf-8")
    Image.new("RGB", (64, 64)).save(ds / "images" / "val" / "img2.png")
    (ds / "labels" / "val" / "img2.txt").write_text("1 0.5 0.5 0.3 0.3\n", encoding="utf-8")
    (ds / "data.yaml").write_text("nc: 6\nnames:\n  0: plastic\n  1: paper\n  2: glass\n  3: metal\n  4: ewaste\n  5: organic\n", encoding="utf-8")

    report = validate_yolo_dataset(ds)
    assert report.valid is True
    assert report.class_counts["plastic"] == 1
    assert report.class_counts["paper"] == 1
    assert any("zero annotations" in w for w in report.warnings)

    # Corrupt image rejected cleanly
    (ds / "images" / "val" / "bad.jpg").write_bytes(b"not-an-image")
    bad_report = validate_yolo_dataset(ds)
    assert bad_report.valid is False
    assert any("Corrupt or unreadable image file" in err for err in bad_report.errors)

    with pytest.raises(FileNotFoundError):
        evaluate_yolo_model(weights_path=tmp_path / "missing.pt", dataset_dir=ds)


def test_vision_detector_missing_weights_and_authenticated_scan_persistence(
    ai_client: TestClient,
    tmp_path: Path,
):
    missing_detector = WasteYoloDetector(
        config=WasteDetectorConfig(model_path=str(tmp_path / "missing_best.pt"))
    )
    assert missing_detector.get_status()["configured"] is False
    with pytest.raises(ModelNotConfiguredError):
        missing_detector.predict(_png_bytes())

    # Register & authenticate household, attach simulated loaded weights file to verify persistence
    reg = ai_client.post(
        "/api/v1/auth/register",
        json={
            "full_name": "Vision Scanner",
            "email": "vision.p3@example.com",
            "password": "KabadiPassphrase2026!",
            "role": "household",
        },
    )
    assert reg.status_code == 201
    hdr = {"Authorization": f"Bearer {reg.json()['access_token']}"}

    class _Boxes:
        xyxy = [[5.0, 10.0, 80.0, 70.0], [15.0, 20.0, 100.0, 85.0]]
        conf = [0.92, 0.81]
        cls = [0, 3]

    class _Model:
        names = {0: "plastic", 3: "metal"}

        def predict(self, source, conf=0.5, verbose=False):
            return [SimpleNamespace(boxes=_Boxes(), names=self.names)]

    weights = tmp_path / "best.pt"
    weights.write_bytes(b"weights")
    detector = WasteYoloDetector(
        config=WasteDetectorConfig(model_path=str(weights)),
        model_loader=lambda _p: _Model(),
    )
    assert detector.get_status()["weights_present"] is True
    app.dependency_overrides[get_vision_service] = lambda: VisionService(detector=detector)

    detect_resp = ai_client.post(
        "/api/v1/vision/detect",
        headers=hdr,
        files={"file": ("multi.png", _png_bytes(), "image/png")},
    )
    assert detect_resp.status_code == 200
    body = detect_resp.json()
    assert body["detection_count"] == 2
    assert body["scan_id"] is not None

    scans_resp = ai_client.get("/api/v1/vision/scans", headers=hdr)
    assert scans_resp.status_code == 200
    scans = scans_resp.json()
    assert len(scans) == 1
    assert scans[0]["id"] == body["scan_id"]
    assert scans[0]["primary_category"] == "plastic"
    assert scans[0]["detection_count"] == 2


def test_kabadi_ai_api_key_validation_and_rag_fallback(monkeypatch):
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)

    assert is_valid_api_key("your_openai_api_key_here") is False
    assert is_valid_api_key("<OPENAI_API_KEY>") is False
    assert is_valid_api_key("short") is False
    assert is_valid_api_key("sk-live-valid-example-123456") is True

    svc = KabadiAiService(
        config=KabadiAiConfig(
            provider="openai",
            openai_api_key="your_openai_key_placeholder",
        )
    )
    st = svc.get_status()
    assert st["llm_configured"] is False
    assert st["provider_validation_error"] is not None

    # Multilingual RAG retrieval without LLM key
    for lang, query in [
        ("en", "How to rinse plastic bottles?"),
        ("hi", "प्लास्टिक बोतल कैसे तैयार करें?"),
        ("mr", "प्लास्टिक बाटल्या कशा तयार कराव्यात?"),
    ]:
        res = svc.ask(query, language=lang)
        assert res["mode"] == "retrieval_only"
        assert res["llm_configured"] is False
        assert res["language"] == lang
        assert len(res["citations"]) >= 1


def test_kabadi_ai_openai_context_and_error_fallback(
    ai_client: TestClient,
    monkeypatch,
):
    captured_payloads = []

    class _FakeOpenAiResp:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self) -> bytes:
            return json.dumps(
                {
                    "choices": [
                        {"message": {"content": "Yes, crush PET bottles dry after rinsing."}}
                    ]
                }
            ).encode("utf-8")

    def _fake_urlopen(req, timeout=15):
        captured_payloads.append(json.loads(req.data.decode("utf-8")))
        return _FakeOpenAiResp()

    monkeypatch.setattr("urllib.request.urlopen", _fake_urlopen)
    monkeypatch.setattr(settings, "KABADI_AI_PROVIDER", "openai")
    monkeypatch.setattr(settings, "OPENAI_API_KEY", "sk-test-valid-secret-12345")
    monkeypatch.setattr(settings, "OPENAI_MODEL", "gpt-4o-mini")
    monkeypatch.setattr("kabadi_ai.src.assistant.OpenAI", None)

    resp = ai_client.post(
        "/api/v1/kabadi-ai/ask",
        json={
            "question": "Should I crush them?",
            "language": "en",
            "history": [
                {"role": "user", "content": "I have 10 PET bottles."},
                {"role": "assistant", "content": "Empty and rinse them first."},
            ],
        },
    )
    assert resp.status_code == 200
    data = resp.json()
    assert data["mode"] == "live_llm_rag"
    assert data["llm_configured"] is True
    assert data["provider"] == "openai"
    assert data["model"] == "gpt-4o-mini"
    assert data["history_turns_used"] == 2
    assert "crush PET bottles" in data["answer"]
    assert any(m["content"] == "I have 10 PET bottles." for m in captured_payloads[0]["messages"])

    # Streaming SSE endpoint
    stream_resp = ai_client.post(
        "/api/v1/kabadi-ai/ask/stream",
        json={"question": "plastic", "language": "en"},
    )
    assert stream_resp.status_code == 200
    assert "event: chunk" in stream_resp.text
    assert "event: done" in stream_resp.text

    # Upstream 401 rejected API key triggers safe retrieval_fallback without leaking key
    def _fail_401(req, timeout=15):
        raise urllib.error.HTTPError(req.full_url, 401, "Unauthorized", None, None)

    monkeypatch.setattr("urllib.request.urlopen", _fail_401)
    fallback_resp = ai_client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "plastic", "language": "en"},
    )
    assert fallback_resp.status_code == 200
    fb = fallback_resp.json()
    assert fb["mode"] == "retrieval_fallback"
    assert fb["llm_configured"] is False
    assert "sk-test-valid-secret" not in fb["answer"]
    assert "HTTP 401" in fb["answer"]


def test_kabadi_ai_auto_language_identification():
    svc = KabadiAiService(config=KabadiAiConfig())
    en_res = svc.ask("How to prepare plastic bottles?", language="auto")
    hi_res = svc.ask("प्लास्टिक की बोतल कैसे तैयार करें?", language="auto")
    mr_res = svc.ask("प्लास्टिक बाटल्या कशा तयार कराव्यात?", language="auto")
    assert en_res["language"] == "en"
    assert hi_res["language"] == "hi"
    assert mr_res["language"] == "mr"


def test_coco_to_yolo_dataset_preparation_and_mapping(tmp_path: Path):
    assert map_source_label("Clear plastic bottle") == 0
    assert map_source_label("Corrugated carton") == 1
    assert map_source_label("Glass bottle") == 2
    assert map_source_label("Drink can") == 3
    assert map_source_label("Printed Circuit Board") == 4
    assert map_source_label("Food waste") == 5
    assert map_source_label("Cigarette") is None

    src_imgs = tmp_path / "src_imgs"
    src_imgs.mkdir()
    for idx in range(1, 5):
        Image.new("RGB", (200, 100), color=(20 * idx, 80, 120)).save(src_imgs / f"im_{idx}.jpg")

    coco_payload = {
        "categories": [
            {"id": 10, "name": "Clear plastic bottle"},
            {"id": 11, "name": "Corrugated carton"},
            {"id": 12, "name": "Drink can"},
            {"id": 13, "name": "Cigarette"},
        ],
        "images": [
            {"id": 1, "file_name": "im_1.jpg"},
            {"id": 2, "file_name": "im_2.jpg"},
            {"id": 3, "file_name": "im_3.jpg"},
            {"id": 4, "file_name": "im_4.jpg"},
        ],
        "annotations": [
            {"image_id": 1, "category_id": 10, "bbox": [10, 10, 60, 40]},
            {"image_id": 1, "category_id": 13, "bbox": [50, 50, 10, 10]},  # unmapped
            {"image_id": 2, "category_id": 11, "bbox": [20, 15, 80, 50]},
            {"image_id": 3, "category_id": 12, "bbox": [30, 20, 50, 40]},
            {"image_id": 4, "category_id": 10, "bbox": [5, 5, 100, 80]},
        ],
    }
    coco_json = tmp_path / "annotations.json"
    coco_json.write_text(json.dumps(coco_payload), encoding="utf-8")

    out_ds = tmp_path / "yolo_out"
    summary = prepare_coco_to_yolo(
        coco_json_path=coco_json,
        images_root=src_imgs,
        output_dataset_dir=out_ds,
        source_name="taco_subset",
        license_name="CC BY 4.0",
    )
    assert summary.images_written == 4
    assert summary.annotations_written == 4
    assert summary.annotations_unmapped == 1
    assert summary.unmapped_labels == {"Cigarette": 1}
    assert (out_ds / "dataset_manifest.json").is_file()

    report = validate_yolo_dataset(out_ds)
    assert report.valid is True
    assert report.train_images + report.val_images + report.test_images == 4


def test_kabadi_ai_upstream_timeout_and_429_fallback(
    ai_client: TestClient,
    monkeypatch,
):
    monkeypatch.setattr(settings, "KABADI_AI_PROVIDER", "openai")
    monkeypatch.setattr(settings, "OPENAI_API_KEY", "sk-test-valid-secret-12345")
    monkeypatch.setattr("kabadi_ai.src.assistant.OpenAI", None)

    def _timeout_urlopen(req, timeout=15):
        raise TimeoutError("timed out")

    monkeypatch.setattr("urllib.request.urlopen", _timeout_urlopen)
    r_to = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "plastic", "language": "hi"})
    assert r_to.status_code == 200
    assert r_to.json()["mode"] == "retrieval_fallback"
    assert "sk-test-valid-secret" not in r_to.json()["answer"]

    def _rate_429_urlopen(req, timeout=15):
        raise urllib.error.HTTPError(req.full_url, 429, "Too Many Requests", None, None)

    monkeypatch.setattr("urllib.request.urlopen", _rate_429_urlopen)
    r_429 = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "glass", "language": "mr"})
    assert r_429.status_code == 200
    assert r_429.json()["mode"] == "retrieval_fallback"
    assert r_429.json()["error_code"] == "rate_limited"
    assert "429" in r_429.json()["answer"]


def test_kabadi_ai_all_conversational_scenarios_context_and_honesty(
    ai_client: TestClient,
    monkeypatch,
):
    # Scenario 11: Missing API credentials (honest non-scripted behavior)
    monkeypatch.delenv("OPENAI_API_KEY", raising=False)
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    monkeypatch.setattr(settings, "KABADI_AI_PROVIDER", "auto")
    monkeypatch.setattr(settings, "OPENAI_API_KEY", "")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "")

    no_key_hello = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "Hello", "language": "auto"})
    assert no_key_hello.status_code == 200
    nk_h = no_key_hello.json()
    assert nk_h["mode"] == "retrieval_only"
    assert nk_h["llm_configured"] is False
    assert nk_h["error_code"] == "missing_credentials"
    assert "Plastic Preparation" not in nk_h["answer"]

    no_key_general = ai_client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "What is the boiling point of water?", "language": "auto"},
    ).json()
    assert no_key_general["mode"] == "retrieval_only"
    assert no_key_general["llm_configured"] is False
    assert "Plastic Preparation" not in no_key_general["answer"]

    # Verified KabadiSetu domain retrieval works even without LLM key
    no_key_dna = ai_client.post(
        "/api/v1/kabadi-ai/ask",
        json={"question": "What is ScrapDNA?", "language": "auto"},
    ).json()
    assert no_key_dna["mode"] == "retrieval_only"
    assert any("scrap_dna" in c["source"] for c in no_key_dna["citations"])

    # Live Gemini provider path: verify 10+ distinct conversational & follow-up scenarios + multilingual
    captured_gemini_payloads = []

    class _FakeGeminiResp:
        def __init__(self, text: str):
            self._text = text

        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def read(self) -> bytes:
            return json.dumps(
                {"candidates": [{"content": {"parts": [{"text": self._text}]}}]}
            ).encode("utf-8")

    captured_gemini_requests = []

    def _fake_gemini_urlopen(req, timeout=20):
        payload = json.loads(req.data.decode("utf-8"))
        captured_gemini_requests.append(
            {
                "url": req.full_url,
                "api_key_header": req.get_header("X-goog-api-key"),
                "payload": payload,
            }
        )
        captured_gemini_payloads.append(payload)
        user_msg = payload["contents"][-1]["parts"][0]["text"].lower()
        history_text = " ".join(c["parts"][0]["text"].lower() for c in payload["contents"][:-1])

        if "hello" in user_msg:
            return _FakeGeminiResp("Hello! Welcome to KabadiSetu. How can I help you recycle or trade scrap today?")
        if "how are you" in user_msg:
            return _FakeGeminiResp("I am doing great, thank you for asking! Ready to help with pickups, recycling tips, or ScrapDNA.")
        if "what can you do" in user_msg:
            return _FakeGeminiResp("I can help households prep waste and schedule pickups, explain ScrapDNA, pooling, and auctions, and assist collectors in EN/HI/MR.")
        if "plastic recycling" in user_msg:
            return _FakeGeminiResp("Plastic recycling sorts PET (#1) and HDPE (#2), rinses food residue, and remolds clean polymers.")
        if "what about pet bottles" in user_msg and "plastic recycling" in history_text:
            return _FakeGeminiResp("PET (#1) water and soda bottles are top-demand recyclables when emptied, rinsed, and crushed.")
        if "what is scrapdna" in user_msg:
            return _FakeGeminiResp("ScrapDNA creates a signed digital QR material passport tracking custody from household pickup to recycler.")
        if "schedule a pickup" in user_msg:
            return _FakeGeminiResp("To schedule a pickup, scan or create a Waste Listing, compare collector offers, and accept one.")
        if "नमस्ते" in user_msg or "कैसे हैं" in user_msg:
            return _FakeGeminiResp("नमस्ते! मैं ठीक हूँ। कबाड़ीसेतु में प्लास्टिक और ई-कचरे को अलग रखने में मैं आपकी मदद कर सकता हूँ।")
        if "नमस्कार" in user_msg or "कसे आहात" in user_msg:
            return _FakeGeminiResp("नमस्कार! मी मजेत आहे. प्लास्टिक बाटल्या स्वच्छ धुवून कोरड्या ठेवल्यास चांगला दर मिळतो.")
        if "boiling point" in user_msg:
            return _FakeGeminiResp("Water boils at 100 degrees Celsius (212°F) at standard atmospheric pressure.")
        return _FakeGeminiResp("Sure — here is specific guidance based on your question.")

    monkeypatch.setattr("urllib.request.urlopen", _fake_gemini_urlopen)
    monkeypatch.setattr(settings, "KABADI_AI_PROVIDER", "gemini")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", "AIzaSyFakeValidGeminiKeyForUnitTest123")
    monkeypatch.setattr(settings, "GEMINI_MODEL", "gemini-3.5-flash-lite")

    status_resp = ai_client.get("/api/v1/kabadi-ai/status").json()
    assert status_resp["llm_configured"] is True
    assert status_resp["active_provider"] == "gemini"
    assert status_resp["active_model"] == "gemini-3.5-flash-lite"

    conversation = []
    prompts = [
        ("Hello", "en"),
        ("How are you?", "en"),
        ("What can you do?", "en"),
        ("What is plastic recycling?", "en"),
        ("What about PET bottles?", "en"),
        ("What is ScrapDNA?", "en"),
        ("How do I schedule a pickup?", "en"),
        ("नमस्कार, तुम्ही कसे आहात? मला प्लास्टिक बद्दल सांगा.", "mr"),
        ("नमस्ते, आप कैसे हैं? मुझे मदद चाहिए।", "hi"),
        ("What is the boiling point of water?", "en"),
    ]
    answers = []
    for q, expected_lang in prompts:
        r = ai_client.post(
            "/api/v1/kabadi-ai/ask",
            json={"question": q, "language": "auto", "history": conversation},
        )
        assert r.status_code == 200
        body = r.json()
        assert body["mode"] == "live_llm_rag"
        assert body["llm_configured"] is True
        assert body["provider"] == "gemini"
        assert body["model"] == "gemini-3.5-flash-lite"
        assert body["language"] == expected_lang
        answers.append(body["answer"])
        conversation.append({"role": "user", "content": q})
        conversation.append({"role": "assistant", "content": body["answer"]})

    assert len(set(answers)) == len(prompts)
    assert "PET (#1)" in answers[4]
    assert captured_gemini_payloads[4]["contents"][-2]["parts"][0]["text"].startswith("Plastic recycling sorts PET")

    # Verify official Gemini REST endpoint & header-based API key (no ?key= query parameter)
    assert captured_gemini_requests[0]["url"] == (
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
    )
    assert captured_gemini_requests[0]["api_key_header"] == "AIzaSyFakeValidGeminiKeyForUnitTest123"


def test_kabadi_ai_gemini_errors_timeout_invalid_key_and_rate_limit(
    ai_client: TestClient,
    monkeypatch,
):
    assert settings.GEMINI_MODEL == "gemini-3.5-flash-lite"
    secret_key = "AIzaSyFakeInvalidOrRateLimitedKey999"
    monkeypatch.setattr(settings, "KABADI_AI_PROVIDER", "gemini")
    monkeypatch.setattr(settings, "GEMINI_API_KEY", secret_key)
    monkeypatch.setattr(settings, "GEMINI_MODEL", "models/gemini-3.5-flash-lite")

    # Timeout
    monkeypatch.setattr(
        "urllib.request.urlopen",
        lambda req, timeout=20: (_ for _ in ()).throw(TimeoutError("Gemini timed out")),
    )
    res_timeout = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "What is ScrapDNA?", "language": "en"})
    assert res_timeout.status_code == 200
    t_body = res_timeout.json()
    assert t_body["mode"] == "retrieval_fallback"
    assert t_body["llm_configured"] is False
    assert t_body["error_code"] == "timeout"
    assert secret_key not in t_body["answer"]

    # Invalid API key (HTTP 400 / 403)
    def _bad_key(req, timeout=20):
        assert req.full_url == "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
        raise urllib.error.HTTPError(req.full_url, 400, "API key not valid", None, None)

    monkeypatch.setattr("urllib.request.urlopen", _bad_key)
    res_key = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "plastic", "language": "hi"}).json()
    assert res_key["mode"] == "retrieval_fallback"
    assert res_key["error_code"] == "auth_failed"
    assert secret_key not in res_key["answer"]

    # Rate limit (HTTP 429)
    def _rate_limit(req, timeout=20):
        raise urllib.error.HTTPError(req.full_url, 429, "Resource exhausted", None, None)

    monkeypatch.setattr("urllib.request.urlopen", _rate_limit)
    res_429 = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "paper", "language": "mr"}).json()
    assert res_429["mode"] == "retrieval_fallback"
    assert res_429["error_code"] == "rate_limited"
    assert "429" in res_429["answer"]
    assert secret_key not in res_429["answer"]

    # Retired model (HTTP 404)
    def _retired_model(req, timeout=20):
        raise urllib.error.HTTPError(req.full_url, 404, "Not Found", None, None)

    monkeypatch.setattr("urllib.request.urlopen", _retired_model)
    res_404 = ai_client.post("/api/v1/kabadi-ai/ask", json={"question": "plastic", "language": "en"}).json()
    assert res_404["mode"] == "retrieval_fallback"
    assert res_404["error_code"] == "model_not_found"
