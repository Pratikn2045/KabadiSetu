"""Unit and integration tests for Collective Scrap Pooling & Smart Matching (Phase 2)."""

from __future__ import annotations

import sys
from decimal import Decimal
from pathlib import Path
from typing import Generator

import pytest
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.db.session import Base, build_engine, get_db  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture()
def pooling_client(tmp_path: Path) -> Generator[TestClient, None, None]:
    rate_limiter.reset()
    db_path = tmp_path / "collector_pooling.db"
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


def _register(
    client: TestClient,
    email: str,
    role: str,
    name: str,
    city: str = "Pune",
    area: str = "Kothrud",
) -> dict:
    resp = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": name,
            "email": email,
            "password": "KabadiPassphrase2026!",
            "role": role,
            "city": city,
            "area": area,
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


def _add_inventory_lot(
    client: TestClient,
    headers: dict,
    *,
    material: str = "plastic",
    qty: str = "100.000",
    unit: str = "kg",
) -> dict:
    resp = client.post(
        "/api/v1/collector/business/inventory",
        headers=headers,
        json={
            "material_category": material,
            "quantity": qty,
            "unit": unit,
            "acquisition_source": "direct_purchase",
        },
    )
    assert resp.status_code == 201, resp.text
    return resp.json()


def test_pooling_rbac_and_group_membership_lifecycle(pooling_client: TestClient):
    hh = _register(pooling_client, "hh.pool@example.com", "household", "House Pool")
    rec = _register(pooling_client, "rec.pool@example.com", "recycler", "Rec Pool")
    c1 = _register(pooling_client, "c1.pool@example.com", "kabadiwala", "Ramesh Kabadi")
    c2 = _register(pooling_client, "c2.pool@example.com", "kabadiwala", "Suresh Kabadi")

    for tok in (hh["access_token"], rec["access_token"]):
        r = pooling_client.get(
            "/api/v1/collector/pooling/groups",
            headers={"Authorization": f"Bearer {tok}"},
        )
        assert r.status_code == 403

    h1 = {"Authorization": f"Bearer {c1['access_token']}"}
    h2 = {"Authorization": f"Bearer {c2['access_token']}"}

    grp_resp = pooling_client.post(
        "/api/v1/collector/pooling/groups",
        headers=h1,
        json={
            "name": "Kothrud PET Collective",
            "primary_material": "plastic",
            "city": "Pune",
            "area": "Kothrud",
        },
    )
    assert grp_resp.status_code == 201, grp_resp.text
    grp = grp_resp.json()
    assert grp["active_member_count"] == 1
    assert grp["my_member_role"] == "leader"

    # Non-leader cannot invite
    bad_invite = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/invite",
        headers=h2,
        json={"email_or_phone": "c2.pool@example.com"},
    )
    assert bad_invite.status_code == 403

    # Leader invites collector 2; collector 2 accepts invite
    inv = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/invite",
        headers=h1,
        json={"email_or_phone": "c2.pool@example.com"},
    )
    assert inv.status_code == 200
    assert any(m["status"] == "invited" for m in inv.json()["members"])

    acc = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/accept-invite",
        headers=h2,
    )
    assert acc.status_code == 200
    assert acc.json()["active_member_count"] == 2
    assert acc.json()["my_membership_status"] == "active"

    # Leave & rejoin cleanly when no active contributions
    left = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/leave",
        headers=h2,
    )
    assert left.status_code == 200
    assert left.json()["active_member_count"] == 1

    rejoined = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/join",
        headers=h2,
    )
    assert rejoined.status_code == 200
    assert rejoined.json()["active_member_count"] == 2


