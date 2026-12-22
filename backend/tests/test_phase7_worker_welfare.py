"""Targeted tests for Phase 7: Worker Profile, Training/Certs, Safety, Welfare Schemes, Support & Group Initiatives."""

from __future__ import annotations

import io
import os
import sys
from datetime import date, timedelta
from pathlib import Path
from typing import Generator

import pytest
from PIL import Image
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from starlette.testclient import TestClient

BACKEND_DIR = Path(__file__).resolve().parents[1]
REPO_ROOT = BACKEND_DIR.parent
for p in (str(BACKEND_DIR), str(REPO_ROOT)):
    if p not in sys.path:
        sys.path.insert(0, p)

os.environ.setdefault("DATABASE_URL", "sqlite:///./test_phase7_placeholder.db")
os.environ.setdefault("ALLOW_SQLITE_DEV", "true")

from app.core.rate_limit import rate_limiter  # noqa: E402
from app.core.security import create_access_token, hash_password  # noqa: E402
from app.db.session import Base, get_db  # noqa: E402
from app.main import app  # noqa: E402
from app.models.collector_pooling import CollectorGroup, CollectorGroupMember  # noqa: E402
from app.models.user import User, UserRole  # noqa: E402


def _make_png_bytes() -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), (40, 140, 80)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture()
def client_and_db(tmp_path: Path) -> Generator[tuple[TestClient, sessionmaker], None, None]:
    rate_limiter.reset()
    db_file = tmp_path / "phase7_test.db"
    engine = create_engine(
        f"sqlite:///{db_file}",
        connect_args={"check_same_thread": False},
    )
    TestingSessionLocal = sessionmaker(bind=engine, autocommit=False, autoflush=False)
    Base.metadata.create_all(bind=engine)

    def _override_get_db() -> Generator[Session, None, None]:
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = _override_get_db
    with TestClient(app) as client:
        yield client, TestingSessionLocal
    app.dependency_overrides.clear()
    engine.dispose()


def _create_user(
    db: Session,
    *,
    email: str,
    name: str,
    role: str,
) -> tuple[User, dict[str, str]]:
    u = User(
        email=email,
        full_name=name,
        password_hash=hash_password("TestPass123!"),
        role=role,
        city="Pune",
        is_active=True,
        is_verified=True,
    )
    db.add(u)
    db.commit()
    db.refresh(u)
    token, _ = create_access_token(u)
    return u, {"Authorization": f"Bearer {token}"}


def test_worker_profile_rbac_and_group_integration(client_and_db):
    client, SessionLocal = client_and_db
    with SessionLocal() as db:
        _, hh_headers = _create_user(db, email="hh7@test.in", name="Citizen", role=UserRole.household.value)
        collector, col_headers = _create_user(db, email="col7@test.in", name="Ramesh", role=UserRole.kabadiwala.value)
        _, rec_headers = _create_user(db, email="rec7@test.in", name="GreenCycle", role=UserRole.recycler.value)

        grp = CollectorGroup(name="Swargate Sahakari Sangh", leader_user_id=collector.id, city="Pune")
        db.add(grp)
        db.flush()
        db.add(CollectorGroupMember(group_id=grp.id, user_id=collector.id, member_role="leader", status="active"))
        db.commit()

    # Household cannot access worker-only profile/welfare modules
    assert client.get("/api/v1/worker-welfare/profile", headers=hh_headers).status_code == 403
    assert client.get("/api/v1/worker-welfare/training/courses", headers=rec_headers).status_code == 200

    # Collector updates permitted worker profile fields & sees Phase 2 group membership
    upd = client.put(
        "/api/v1/worker-welfare/profile",
        headers=col_headers,
        json={
            "display_name": "Ramesh K.",
            "preferred_language": "mr",
            "support_notification_language": "mr",
            "worker_type": "door_to_door_collector",
            "experience_years": 7,
            "work_areas": ["Kothrud", "Swargate"],
            "work_categories": ["plastic", "paper"],
            "skills": ["PET Sorting", "Scale Verification"],
        },
    )
    assert upd.status_code == 200
    body = upd.json()
    assert body["role"] == "kabadiwala"
    assert body["preferred_language"] == "mr"
    assert body["worker_type"] == "door_to_door_collector"
    assert len(body["collector_groups"]) == 1
    assert body["collector_groups"][0]["group_name"] == "Swargate Sahakari Sangh"


