"""Kabadi AI retrieval and LLM-backed conversational assistant (OpenAI + Gemini)."""

from __future__ import annotations

import json
import os
import re
import urllib.error
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Iterator, List, Optional

try:
    from openai import (  # type: ignore
        APIConnectionError as _OpenAIConnectionError,
        APIStatusError as _OpenAIStatusError,
        APITimeoutError as _OpenAITimeoutError,
        AuthenticationError as _OpenAIAuthError,
        OpenAI,
        RateLimitError as _OpenAIRateLimitError,
    )
except ImportError:
    OpenAI = None  # type: ignore
    _OpenAIConnectionError = None  # type: ignore
    _OpenAIStatusError = None  # type: ignore
    _OpenAITimeoutError = None  # type: ignore
    _OpenAIAuthError = None  # type: ignore
    _OpenAIRateLimitError = None  # type: ignore


@dataclass
class KnowledgeChunk:
    source: str
    title: str
    content: str
    language: str = "en"


@dataclass(frozen=True)
class KabadiAiConfig:
    """Server-side LLM provider configuration (never exposed to clients)."""

    provider: str = "auto"  # auto | openai | gemini
    openai_api_key: str = ""
    openai_model: str = "gpt-4o-mini"
    gemini_api_key: str = ""
    gemini_model: str = "gemini-3.5-flash-lite"
    timeout_seconds: float = 20.0


_PLACEHOLDER_KEY_TOKENS = (
    "your_openai",
    "your_gemini",
    "your-api-key",
    "replace_me",
    "changeme",
    "example_key",
    "sk-your",
    "aiza-your",
)


def is_valid_api_key(raw_key: Optional[str]) -> bool:
    """Rejects empty, bracketed, or obvious placeholder API keys."""
    cleaned = (raw_key or "").strip()
    if len(cleaned) < 8:
        return False
    if cleaned.startswith("<") and cleaned.endswith(">"):
        return False
    lowered = cleaned.lower()
    return not any(token in lowered for token in _PLACEHOLDER_KEY_TOKENS)


