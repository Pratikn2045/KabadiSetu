"""Provider-agnostic direct payer-to-payee payment gateway adapter."""

from __future__ import annotations

import hashlib
import hmac
import uuid
from abc import ABC, abstractmethod
from dataclasses import dataclass
from decimal import Decimal
from typing import Any, Dict, List, Optional, Tuple

import httpx

from app.core.config import settings


@dataclass
class ProviderOrderResult:
    provider: str
    provider_mode: str
    provider_order_id: str
    checkout_payload: Dict[str, Any]


class BaseDirectPaymentGatewayProvider(ABC):
    """Extensible interface for direct payer-to-payee payment gateways (no platform wallet)."""

    provider_name: str
    provider_mode: str

    @abstractmethod
    def capabilities(self) -> Dict[str, Any]:
        raise NotImplementedError

    @abstractmethod
    def supports_live_payouts(self) -> Tuple[bool, Optional[str]]:
        raise NotImplementedError

    @abstractmethod
    def create_direct_order(
        self,
        *,
        order_reference: str,
        amount_inr: Decimal,
        currency: str,
        payer_user_id: str,
        payee_user_id: str,
        settlement_type: str,
        notes: Optional[str] = None,
    ) -> ProviderOrderResult:
        raise NotImplementedError

    @abstractmethod
    def verify_checkout_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool:
        raise NotImplementedError

    @abstractmethod
    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        signature_header: Optional[str],
    ) -> bool:
        raise NotImplementedError


def _sandbox_signing_key() -> bytes:
    configured = (settings.PAYMENT_SANDBOX_SIGNING_SECRET or "").strip()
    if configured:
        return configured.encode("utf-8")
    return hashlib.sha256(
        f"kabadisetu-sandbox-payment-v1:{settings.SECRET_KEY}".encode("utf-8")
    ).digest()


def compute_sandbox_checkout_signature(
    provider_order_id: str,
    provider_payment_id: str,
) -> str:
    msg = f"{provider_order_id}|{provider_payment_id}".encode("utf-8")
    return hmac.new(_sandbox_signing_key(), msg, hashlib.sha256).hexdigest()


def compute_sandbox_webhook_signature(raw_body: bytes) -> str:
    return hmac.new(_sandbox_signing_key(), raw_body, hashlib.sha256).hexdigest()


class SandboxDirectGatewayProvider(BaseDirectPaymentGatewayProvider):
    """Cryptographically verifiable sandbox gateway simulator (never touches live funds)."""

    provider_name = "sandbox_gateway"
    provider_mode = "sandbox"

    def capabilities(self) -> Dict[str, Any]:
        return {
            "active_provider": self.provider_name,
            "provider_mode": self.provider_mode,
            "sandbox_available": True,
            "live_payouts_enabled": False,
            "wallet_or_escrow_used": False,
            "supported_methods": ["cash", "direct_upi", "digital_gateway"],
            "onboarding_requirements": [
                "Complete Razorpay Route / Cashfree Marketplace Split business KYC.",
                "Onboard recipient households/collectors with verified linked bank/VPA accounts.",
                "Enable RAZORPAY_ROUTE_ENABLED=true and configure RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, and RAZORPAY_WEBHOOK_SECRET.",
            ],
            "blocking_reason": (
                "Running in sandbox mode. Live direct transfers require approved "
                "connected-account/marketplace onboarding (no KabadiSetu wallet or escrow)."
            ),
        }

    def supports_live_payouts(self) -> Tuple[bool, Optional[str]]:
        return (
            False,
            "Sandbox provider only; live direct payouts are disabled until production KYC & Route credentials are active.",
        )

    def create_direct_order(
        self,
        *,
        order_reference: str,
        amount_inr: Decimal,
        currency: str,
        payer_user_id: str,
        payee_user_id: str,
        settlement_type: str,
        notes: Optional[str] = None,
    ) -> ProviderOrderResult:
        provider_order_id = f"order_sbx_{uuid.uuid4().hex[:14]}"
        amount_paise = int((amount_inr * Decimal("100")).quantize(Decimal("1")))
        return ProviderOrderResult(
            provider=self.provider_name,
            provider_mode=self.provider_mode,
            provider_order_id=provider_order_id,
            checkout_payload={
                "provider": self.provider_name,
                "provider_mode": self.provider_mode,
                "provider_order_id": provider_order_id,
                "order_reference": order_reference,
                "amount_paise": amount_paise,
                "currency": currency,
                "settlement_type": settlement_type,
                "direct_payer_to_payee": True,
            },
        )

    def verify_checkout_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool:
        expected = compute_sandbox_checkout_signature(
            provider_order_id, provider_payment_id
        )
        return hmac.compare_digest(expected, (provider_signature or "").strip())

    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        signature_header: Optional[str],
    ) -> bool:
        if not signature_header:
            return False
        expected = compute_sandbox_webhook_signature(raw_body)
        return hmac.compare_digest(expected, signature_header.strip())