def test_training_completion_strict_criteria_and_certificate(client_and_db):
    client, SessionLocal = client_and_db
    with SessionLocal() as db:
        _, col_headers = _create_user(db, email="col_trn@test.in", name="Sita", role=UserRole.kabadiwala.value)
        _, admin_headers = _create_user(db, email="adm_trn@test.in", name="Admin", role=UserRole.admin.value)

    courses_resp = client.get("/api/v1/worker-welfare/training/courses", headers=col_headers)
    assert courses_resp.status_code == 200
    courses = courses_resp.json()
    ppe_course = next(c for c in courses if c["slug"] == "ppe-and-safe-scrap-handling")
    course_id = ppe_course["id"]

    # Enroll
    enr = client.post(f"/api/v1/worker-welfare/training/courses/{course_id}/enroll", headers=col_headers)
    assert enr.status_code == 200
    assert enr.json()["status"] == "enrolled"

    detail = client.get(f"/api/v1/worker-welfare/training/courses/{course_id}", headers=col_headers).json()
    lessons = detail["lessons"]
    assert len(lessons) == 2

    # Complete only lesson 1, then pass quiz -> NOT complete / NO certificate yet!
    client.post(
        f"/api/v1/worker-welfare/training/courses/{course_id}/lessons/{lessons[0]['id']}/complete",
        headers=col_headers,
    )
    quiz_pass_incomplete = client.post(
        f"/api/v1/worker-welfare/training/courses/{course_id}/quiz",
        headers=col_headers,
        json={"answers": {"q1": 0}},
    )
    assert quiz_pass_incomplete.status_code == 200
    qdata = quiz_pass_incomplete.json()
    assert qdata["passed"] is True
    assert qdata["all_lessons_completed"] is False
    assert qdata["certificate"] is None
    assert qdata["enrollment"]["status"] == "in_progress"

    # Complete final lesson -> certificate issued & worker profile safety_trained becomes True!
    done_lesson = client.post(
        f"/api/v1/worker-welfare/training/courses/{course_id}/lessons/{lessons[1]['id']}/complete",
        headers=col_headers,
    )
    assert done_lesson.status_code == 200
    assert done_lesson.json()["status"] == "completed"
    assert done_lesson.json()["progress_pct"] == 100

    certs = client.get("/api/v1/worker-welfare/training/certificates", headers=col_headers).json()
    assert len(certs) == 1
    assert certs[0]["certificate_code"].startswith("KS-TRN-")

    prof = client.get("/api/v1/worker-welfare/profile", headers=col_headers).json()
    assert prof["safety_trained"] is True
    assert prof["certificates_count"] == 1

    # Admin analytics reflects enrollment & certificate without PII
    analytics = client.get("/api/v1/worker-welfare/admin/analytics", headers=admin_headers).json()
    assert analytics["enrolled_workers_count"] == 1
    assert analytics["completed_enrollments"] == 1
    assert analytics["certificates_issued"] == 1


def test_safety_checklist_incident_privacy_and_evidence_validation(client_and_db):
    client, SessionLocal = client_and_db
    with SessionLocal() as db:
        _, col1_headers = _create_user(db, email="saf1@test.in", name="Worker 1", role=UserRole.kabadiwala.value)
        _, col2_headers = _create_user(db, email="saf2@test.in", name="Worker 2", role=UserRole.kabadiwala.value)
        _, admin_headers = _create_user(db, email="adm_saf@test.in", name="Admin", role=UserRole.admin.value)

    chk = client.post(
        "/api/v1/worker-welfare/safety/checklists",
        headers=col1_headers,
        json={
            "gloves_available": True,
            "protective_footwear": True,
            "mask_available": True,
            "sharp_objects_checked": True,
            "batteries_ewaste_separated": True,
            "hazardous_materials_isolated": False,
            "safe_storage_transport": True,
        },
    )
    assert chk.status_code == 201
    assert chk.json()["completed_items_count"] == 6

    # Corrupted evidence rejected
    bad_inc = client.post(
        "/api/v1/worker-welfare/safety/incidents",
        headers=col1_headers,
        data={"hazard_category": "battery_hazards", "report_type": "near_miss", "description": "Smoking lithium cell found in bag"},
        files={"evidence": ("bad.exe", b"not-an-image", "application/octet-stream")},
    )
    assert bad_inc.status_code == 400

    # Valid PNG evidence saved securely
    good_inc = client.post(
        "/api/v1/worker-welfare/safety/incidents",
        headers=col1_headers,
        data={
            "hazard_category": "battery_hazards",
            "report_type": "near_miss",
            "approx_work_area": "Kothrud Ward",
            "description": "Swollen laptop battery isolated cleanly in dry sand bucket.",
        },
        files={"evidence": ("battery.png", _make_png_bytes(), "image/png")},
    )
    assert good_inc.status_code == 201
    inc = good_inc.json()
    assert inc["has_evidence"] is True

    # Unrelated worker cannot see reporter's incidents or download private evidence
    assert len(client.get("/api/v1/worker-welfare/safety/incidents", headers=col2_headers).json()) == 0
    assert client.get(inc["evidence_url"], headers=col2_headers).status_code == 403
    assert client.get(inc["evidence_url"], headers=col1_headers).status_code == 200
    assert client.get(inc["evidence_url"], headers=admin_headers).status_code == 200

    # Admin reviews incident
    rev = client.patch(
        f"/api/v1/worker-welfare/admin/safety/incidents/{inc['id']}",
        headers=admin_headers,
        json={"status": "resolved", "admin_review_notes": "Disposed via authorized e-waste channel."},
    )
    assert rev.status_code == 200
    assert rev.json()["status"] == "resolved"