def test_compatibility_consent_inventory_locking_and_leave_protection(
    pooling_client: TestClient,
):
    c1 = _register(pooling_client, "lead.comp@example.com", "kabadiwala", "Leader")
    c2 = _register(pooling_client, "mem.comp@example.com", "kabadiwala", "Member")
    h1 = {"Authorization": f"Bearer {c1['access_token']}"}
    h2 = {"Authorization": f"Bearer {c2['access_token']}"}

    lot_plastic = _add_inventory_lot(pooling_client, h2, material="plastic", qty="80.000")
    lot_paper = _add_inventory_lot(pooling_client, h2, material="paper", qty="50.000")

    grp = pooling_client.post(
        "/api/v1/collector/pooling/groups",
        headers=h1,
        json={"name": "Clean PET Poolers", "primary_material": "plastic"},
    ).json()
    pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=h2
    )

    pool = pooling_client.post(
        "/api/v1/collector/pooling/pools",
        headers=h1,
        json={
            "group_id": grp["id"],
            "title": "Clear PET Grade A",
            "material_category": "plastic",
            "material_grade": "pet_clear",
            "accepted_quality": "clean",
            "unit": "kg",
            "target_quantity": "150.000",
            "min_threshold_quantity": "60.000",
            "open_immediately": True,
        },
    ).json()

    # 1. Explicit consent required
    no_consent = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_plastic["id"],
            "material_category": "plastic",
            "material_grade": "pet_clear",
            "quality": "clean",
            "quantity": "30.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": False,
        },
    )
    assert no_consent.status_code == 422

    # 2. Incompatible material (paper lot into plastic pool) rejected
    bad_mat = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_paper["id"],
            "material_category": "paper",
            "quality": "clean",
            "quantity": "10.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    )
    assert bad_mat.status_code == 422

    # 3. Incompatible quality ("mixed" into "clean" pool) rejected
    bad_qual = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_plastic["id"],
            "material_category": "plastic",
            "material_grade": "pet_clear",
            "quality": "mixed",
            "quantity": "20.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    )
    assert bad_qual.status_code == 422

    # 4. Incompatible grade rejected
    bad_grade = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_plastic["id"],
            "material_category": "plastic",
            "material_grade": "hdpe",
            "quality": "clean",
            "quantity": "20.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    )
    assert bad_grade.status_code == 422

    # 5. Valid partial contribution reserves stock from CollectorInventoryItem (80 -> 30 remaining)
    ok_contrib = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_plastic["id"],
            "material_category": "plastic",
            "material_grade": "pet_clear",
            "quality": "clean",
            "quantity": "50.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    )
    assert ok_contrib.status_code == 201, ok_contrib.text
    contrib_id = ok_contrib.json()["contributions"][0]["id"]

    inv_after = pooling_client.get(
        "/api/v1/collector/business/inventory", headers=h2
    ).json()
    matched_lot = next(x for x in inv_after if x["id"] == lot_plastic["id"])
    assert matched_lot["available_quantity"] == "30.000"

    # 6. Double allocation / oversell blocked (only 30 left, requesting 40 fails 409)
    oversell = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot_plastic["id"],
            "material_category": "plastic",
            "material_grade": "pet_clear",
            "quality": "clean",
            "quantity": "40.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    )
    assert oversell.status_code == 409

    # 7. Member cannot leave group while holding active proposed/accepted contribution
    leave_blocked = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/leave",
        headers=h2,
    )
    assert leave_blocked.status_code == 409

    # 8. Leader CANNOT withdraw member's contribution
    leader_withdraw = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{contrib_id}/withdraw",
        headers=h1,
    )
    assert leader_withdraw.status_code == 403

    # 9. Contributor CAN withdraw -> restores lot inventory 30 -> 80 & allows leaving group
    mem_withdraw = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{contrib_id}/withdraw",
        headers=h2,
    )
    assert mem_withdraw.status_code == 200
    assert mem_withdraw.json()["withdrawn_quantity"] == "50.000"

    inv_restored = pooling_client.get(
        "/api/v1/collector/business/inventory", headers=h2
    ).json()
    restored_lot = next(x for x in inv_restored if x["id"] == lot_plastic["id"])
    assert restored_lot["available_quantity"] == "80.000"

    leave_ok = pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/leave",
        headers=h2,
    )
    assert leave_ok.status_code == 200