class RazorpayRouteGatewayProvider(BaseDirectPaymentGatewayProvider):
    """Production Razorpay Route (Transfers/Linked Accounts) adapter for direct settlement."""

    provider_name = "razorpay_route"
    provider_mode = "production"

    def _missing_prerequisites(self) -> List[str]:
        missing: List[str] = []
        if not settings.RAZORPAY_ROUTE_ENABLED:
            missing.append("RAZORPAY_ROUTE_ENABLED is false")
        if not (settings.RAZORPAY_KEY_ID or "").strip():
            missing.append("RAZORPAY_KEY_ID not configured")
        if not (settings.RAZORPAY_KEY_SECRET or "").strip():
            missing.append("RAZORPAY_KEY_SECRET not configured")
        if not (settings.RAZORPAY_WEBHOOK_SECRET or "").strip():
            missing.append("RAZORPAY_WEBHOOK_SECRET not configured")
        return missing

    def supports_live_payouts(self) -> Tuple[bool, Optional[str]]:
        missing = self._missing_prerequisites()
        if missing:
            return False, "; ".join(missing)
        return True, None

    def capabilities(self) -> Dict[str, Any]:
        live_ready, reason = self.supports_live_payouts()
        return {
            "active_provider": self.provider_name,
            "provider_mode": self.provider_mode,
            "sandbox_available": True,
            "live_payouts_enabled": live_ready,
            "wallet_or_escrow_used": False,
            "supported_methods": ["cash", "direct_upi", "digital_gateway"],
            "onboarding_requirements": [
                "Razorpay Route product enabled on merchant account.",
                "Payee linked account IDs provisioned post-KYC for direct transfers.",
                "Configured RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, and RAZORPAY_WEBHOOK_SECRET.",
            ],
            "blocking_reason": reason,
        }

    def create_direct_order(
        self,
        *,
        order_reference: str,
        amount_inr: Decimal,
        currency: str,
        payer_user_id: str,
        payee_user_id: str,
        settlement_type: str,
        notes: Optional[str] = None,
    ) -> ProviderOrderResult:
        live_ready, reason = self.supports_live_payouts()
        if not live_ready:
            raise RuntimeError(
                f"Razorpay Route production checkout unavailable: {reason}"
            )

        amount_paise = int((amount_inr * Decimal("100")).quantize(Decimal("1")))
        req_body = {
            "amount": amount_paise,
            "currency": currency,
            "receipt": order_reference[:40],
            "notes": {
                "settlement_type": settlement_type,
                "payer_user_id": payer_user_id,
                "payee_user_id": payee_user_id,
                "note": (notes or "")[:120],
            },
        }
        with httpx.Client(timeout=15.0) as client:
            resp = client.post(
                "https://api.razorpay.com/v1/orders",
                auth=(settings.RAZORPAY_KEY_ID, settings.RAZORPAY_KEY_SECRET),
                json=req_body,
            )
            resp.raise_for_status()
            data = resp.json()

        provider_order_id = str(data["id"])
        return ProviderOrderResult(
            provider=self.provider_name,
            provider_mode=self.provider_mode,
            provider_order_id=provider_order_id,
            checkout_payload={
                "provider": self.provider_name,
                "provider_mode": self.provider_mode,
                "key_id": settings.RAZORPAY_KEY_ID,  # public key only; never key_secret
                "provider_order_id": provider_order_id,
                "order_reference": order_reference,
                "amount_paise": amount_paise,
                "currency": currency,
                "settlement_type": settlement_type,
                "direct_payer_to_payee": True,
            },
        )

    def verify_checkout_signature(
        self,
        *,
        provider_order_id: str,
        provider_payment_id: str,
        provider_signature: str,
    ) -> bool:
        secret = (settings.RAZORPAY_KEY_SECRET or "").strip()
        if not secret:
            return False
        msg = f"{provider_order_id}|{provider_payment_id}".encode("utf-8")
        expected = hmac.new(secret.encode("utf-8"), msg, hashlib.sha256).hexdigest()
        return hmac.compare_digest(expected, (provider_signature or "").strip())

    def verify_webhook_signature(
        self,
        *,
        raw_body: bytes,
        signature_header: Optional[str],
    ) -> bool:
        secret = (settings.RAZORPAY_WEBHOOK_SECRET or "").strip()
        if not secret or not signature_header:
            return False
        expected = hmac.new(secret.encode("utf-8"), raw_body, hashlib.sha256).hexdigest()
        return hmac.compare_digest(expected, signature_header.strip())


def get_payment_gateway_provider(
    provider_override: Optional[str] = None,
) -> BaseDirectPaymentGatewayProvider:
    mode = (provider_override or settings.PAYMENT_PROVIDER_MODE or "sandbox").strip().lower()
    if mode in {"razorpay", "razorpay_route"}:
        return RazorpayRouteGatewayProvider()
    return SandboxDirectGatewayProvider()