BUILTIN_KNOWLEDGE_CHUNKS: List[KnowledgeChunk] = [
    # English material recycling guides
    KnowledgeChunk(
        source="kabadisetu/guide/plastic",
        title="Plastic Preparation & Sorting",
        content=(
            "Empty liquids, rinse food-stained PET (#1) and HDPE (#2) containers, "
            "crush bottles to reduce volume, and store dry separately from wet waste."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/paper",
        title="Paper & Cardboard Recycling",
        content=(
            "Keep newspapers, books, and corrugated cardboard dry and flat. "
            "Food-soiled or oil-soaked paper cannot be pulped with dry paper scrap."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/metals",
        title="Metals (Iron, Aluminium, Copper)",
        content=(
            "Separate ferrous iron/steel from non-ferrous aluminium cans and copper wire "
            "because copper and aluminium carry distinct market rates per kilogram."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/ewaste",
        title="Electronic Waste & Batteries (Plastic vs. E-Waste)",
        content=(
            "Unlike household plastic bottles (PET/HDPE) that are rinsed and remolded, electronic waste "
            "(phones, chargers, circuit boards, cables, batteries) contains heavy metals, lithium cells, "
            "and mixed polymers/precious metals that require certified dismantling—never bin with regular plastic."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/glass",
        title="Glass Safety & Sorting",
        content=(
            "Rinse glass bottles cleanly, remove metal caps, keep unshattered when "
            "possible, and wrap broken pieces in thick newspaper labeled as broken glass."
        ),
        language="en",
    ),
    # English KabadiSetu platform workflows
    KnowledgeChunk(
        source="kabadisetu/features/overview",
        title="KabadiSetu Ecosystem Capabilities",
        content=(
            "KabadiSetu supports Households (AI waste scanning, indicative valuation, waste listings, "
            "pickup scheduling, ScrapDNA passports), Collectors (Business Hub ledger & stock, voice "
            "accounting, collective scrap pooling, worker safety & welfare), and Recyclers (verified "
            "facility profiles, sealed-bid scrap auctions, intake batch tracking)."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/pickup",
        title="Household Scrap Pickup Scheduling",
        content=(
            "A household can scan or select scrap materials in KabadiSetu, check Valuation for indicative "
            "rates, publish a Waste Listing with estimated weight and city/area, compare Kabadiwala offers, "
            "accept an offer to schedule pickup, and confirm physical handover & final weight."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/collector_livelihood",
        title="Improving Collector Earnings & Livelihood",
        content=(
            "Collectors can improve net margins by sorting clean higher-grade streams (e.g., separated PET, "
            "copper, clean cardboard), tracking purchase/sale expenses in the Collector Business Hub, "
            "joining Collective Scrap Pooling to reach bulk recycler thresholds, and using Net-Return "
            "Optimization to compare direct buyer rates versus sealed-bid auctions."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/pooling",
        title="Collective Scrap Pooling & Smart Matching",
        content=(
            "Collective Scrap Pooling lets verified collectors in a group combine compatible recyclable lots "
            "(matching material category, grade, quality, and unit) with explicit consent, preserved "
            "individual ownership shares, contributor commit approvals, and smart match recommendations."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/auctions",
        title="Individual & Collective Scrap Auctions",
        content=(
            "Sellers (households, collectors, or approved collective pools) set reserve price and closing time "
            "for scrap lots. Verified recyclers submit confidential sealed bids before closure; bids stay hidden "
            "until the auction closes, after which the seller reviews offers, selects an award winner, and tracks settlement."
        ),
        language="en",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/scrap_dna",
        title="ScrapDNA Digital Material Passport",
        content=(
            "ScrapDNA issues a tamper-evident digital passport with a signed QR code recording material "
            "category, weight, custody transfers (household pickup -> collector -> pooling -> auction -> "
            "recycler intake & processing stages), evidence files, and contributor provenance."
        ),
        language="en",
    ),
    # Hindi recycling & platform chunks
    KnowledgeChunk(
        source="kabadisetu/guide/hi/plastic",
        title="प्लास्टिक की तैयारी और छंटाई (Plastic)",
        content=(
            "प्लास्टिक की बोतलों (PET #1) और डिब्बों (HDPE #2) से तरल खाली करके हल्का धो लें, "
            "दबाकर सूखा रखें और गीले कचरे से अलग रखें।"
        ),
        language="hi",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/hi/paper",
        title="कागज और गत्ता रीसाइक्लिंग (Paper & Cardboard)",
        content=(
            "अखबार, किताबें और गत्ते (कार्डबोर्ड) को सूखा और समतल रखें। "
            "तेल या खाने से सना गीला कागज रीसाइक्लिंग में शामिल न करें।"
        ),
        language="hi",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/hi/metals",
        title="धातु स्क्रैप (लोहा, एल्युमिनियम, तांबा)",
        content=(
            "लोहा, स्टील, एल्युमिनियम के डिब्बे और तांबे के तार अलग-अलग रखें क्योंकि हर धातु का प्रति किलो भाव अलग होता है।"
        ),
        language="hi",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/hi/ewaste",
        title="ई-कचरा और बैटरियां (E-Waste vs Plastic)",
        content=(
            "पुराने फोन, चार्जर, केबल, सर्किट बोर्ड और बैटरियां सामान्य प्लास्टिक की तरह धोकर रीसायकल नहीं होतीं; "
            "इनमें लिथियम और भारी धातु होते हैं, इसलिए इन्हें सूखा रखकर केवल अधिकृत ई-वेस्ट रीसायकलर को दें।"
        ),
        language="hi",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/hi/glass",
        title="कांच की सुरक्षा और छंटाई (Glass)",
        content=(
            "कांच की बोतलों को धोकर ढक्कन अलग निकालें; टूटे कांच को मोटे अखबार में लपेटकर स्पष्ट लेबल लगाएं।"
        ),
        language="hi",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/hi/platform",
        title="कबाड़ीसेतु पिकअप, ScrapDNA, पूलिंग और नीलामी",
        content=(
            "परिवार ऐप में कचरा स्कैन कर लिस्टिंग बना सकते हैं, कबाड़ीवाले के ऑफर चुनकर पिकअप शेड्यूल कर सकते हैं। "
            "ScrapDNA हर लॉट का डिजिटल पासपोर्ट व कस्टडी इतिहास सुरक्षित रखता है। कबाड़ी कलेक्टर सामूहिक पूलिंग व "
            "सील्ड-बिड नीलामी से बेहतर शुद्ध आय पा सकते हैं।"
        ),
        language="hi",
    ),
    # Marathi recycling & platform chunks
    KnowledgeChunk(
        source="kabadisetu/guide/mr/plastic",
        title="प्लास्टिक स्वच्छता आणि वर्गीकरण (Plastic)",
        content=(
            "प्लास्टिक बाटल्या (PET #1) आणि डबे (HDPE #2) रिकामे करून स्वच्छ धुवा, "
            "चिरडून कोरड्या कचऱ्यात ओल्या कचऱ्यापासून वेगळे ठेवा."
        ),
        language="mr",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/mr/paper",
        title="कागद आणि पुठ्ठा पुनर्वापर (Paper & Cardboard)",
        content=(
            "जुनी वर्तमानपत्रे, वह्या आणि पुठ्ठ्याचे खोके कोरडे व सपाट ठेवा. "
            "ओला किंवा तेलकट कागद स्वच्छ कागदात मिसळू नका."
        ),
        language="mr",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/mr/metals",
        title="धातू भंगार (लोखंड, ॲल्युमिनियम, तांबे)",
        content=(
            "लोखंड, स्टील, ॲल्युमिनियम डबे आणि तांब्याच्या तारा वेगळ्या करा कारण प्रत्येक धातूचा दर वेगळा असतो."
        ),
        language="mr",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/mr/ewaste",
        title="ई-कचरा आणि बॅटरी (E-Waste vs Plastic)",
        content=(
            "मोबाईल, चार्जर, केबल्स, सर्किट बोर्ड आणि बॅटरी घरगुती प्लास्टिकप्रमाणे धुवून पुनर्वापर करता येत नाहीत; "
            "त्यात बॅटरी रसायने व धातू असतात, म्हणून त्या कोरड्या ठेवून अधिकृत ई-वेस्ट रीसायकलरकडेच द्या."
        ),
        language="mr",
    ),
    KnowledgeChunk(
        source="kabadisetu/guide/mr/glass",
        title="काच हाताळणी आणि सुरक्षा (Glass)",
        content=(
            "काचेच्या बाटल्या धुवून धातूची झाकणे वेगळी करा; तुटलेली काच जाड वर्तमानपत्रात गुंडाळून स्पष्ट नाव लिहा."
        ),
        language="mr",
    ),
    KnowledgeChunk(
        source="kabadisetu/features/mr/platform",
        title="कबाडीसेतू पिकअप, ScrapDNA, पूलिंग आणि लिलाव",
        content=(
            "घरगुती वापरकर्ते कचरा स्कॅन करून लिस्टिंग टाकू शकतात व कबाडी ऑफर स्वीकारून पिकअप ठरवू शकतात. "
            "ScrapDNA प्रत्येक मालाचा QR डिजिटल पासपोर्ट ठेवतो. कबाडी कामगार सामूहिक पूलिंग व सील्ड-बिड "
            "लिलावातून चांगली कमाई करू शकतात."
        ),
        language="mr",
    ),
]


SUPPORTED_LANGUAGES = {"en", "hi", "mr"}

_MARATHI_MARKERS = (
    "आहे",
    "आहेत",
    "आहात",
    "नाही",
    "नाहीत",
    "तुम्ही",
    "मला",
    "माझ्याकडे",
    "सांगा",
    "कसा",
    "कसे",
    "कशा",
    "कशी",
    "करावे",
    "कराव्यात",
    "करू",
    "पुठ्ठा",
    "बाटल्या",
    "कचऱ्या",
    "ठेवा",
    "वेगळे",
    "वेगळी",
    "भंगार",
    "काय",
    "येते",
    "येतो",
    "पुनर्वापर",
    "म्हणजे",
    "मिळेल",
    "शिल्लक",
    "नोंदवा",
    "शकता",
    "नमस्कार",
)


def detect_question_language(text: str) -> str:
    """Identifies English ('en'), Hindi ('hi'), or Marathi ('mr') from script and markers."""
    if not re.search(r"[\u0900-\u097F]", text or ""):
        return "en"
    for marker in _MARATHI_MARKERS:
        if marker in text:
            return "mr"
    return "hi"


def _normalize_language(
    language: Optional[str],
    question: Optional[str] = None,
    history: Optional[List[Dict[str, str]]] = None,
) -> str:
    cleaned = (language or "auto").strip().lower()
    if question and re.search(r"[\u0900-\u097F]", question):
        return detect_question_language(question)
    if cleaned == "auto":
        if question:
            detected = detect_question_language(question)
            if detected != "en":
                return detected
        # Preserve prior Devanagari session language only for non-alphabetic follow-ups (numbers/symbols).
        if history and not re.search(r"[a-zA-Z]{2,}", question or ""):
            for turn in reversed(history):
                if turn.get("role") == "user":
                    prev_detected = detect_question_language(turn.get("content", ""))
                    if prev_detected != "en":
                        return prev_detected
                    break
        return "en"
    if cleaned.startswith("hi"):
        return "hi"
    if cleaned.startswith("mr"):
        return "mr"
    return cleaned if cleaned in SUPPORTED_LANGUAGES else "en"


def _tokenize(text: str) -> set[str]:
    return {t for t in re.findall(r"[a-z0-9\u0900-\u097F]+", text.lower()) if len(t) >= 2}


class KabadiAiService:
    """Indexes repository documentation + domain guides and integrates server-side LLMs."""

    def __init__(
        self,
        project_root: Optional[Path] = None,
        config: Optional[KabadiAiConfig] = None,
    ) -> None:
        self.project_root = project_root or Path(__file__).resolve().parents[2]
        self._explicit_config = config
        self.chunks: List[KnowledgeChunk] = list(BUILTIN_KNOWLEDGE_CHUNKS)
        self._load_markdown_docs()

    def _effective_config(self) -> KabadiAiConfig:
        base = self._explicit_config
        provider = os.getenv("KABADI_AI_PROVIDER", base.provider if base else "auto").strip().lower()
        openai_key = os.getenv("OPENAI_API_KEY", base.openai_api_key if base else "").strip()
        openai_model = os.getenv(
            "KABADI_AI_MODEL",
            os.getenv("OPENAI_MODEL", base.openai_model if base else "gpt-4o-mini"),
        ).strip()
        gemini_key = os.getenv("GEMINI_API_KEY", base.gemini_api_key if base else "").strip()
        raw_gemini_model = os.getenv(
            "GEMINI_MODEL", base.gemini_model if base else "gemini-3.5-flash-lite"
        ).strip()
        gemini_model = raw_gemini_model.removeprefix("models/").strip() or "gemini-3.5-flash-lite"
        return KabadiAiConfig(
            provider=provider or "auto",
            openai_api_key=openai_key,
            openai_model=openai_model or "gpt-4o-mini",
            gemini_api_key=gemini_key,
            gemini_model=gemini_model,
            timeout_seconds=base.timeout_seconds if base else 20.0,
        )

    def _load_markdown_docs(self) -> None:
        doc_candidates: List[Path] = []
        for rel in ("SYSTEM_ARCHITECTURE.md", "README.md"):
            p = self.project_root / rel
            if p.is_file():
                doc_candidates.append(p)
        docs_dir = self.project_root / "docs"
        if docs_dir.is_dir():
            doc_candidates.extend(sorted(docs_dir.glob("*.md")))

        for doc_path in doc_candidates:
            try:
                text = doc_path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            paragraphs = [p.strip() for p in text.split("\n\n") if len(p.strip()) >= 40]
            rel_source = str(doc_path.relative_to(self.project_root)).replace("\\", "/")
            for idx, para in enumerate(paragraphs[:20]):
                self.chunks.append(
                    KnowledgeChunk(
                        source=f"{rel_source}#p{idx + 1}",
                        title=doc_path.stem,
                        content=para[:500],
                    )
                )

    @property
    def openai_key_present(self) -> bool:
        return is_valid_api_key(self._effective_config().openai_api_key)

    @property
    def gemini_key_present(self) -> bool:
        return is_valid_api_key(self._effective_config().gemini_api_key)

    @property
    def openai_package_available(self) -> bool:
        return OpenAI is not None

    @property
    def active_provider(self) -> Optional[str]:
        preferred = self._effective_config().provider
        openai_ready = self.openai_key_present
        gemini_ready = self.gemini_key_present

        if preferred == "openai":
            return "openai" if openai_ready else None
        if preferred == "gemini":
            return "gemini" if gemini_ready else None
        if openai_ready:
            return "openai"
        if gemini_ready:
            return "gemini"
        return None

    @property
    def active_model(self) -> Optional[str]:
        cfg = self._effective_config()
        provider = self.active_provider
        if provider == "openai":
            return cfg.openai_model
        if provider == "gemini":
            return cfg.gemini_model
        return None

    @property
    def llm_configured(self) -> bool:
        return self.active_provider is not None

    def get_status(self) -> dict:
        cfg = self._effective_config()
        provider = self.active_provider
        validation_error: Optional[str] = None
        if cfg.provider == "openai" and not self.openai_key_present:
            validation_error = "KABADI_AI_PROVIDER=openai requires a valid OPENAI_API_KEY."
        elif cfg.provider == "gemini" and not self.gemini_key_present:
            validation_error = "KABADI_AI_PROVIDER=gemini requires a valid GEMINI_API_KEY."
        elif cfg.openai_api_key and not self.openai_key_present:
            validation_error = "OPENAI_API_KEY appears malformed or is a placeholder."
        elif cfg.gemini_api_key and not self.gemini_key_present:
            validation_error = "GEMINI_API_KEY appears malformed or is a placeholder."
        elif provider == "gemini" and cfg.gemini_model == "gemini-2.0-flash":
            validation_error = (
                "Configured GEMINI_MODEL 'gemini-2.0-flash' has been shut down; "
                "set GEMINI_MODEL=gemini-3.5-flash-lite on the backend."
            )

        return {
            "module": "Kabadi AI & Document Retrieval",
            "status": "ready" if self.llm_configured else "retrieval_only",
            "mode": "live_llm_rag" if self.llm_configured else "retrieval_only",
            "llm_configured": self.llm_configured,
            "active_provider": provider,
            "active_model": self.active_model,
            "configured_provider_preference": cfg.provider,
            "openai_package_available": self.openai_package_available,
            "openai_key_configured": self.openai_key_present,
            "gemini_key_configured": self.gemini_key_present,
            "provider_validation_error": validation_error,
            "streaming_supported": True,
            "retrieval_indexed_chunks": len(self.chunks),
            "supported_languages": ["en", "hi", "mr"],
            "message": (
                f"Live LLM ({provider} / {self.active_model}) + document retrieval ready."
                if self.llm_configured
                else validation_error
                or "Document retrieval ready; set a valid OPENAI_API_KEY or GEMINI_API_KEY on the backend to enable live generative LLM responses."
            ),
        }

    def retrieve(
        self,
        query: str,
        top_k: int = 3,
        language: str = "en",
        history: Optional[List[Dict[str, str]]] = None,
    ) -> List[KnowledgeChunk]:
        lang = _normalize_language(language, question=query, history=history)
        q_tokens = _tokenize(query)
        history_tokens: set[str] = set()
        if history:
            recent_user_turns = [t["content"] for t in history if t.get("role") == "user"][-2:]
            for ut in recent_user_turns:
                history_tokens |= _tokenize(ut)

        lang_chunks = [c for c in self.chunks if c.language == lang]
        if not q_tokens and not history_tokens:
            return []

        scored: List[tuple[int, KnowledgeChunk]] = []
        for chunk in self.chunks:
            chunk_tokens = _tokenize(f"{chunk.title} {chunk.content}")
            direct_overlap = len(q_tokens & chunk_tokens)
            hist_overlap = len(history_tokens & chunk_tokens)
            total_score = direct_overlap * 10 + hist_overlap * 3
            if total_score > 0:
                lang_bonus = 4 if chunk.language == lang else 0
                scored.append((total_score + lang_bonus, chunk))

        if not scored:
            return []

        scored.sort(key=lambda item: item[0], reverse=True)
        return [c for _, c in scored[:top_k]]

    @staticmethod
    def _sanitize_history(history: Optional[List[Dict[str, str]]]) -> List[Dict[str, str]]:
        if not history:
            return []
        cleaned: List[Dict[str, str]] = []
        for item in history[-12:]:
            if not isinstance(item, dict):
                continue
            role = str(item.get("role", "")).strip().lower()
            content = str(item.get("content", "")).strip()
            if role in {"user", "assistant"} and content:
                cleaned.append({"role": role, "content": content[:1200]})
        return cleaned

    def _generate_with_provider(
        self,
        *,
        provider: str,
        question: str,
        language: str,
        context_block: str,
        history: Optional[List[Dict[str, str]]] = None,
    ) -> str:
        cfg = self._effective_config()
        lang_label = {"en": "English", "hi": "Hindi", "mr": "Marathi"}.get(language, "English")
        system_prompt = (
            f"You are Kabadi AI, the friendly, knowledgeable conversational assistant for KabadiSetu "
            f"(an AI-powered digital recycling ecosystem for Households, Collectors/Kabadiwalas, Recyclers, and Admins).\n"
            f"Instructions:\n"
            f"- Respond naturally and conversationally in {lang_label} (code: '{language}'). "
            f"Handle greetings warmly, answer follow-ups directly using the conversation history, and answer harmless general questions briefly and accurately.\n"
            f"- Use the provided KabadiSetu Retrieval Context when relevant to explain KabadiSetu features "
            f"(ScrapDNA, Collective Scrap Pooling, Scrap Auctions, Pickup Scheduling, Collector Business Hub, AI Scan, Valuation, Worker Welfare) "
            f"and practical recycling guidance.\n"
            f"- Strict honesty rules: NEVER invent or guess live scrap market prices, government welfare schemes or eligibility, "
            f"live recycler availability, pickup availability, or user account/transaction metrics. Tell users to open the relevant "
            f"live KabadiSetu screen (Valuation, Recyclers, Pickups, Collector Business Hub, or Worker Welfare) for verified live records. "
            f"If you are uncertain or lack reliable facts, state that honestly."
        )
        safe_history = self._sanitize_history(history)
        user_prompt = (
            f"Retrieved KabadiSetu Context:\n{context_block}\n\nUser Message: {question}"
            if context_block.strip()
            else question
        )

        if provider == "openai":
            messages = [{"role": "system", "content": system_prompt}, *safe_history, {"role": "user", "content": user_prompt}]
            if OpenAI is not None:
                client = OpenAI(api_key=cfg.openai_api_key, timeout=cfg.timeout_seconds)
                completion = client.chat.completions.create(
                    model=cfg.openai_model,
                    messages=messages,
                    temperature=0.45,
                    max_tokens=700,
                )
                return (completion.choices[0].message.content or "").strip()

            req = urllib.request.Request(
                "https://api.openai.com/v1/chat/completions",
                data=json.dumps(
                    {
                        "model": cfg.openai_model,
                        "messages": messages,
                        "temperature": 0.45,
                        "max_tokens": 700,
                    }
                ).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "Authorization": f"Bearer {cfg.openai_api_key}",
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=cfg.timeout_seconds) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            choices = data.get("choices") or []
            if not choices:
                raise RuntimeError("OpenAI API returned no completion choices.")
            return (choices[0].get("message", {}).get("content") or "").strip()

        if provider == "gemini":
            contents = [
                {
                    "role": "model" if turn["role"] == "assistant" else "user",
                    "parts": [{"text": turn["content"]}],
                }
                for turn in safe_history
            ]
            contents.append({"role": "user", "parts": [{"text": user_prompt}]})
            model_id = cfg.gemini_model.removeprefix("models/").strip() or "gemini-3.5-flash-lite"
            url = (
                f"https://generativelanguage.googleapis.com/v1beta/models/"
                f"{model_id}:generateContent"
            )
            req = urllib.request.Request(
                url,
                data=json.dumps(
                    {
                        "system_instruction": {"parts": [{"text": system_prompt}]},
                        "contents": contents,
                        "generationConfig": {"temperature": 0.45, "maxOutputTokens": 1024},
                    }
                ).encode("utf-8"),
                headers={
                    "Content-Type": "application/json",
                    "x-goog-api-key": cfg.gemini_api_key,
                },
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=cfg.timeout_seconds) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            candidates = data.get("candidates") or []
            if not candidates:
                raise RuntimeError("Gemini API returned no candidates.")
            parts = candidates[0].get("content", {}).get("parts") or []
            return "".join(p.get("text", "") for p in parts).strip()

        raise RuntimeError(f"Unsupported LLM provider '{provider}'.")

    @staticmethod
    def _classify_error(exc: Exception) -> tuple[str, str]:
        if _OpenAIAuthError is not None and isinstance(exc, _OpenAIAuthError):
            return ("auth_failed", "Upstream OpenAI provider rejected API credentials (HTTP 401).")
        if _OpenAIRateLimitError is not None and isinstance(exc, _OpenAIRateLimitError):
            return ("rate_limited", "Upstream LLM rate limit reached (HTTP 429).")
        if _OpenAITimeoutError is not None and isinstance(exc, _OpenAITimeoutError):
            return ("timeout", "Upstream LLM request timed out.")
        if _OpenAIConnectionError is not None and isinstance(exc, _OpenAIConnectionError):
            return ("upstream_error", "Upstream LLM connection failed.")
        if _OpenAIStatusError is not None and isinstance(exc, _OpenAIStatusError):
            code = getattr(exc, "status_code", 502)
            return ("upstream_error", f"Upstream OpenAI API error (HTTP {code}).")

        if isinstance(exc, urllib.error.HTTPError):
            if exc.code in (400, 401, 403):
                return ("auth_failed", f"Upstream provider rejected request or API credentials (HTTP {exc.code}).")
            if exc.code == 404:
                return ("model_not_found", "Configured upstream LLM model was not found or has been retired (HTTP 404).")
            if exc.code == 429:
                return ("rate_limited", "Upstream LLM rate limit reached (HTTP 429).")
            return ("upstream_error", f"Upstream LLM HTTP error ({exc.code}).")
        if isinstance(exc, (TimeoutError, urllib.error.URLError)):
            return ("timeout", "Upstream LLM network error or request timeout.")
        return ("upstream_error", "Upstream LLM service error.")

    def ask(
        self,
        question: str,
        language: str = "en",
        history: Optional[List[Dict[str, str]]] = None,
    ) -> dict:
        safe_history = self._sanitize_history(history)
        lang = _normalize_language(language, question=question, history=safe_history)
        matches = self.retrieve(question, top_k=3, language=lang, history=safe_history)
        citations = [
            {"source": m.source, "title": m.title, "excerpt": m.content}
            for m in matches
        ]

        provider = self.active_provider
        model_name = self.active_model
        if provider is not None:
            context_block = "\n\n".join(
                f"[{m.source}] {m.title}: {m.content}" for m in matches
            )
            try:
                answer_text = self._generate_with_provider(
                    provider=provider,
                    question=question,
                    language=lang,
                    context_block=context_block,
                    history=safe_history,
                )
                return {
                    "answer": answer_text,
                    "mode": "live_llm_rag",
                    "llm_configured": True,
                    "provider": provider,
                    "model": model_name,
                    "language": lang,
                    "history_turns_used": len(safe_history),
                    "citations": citations,
                    "error_code": None,
                    "error_detail": None,
                }
            except Exception as exc:
                err_code, err_msg = self._classify_error(exc)
                return {
                    "answer": self._format_retrieval_answer(
                        matches,
                        language=lang,
                        note=f"{err_msg} Showing retrieved recycling documentation.",
                    ),
                    "mode": "retrieval_fallback",
                    "llm_configured": False,
                    "provider": provider,
                    "model": model_name,
                    "language": lang,
                    "history_turns_used": len(safe_history),
                    "citations": citations,
                    "error_code": err_code,
                    "error_detail": err_msg,
                }

        retrieval_notes = {
            "en": (
                "Live conversational AI is currently unavailable because neither OPENAI_API_KEY nor "
                "GEMINI_API_KEY is configured on the backend."
            ),
            "hi": (
                "लाइव संवादात्मक AI अभी उपलब्ध नहीं है क्योंकि बैकएंड पर OPENAI_API_KEY या "
                "GEMINI_API_KEY कॉन्फ़िगर नहीं है।"
            ),
            "mr": (
                "लाइव्ह संवादात्मक AI सध्या उपलब्ध नाही कारण बॅकएंडवर OPENAI_API_KEY किंवा "
                "GEMINI_API_KEY कॉन्फिगर केलेली नाही."
            ),
        }
        return {
            "answer": self._format_retrieval_answer(
                matches,
                language=lang,
                note=retrieval_notes[lang],
            ),
            "mode": "retrieval_only",
            "llm_configured": False,
            "provider": None,
            "model": None,
            "language": lang,
            "history_turns_used": len(safe_history),
            "citations": citations,
            "error_code": "missing_credentials",
            "error_detail": retrieval_notes[lang],
        }

    def ask_stream(
        self,
        question: str,
        language: str = "en",
        history: Optional[List[Dict[str, str]]] = None,
    ) -> Iterator[dict]:
        """Yields structured response chunks followed by a final metadata event."""
        result = self.ask(question, language=language, history=history)
        answer = result["answer"]
        words = answer.split(" ")
        chunk_size = 8
        for idx in range(0, len(words), chunk_size):
            piece = " ".join(words[idx : idx + chunk_size])
            if idx + chunk_size < len(words):
                piece += " "
            yield {"event": "chunk", "delta": piece}
        yield {"event": "done", "result": result}

    @staticmethod
    def _format_retrieval_answer(
        matches: List[KnowledgeChunk],
        note: str,
        language: str = "en",
    ) -> str:
        if not matches:
            empty_msgs = {
                "en": (
                    "Free-form greetings, follow-ups, and general questions require a live backend LLM key "
                    "(OPENAI_API_KEY or GEMINI_API_KEY). Ask about KabadiSetu topics (plastic, paper, metals, "
                    "e-waste, glass, ScrapDNA, pickup scheduling, pooling, or auctions) to view verified documentation."
                ),
                "hi": (
                    "मुक्त बातचीत या सामान्य प्रश्नों के लिए बैकएंड में वैध OPENAI_API_KEY या GEMINI_API_KEY आवश्यक है। "
                    "प्लास्टिक, कागज, धातु, ई-कचरा, कांच, पिकअप, ScrapDNA, पूलिंग या नीलामी के बारे में सत्यापित गाइड पूछ सकते हैं।"
                ),
                "mr": (
                    "मुक्त संवादासाठी बॅकएंडवर वैध OPENAI_API_KEY किंवा GEMINI_API_KEY आवश्यक आहे. "
                    "प्लास्टिक, कागद, धातू, ई-कचरा, काच, पिकअप, ScrapDNA, पूलिंग किंवा लिलावाबद्दल सत्यापित मार्गदर्शक विचारू शकता."
                ),
            }
            return f"{note}\n\n{empty_msgs.get(language, empty_msgs['en'])}"
        lines = [note, ""]
        for m in matches:
            lines.append(f"• {m.title} [{m.source}]: {m.content}")
        return "\n".join(lines)


_singleton_service: Optional[KabadiAiService] = None


def get_kabadi_ai_service() -> KabadiAiService:
    global _singleton_service
    if _singleton_service is None:
        _singleton_service = KabadiAiService()
    return _singleton_service