def test_full_pool_lifecycle_approvals_inventory_buckets_and_smart_matching(
    pooling_client: TestClient,
):
    c1 = _register(
        pooling_client, "alpha@example.com", "kabadiwala", "Alpha", city="Pune", area="Swargate"
    )
    c2 = _register(
        pooling_client, "beta@example.com", "kabadiwala", "Beta", city="Pune", area="Swargate"
    )
    c3 = _register(
        pooling_client, "gamma@example.com", "kabadiwala", "Gamma", city="Pune", area="Kothrud"
    )
    h1 = {"Authorization": f"Bearer {c1['access_token']}"}
    h2 = {"Authorization": f"Bearer {c2['access_token']}"}
    h3 = {"Authorization": f"Bearer {c3['access_token']}"}

    lot1 = _add_inventory_lot(pooling_client, h1, material="plastic", qty="120.000")
    lot2 = _add_inventory_lot(pooling_client, h2, material="plastic", qty="90.000")
    _add_inventory_lot(pooling_client, h3, material="plastic", qty="70.000")

    grp = pooling_client.post(
        "/api/v1/collector/pooling/groups",
        headers=h1,
        json={"name": "Swargate Plastic Hub", "primary_material": "plastic"},
    ).json()
    pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=h2
    )

    # Create draft pool then open it
    pool = pooling_client.post(
        "/api/v1/collector/pooling/pools",
        headers=h1,
        json={
            "group_id": grp["id"],
            "title": "Swargate PET 200kg Pool",
            "material_category": "plastic",
            "accepted_quality": "any",
            "unit": "kg",
            "target_quantity": "200.000",
            "min_threshold_quantity": "140.000",
            "open_immediately": False,
        },
    ).json()
    assert pool["status"] == "draft"

    opened = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/open", headers=h1
    ).json()
    assert opened["status"] == "open"

    # Smart matching before contributions: pool recommendations include member Beta & non-member Gamma cleanly
    pool_recs = pooling_client.get(
        f"/api/v1/collector/pooling/pools/{pool['id']}/recommendations", headers=h1
    ).json()
    assert pool_recs["geolocation_available"] is False
    assert "without fabricating distance" in pool_recs["distance_note"]
    by_user = {r["collector_user_id"]: r for r in pool_recs["recommendations"]}
    assert by_user[c2["user"]["id"]]["participation_status"] == "confirmed_member"
    assert by_user[c3["user"]["id"]]["participation_status"] == "recommended_candidate"
    assert len(by_user[c3["user"]["id"]]["match_reasons"]) >= 2

    # Collector Gamma discovers the open pool in smart pool matches
    gamma_matches = pooling_client.get(
        "/api/v1/collector/pooling/matches/pools", headers=h3
    ).json()
    assert gamma_matches["geolocation_available"] is False
    assert len(gamma_matches["recommendations"]) == 1
    assert gamma_matches["recommendations"][0]["participation_status"] == "recommended_candidate"
    assert gamma_matches["recommendations"][0]["my_compatible_available_quantity"] == "70.000"

    # Alpha & Beta propose & accept contributions: 90 kg + 60 kg = 150 kg
    p1 = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h1,
        json={
            "inventory_item_id": lot1["id"],
            "material_category": "plastic",
            "quality": "clean",
            "quantity": "90.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    ).json()
    c1_id = p1["contributions"][0]["id"]
    pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{c1_id}/accept",
        headers=h1,
    )

    # Below threshold (90 < 140) -> ready fails
    too_early_ready = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=h1
    )
    assert too_early_ready.status_code == 409

    p2 = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h2,
        json={
            "inventory_item_id": lot2["id"],
            "material_category": "plastic",
            "quality": "mixed",
            "quantity": "60.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    ).json()
    c2_id = next(c["id"] for c in p2["contributions"] if c["collector_user_id"] == c2["user"]["id"])
    after_accept = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{c2_id}/accept",
        headers=h1,
    ).json()
    assert after_accept["status"] == "collecting"
    assert after_accept["available_quantity"] == "150.000"
    assert after_accept["threshold_met"] is True

    # Mark ready -> accepted becomes reserved
    ready = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=h1
    ).json()
    assert ready["status"] == "ready"
    assert ready["available_quantity"] == "0.000"
    assert ready["reserved_quantity"] == "150.000"

    # Complete without all member approvals fails
    no_approve_complete = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/complete",
        headers=h1,
        json={"completed_reference": "DISPATCH-01"},
    )
    assert no_approve_complete.status_code == 409

    # Alpha approves commit; still blocked because Beta has not approved
    pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=h1
    )
    partial_complete = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/complete",
        headers=h1,
        json={"completed_reference": "DISPATCH-01"},
    )
    assert partial_complete.status_code == 409

    # Beta approves commit -> completion succeeds & share attribution is exact (60% / 40%)
    pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=h2
    )
    completed = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/complete",
        headers=h1,
        json={"completed_reference": "DISPATCH-01"},
    ).json()
    assert completed["status"] == "completed"
    assert completed["reserved_quantity"] == "0.000"
    assert completed["completed_quantity"] == "150.000"
    assert completed["all_contributors_approved_for_commit"] is True
    assert completed["inventory_breakdown"]["all_contributors_approved_for_commit"] is True
    assert completed["contributor_count"] == 2
    for row in completed["inventory_breakdown"]["contributor_attribution"]:
        assert row["active_quantity"] == "0.000"
        assert row["all_active_approved_for_commit"] is True
        assert row["latest_approved_at"] is not None
    shares = {
        row["collector_user_id"]: Decimal(row["share_percentage"])
        for row in completed["inventory_breakdown"]["contributor_attribution"]
    }
    assert shares[c1["user"]["id"]] == Decimal("60.00")
    assert shares[c2["user"]["id"]] == Decimal("40.00")