def test_welfare_scheme_verification_expiry_and_support_notes_privacy(client_and_db):
    client, SessionLocal = client_and_db
    with SessionLocal() as db:
        _, col_headers = _create_user(db, email="wel_col@test.in", name="Meena", role=UserRole.kabadiwala.value)
        _, admin_headers = _create_user(db, email="wel_adm@test.in", name="Admin", role=UserRole.admin.value)

    # Admin cannot publish active scheme without mark_verified=True
    unverified_attempt = client.post(
        "/api/v1/worker-welfare/admin/schemes",
        headers=admin_headers,
        json={
            "scheme_name": "e-Shram Unorganised Worker Registration",
            "issuing_authority": "Ministry of Labour and Employment, Government of India",
            "category": "worker_identity",
            "description": "National database registration portal for unorganised workers.",
            "state_applicability": "All India",
            "intended_beneficiaries": "Unorganised sector workers meeting official criteria",
            "eligibility_summary": "Check official portal for age and unorganised sector criteria.",
            "official_info_url": "https://eshram.gov.in/",
            "source_authority": "Ministry of Labour and Employment",
            "status": "active",
            "mark_verified": False,
        },
    )
    assert unverified_attempt.status_code == 400

    # Create verified active scheme + expired scheme
    active_scheme = client.post(
        "/api/v1/worker-welfare/admin/schemes",
        headers=admin_headers,
        json={
            "scheme_name": "e-Shram Portal",
            "issuing_authority": "Ministry of Labour and Employment",
            "category": "worker_identity",
            "description": "Official registration portal for unorganised workers.",
            "state_applicability": "India",
            "intended_beneficiaries": "Unorganised sector workers",
            "eligibility_summary": "Verify age & non-EPFO/ESIC conditions on eshram.gov.in.",
            "required_documents": ["Official identity verification as listed on portal"],
            "official_info_url": "https://eshram.gov.in/",
            "official_application_url": "https://register.eshram.gov.in/",
            "source_authority": "eshram.gov.in",
            "status": "active",
            "mark_verified": True,
        },
    )
    assert active_scheme.status_code == 201
    sid = active_scheme.json()["id"]

    expired_scheme = client.post(
        "/api/v1/worker-welfare/admin/schemes",
        headers=admin_headers,
        json={
            "scheme_name": "Legacy Test Drive",
            "issuing_authority": "Municipal Department",
            "category": "municipal_welfare",
            "description": "Historical drive expired previously.",
            "state_applicability": "Maharashtra",
            "intended_beneficiaries": "Registered waste workers",
            "eligibility_summary": "Expired programme.",
            "official_info_url": "https://maharashtra.gov.in/",
            "source_authority": "maharashtra.gov.in",
            "expiry_date": (date.today() - timedelta(days=5)).isoformat(),
            "status": "expired",
            "mark_verified": True,
        },
    )
    assert expired_scheme.status_code == 201
    assert expired_scheme.json()["is_expired"] is True
    assert "EXPIRED ENTRY" in expired_scheme.json()["warning_banner"]

    # Default worker scheme list shows active verified scheme only, excluding expired
    worker_schemes = client.get("/api/v1/worker-welfare/schemes", headers=col_headers).json()
    assert len(worker_schemes) == 1
    assert worker_schemes[0]["id"] == sid
    assert "Potentially relevant" in worker_schemes[0]["relevance_advisory"]

    # Save scheme & submit support request -> check internal_admin_notes privacy
    saved = client.post(f"/api/v1/worker-welfare/schemes/{sid}/save", headers=col_headers)
    assert saved.status_code == 200
    assert saved.json()["is_saved"] is True

    sup = client.post(
        "/api/v1/worker-welfare/support-requests",
        headers=col_headers,
        json={
            "request_category": "scheme_information",
            "related_scheme_id": sid,
            "preferred_language": "mr",
            "subject": "Need Marathi guidance for CSC center visit",
            "description": "Please tell me what official portal checklist applies in Pune.",
        },
    )
    assert sup.status_code == 201
    req_id = sup.json()["id"]

    adm_upd = client.patch(
        f"/api/v1/worker-welfare/admin/support-requests/{req_id}",
        headers=admin_headers,
        json={
            "status": "referred",
            "assigned_contact": "Pune Helpdesk Officer",
            "referral_detail": "Referred to nearby authorized Citizen Service Center.",
            "user_visible_notes": "Carry phone number linked for portal OTP.",
            "internal_admin_notes": "INTERNAL ONLY: Follow up next Friday.",
        },
    )
    assert adm_upd.status_code == 200
    assert adm_upd.json()["internal_admin_notes"] == "INTERNAL ONLY: Follow up next Friday."

    worker_view = client.get("/api/v1/worker-welfare/support-requests", headers=col_headers).json()
    assert len(worker_view) == 1
    assert worker_view[0]["status"] == "referred"
    assert worker_view[0]["user_visible_notes"] == "Carry phone number linked for portal OTP."
    assert "internal_admin_notes" not in worker_view[0]


