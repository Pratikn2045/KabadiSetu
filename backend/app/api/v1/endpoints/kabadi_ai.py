"""Kabadi AI retrieval and LLM assistant endpoints."""

from __future__ import annotations

import json
import sys
from pathlib import Path
from typing import List, Literal, Optional

from fastapi import APIRouter, Depends
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from app.core.config import settings
from app.core.rate_limit import rate_limit_dependency

PROJECT_ROOT = Path(__file__).resolve().parents[5]
if str(PROJECT_ROOT) not in sys.path:
    sys.path.insert(0, str(PROJECT_ROOT))

from kabadi_ai.src.assistant import (  # noqa: E402
    KabadiAiConfig,
    KabadiAiService,
    get_kabadi_ai_service,
)

router = APIRouter()


class ChatHistoryTurn(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(..., min_length=1, max_length=2000)


class KabadiAiAskRequest(BaseModel):
    """User query and optional conversation history for Kabadi AI."""

    question: str = Field(..., min_length=1, max_length=1000)
    language: str = Field(default="auto", min_length=2, max_length=10)
    history: List[ChatHistoryTurn] = Field(default_factory=list, max_length=40)


class CitationOut(BaseModel):
    source: str
    title: str
    excerpt: str


class KabadiAiAskResponse(BaseModel):
    answer: str
    mode: str
    llm_configured: bool
    provider: Optional[str] = None
    model: Optional[str] = None
    language: str
    history_turns_used: int = 0
    citations: List[CitationOut] = Field(default_factory=list)
    error_code: Optional[str] = None
    error_detail: Optional[str] = None


def get_configured_kabadi_ai_service() -> KabadiAiService:
    """Provides KabadiAiService wired with FastAPI settings (server-side keys only)."""
    service = get_kabadi_ai_service()
    service._explicit_config = KabadiAiConfig(
        provider=settings.KABADI_AI_PROVIDER,
        openai_api_key=settings.OPENAI_API_KEY,
        openai_model=settings.OPENAI_MODEL,
        gemini_api_key=settings.GEMINI_API_KEY,
        gemini_model=settings.GEMINI_MODEL,
    )
    return service


@router.get("/status", summary="Kabadi AI Service Status")
async def kabadi_ai_status(
    service: KabadiAiService = Depends(get_configured_kabadi_ai_service),
):
    """Returns real configuration and retrieval readiness of Kabadi AI."""
    return service.get_status()


@router.post(
    "/ask",
    response_model=KabadiAiAskResponse,
    summary="Ask Kabadi AI",
    dependencies=[Depends(rate_limit_dependency("kabadi_ai_ask", lambda: settings.RATE_LIMIT_PER_MINUTE))],
)
async def ask_kabadi_ai(
    payload: KabadiAiAskRequest,
    service: KabadiAiService = Depends(get_configured_kabadi_ai_service),
):
    """Runs multilingual RAG retrieval + optional live OpenAI/Gemini generation."""
    history_dicts = [{"role": h.role, "content": h.content} for h in payload.history]
    result = service.ask(
        payload.question.strip(),
        language=payload.language,
        history=history_dicts,
    )
    return KabadiAiAskResponse.model_validate(result)


@router.post(
    "/ask/stream",
    summary="Stream Kabadi AI Response (SSE)",
    dependencies=[Depends(rate_limit_dependency("kabadi_ai_ask", lambda: settings.RATE_LIMIT_PER_MINUTE))],
)
async def stream_kabadi_ai(
    payload: KabadiAiAskRequest,
    service: KabadiAiService = Depends(get_configured_kabadi_ai_service),
):
    """Streams chunked Kabadi AI output followed by citations and provider metadata."""
    history_dicts = [{"role": h.role, "content": h.content} for h in payload.history]

    def _event_stream():
        for event in service.ask_stream(
            payload.question.strip(),
            language=payload.language,
            history=history_dicts,
        ):
            name = event["event"]
            yield f"event: {name}\ndata: {json.dumps(event)}\n\n"

    return StreamingResponse(_event_stream(), media_type="text/event-stream")