def test_cancel_pool_restores_all_active_inventory_lots(pooling_client: TestClient):
    c1 = _register(pooling_client, "cancel1@example.com", "kabadiwala", "Cancel Lead")
    h1 = {"Authorization": f"Bearer {c1['access_token']}"}
    lot = _add_inventory_lot(pooling_client, h1, material="paper", qty="50.000")

    grp = pooling_client.post(
        "/api/v1/collector/pooling/groups",
        headers=h1,
        json={"name": "Paper Cancel Test"},
    ).json()
    pool = pooling_client.post(
        "/api/v1/collector/pooling/pools",
        headers=h1,
        json={
            "group_id": grp["id"],
            "title": "Paper Trial",
            "material_category": "paper",
            "unit": "kg",
            "target_quantity": "100.000",
            "min_threshold_quantity": "40.000",
            "open_immediately": True,
        },
    ).json()

    proposed = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
        headers=h1,
        json={
            "inventory_item_id": lot["id"],
            "material_category": "paper",
            "quality": "clean",
            "quantity": "45.000",
            "unit": "kg",
            "source_type": "inventory_lot",
            "consent_confirmed": True,
        },
    ).json()
    cid = proposed["contributions"][0]["id"]
    pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{cid}/accept",
        headers=h1,
    )
    pooling_client.post(f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=h1)

    cancelled = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/cancel",
        headers=h1,
        json={"reason": "Vehicle breakdown"},
    ).json()
    assert cancelled["status"] == "cancelled"
    assert cancelled["withdrawn_quantity"] == "45.000"

    inv_after = pooling_client.get(
        "/api/v1/collector/business/inventory", headers=h1
    ).json()
    restored = next(x for x in inv_after if x["id"] == lot["id"])
    assert restored["available_quantity"] == "50.000"