def test_group_initiative_creation_attendance_and_admin_review(client_and_db):
    client, SessionLocal = client_and_db
    with SessionLocal() as db:
        leader, leader_headers = _create_user(db, email="grp_l@test.in", name="Leader", role=UserRole.kabadiwala.value)
        member, member_headers = _create_user(db, email="grp_m@test.in", name="Member", role=UserRole.kabadiwala.value)
        _, outsider_headers = _create_user(db, email="grp_o@test.in", name="Outsider", role=UserRole.kabadiwala.value)
        _, admin_headers = _create_user(db, email="grp_adm@test.in", name="Admin", role=UserRole.admin.value)

        grp = CollectorGroup(name="Hadapsar Recyclers", leader_user_id=leader.id, city="Pune")
        db.add(grp)
        db.flush()
        db.add(CollectorGroupMember(group_id=grp.id, user_id=leader.id, member_role="leader", status="active"))
        db.add(CollectorGroupMember(group_id=grp.id, user_id=member.id, member_role="member", status="active"))
        db.commit()
        gid = grp.id

    # Outsider blocked
    assert (
        client.post(
            "/api/v1/worker-welfare/group-initiatives",
            headers=outsider_headers,
            json={"group_id": gid, "initiative_type": "safety_awareness", "title": "Unauthorized Session"},
        ).status_code
        == 403
    )

    init_resp = client.post(
        "/api/v1/worker-welfare/group-initiatives",
        headers=leader_headers,
        json={
            "group_id": gid,
            "initiative_type": "safety_awareness",
            "title": "Battery & Glass PPE Workshop",
            "description": "Group safety demonstration before monsoon pickups.",
        },
    )
    assert init_resp.status_code == 201
    iid = init_resp.json()["id"]

    # Member marks attendance; outsider blocked
    assert client.post(f"/api/v1/worker-welfare/group-initiatives/{iid}/attend", headers=outsider_headers).status_code == 403
    att = client.post(f"/api/v1/worker-welfare/group-initiatives/{iid}/attend", headers=member_headers)
    assert att.status_code == 200
    assert att.json()["attendance_count"] == 1
    assert att.json()["attended_by_me"] is True

    rev = client.post(f"/api/v1/worker-welfare/admin/group-initiatives/{iid}/review", headers=admin_headers)
    assert rev.status_code == 200
    assert rev.json()["admin_reviewed"] is True