def test_three_collector_approval_and_completed_attribution_preservation(
    pooling_client: TestClient,
):
    c1 = _register(pooling_client, "p3.1@example.com", "kabadiwala", "Collector One")
    c2 = _register(pooling_client, "p3.2@example.com", "kabadiwala", "Collector Two")
    c3 = _register(pooling_client, "p3.3@example.com", "kabadiwala", "Collector Three")
    h1 = {"Authorization": f"Bearer {c1['access_token']}"}
    h2 = {"Authorization": f"Bearer {c2['access_token']}"}
    h3 = {"Authorization": f"Bearer {c3['access_token']}"}

    lot1 = _add_inventory_lot(pooling_client, h1, material="plastic", qty="10.000")
    lot2 = _add_inventory_lot(pooling_client, h2, material="plastic", qty="10.000")
    lot3 = _add_inventory_lot(pooling_client, h3, material="plastic", qty="10.000")

    grp = pooling_client.post(
        "/api/v1/collector/pooling/groups",
        headers=h1,
        json={"name": "Three Collector PET Collective", "primary_material": "plastic"},
    ).json()
    pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=h2
    )
    pooling_client.post(
        f"/api/v1/collector/pooling/groups/{grp['id']}/join", headers=h3
    )

    pool = pooling_client.post(
        "/api/v1/collector/pooling/pools",
        headers=h1,
        json={
            "group_id": grp["id"],
            "title": "15kg Tri-Collector Pool",
            "material_category": "plastic",
            "unit": "kg",
            "target_quantity": "20.000",
            "min_threshold_quantity": "15.000",
            "open_immediately": True,
        },
    ).json()

    for hdr, uid, lot in (
        (h1, c1["user"]["id"], lot1),
        (h2, c2["user"]["id"], lot2),
        (h3, c3["user"]["id"], lot3),
    ):
        prop = pooling_client.post(
            f"/api/v1/collector/pooling/pools/{pool['id']}/contributions",
            headers=hdr,
            json={
                "inventory_item_id": lot["id"],
                "material_category": "plastic",
                "quality": "clean",
                "quantity": "5.000",
                "unit": "kg",
                "source_type": "inventory_lot",
                "consent_confirmed": True,
            },
        ).json()
        cid = next(c["id"] for c in prop["contributions"] if c["collector_user_id"] == uid)
        pooling_client.post(
            f"/api/v1/collector/pooling/pools/{pool['id']}/contributions/{cid}/accept",
            headers=h1,
        )

    ready = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/ready", headers=h1
    ).json()
    assert ready["status"] == "ready"
    assert ready["all_contributors_approved_for_commit"] is False

    # Partial approvals (2 of 3) must keep aggregate false and block completion
    pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=h1
    )
    partial = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=h2
    ).json()
    assert partial["all_contributors_approved_for_commit"] is False
    partial_by_uid = {
        r["collector_user_id"]: r
        for r in partial["inventory_breakdown"]["contributor_attribution"]
    }
    assert partial_by_uid[c1["user"]["id"]]["all_active_approved_for_commit"] is True
    assert partial_by_uid[c2["user"]["id"]]["all_active_approved_for_commit"] is True
    assert partial_by_uid[c3["user"]["id"]]["all_active_approved_for_commit"] is False
    assert partial_by_uid[c1["user"]["id"]]["active_quantity"] == "5.000"
    assert (
        pooling_client.post(
            f"/api/v1/collector/pooling/pools/{pool['id']}/complete",
            headers=h1,
            json={},
        ).status_code
        == 409
    )

    # Third collector approves -> ready shows 100% approved
    all_ready = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/approve-commit", headers=h3
    ).json()
    assert all_ready["all_contributors_approved_for_commit"] is True

    # Intentional completion without commercial reference
    completed = pooling_client.post(
        f"/api/v1/collector/pooling/pools/{pool['id']}/complete",
        headers=h1,
        json={},
    ).json()
    assert completed["status"] == "completed"
    assert completed["completed_reference"] is None
    assert completed["completed_quantity"] == "15.000"
    assert completed["reserved_quantity"] == "0.000"
    assert completed["available_quantity"] == "0.000"
    assert completed["contributor_count"] == 3
    assert completed["all_contributors_approved_for_commit"] is True
    assert (
        completed["inventory_breakdown"]["all_contributors_approved_for_commit"] is True
    )
    for mat in completed["inventory_breakdown"]["material_breakdown"]:
        assert mat["total_active_quantity"] == "0.000"
        assert mat["completed_quantity"] == "15.000"
    for row in completed["inventory_breakdown"]["contributor_attribution"]:
        assert row["active_quantity"] == "0.000"
        assert row["completed_quantity"] == "5.000"
        assert row["committed_quantity"] == "5.000"
        assert row["all_active_approved_for_commit"] is True
        assert row["latest_approved_at"] is not None
        assert Decimal(row["share_percentage"]) in (Decimal("33.33"), Decimal("33.34"))
    for contrib in completed["contributions"]:
        assert contrib["status"] == "completed"
        assert contrib["member_approved_for_commit"] is True
        assert contrib["approved_at"] is not None
    events = [ev["event_type"] for ev in completed["lifecycle_events"]]
    assert events.count("contributor_commit_approved") == 3
    assert events[-1] == "pool_completed"
