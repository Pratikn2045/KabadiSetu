"""FastAPI endpoints for Phase 7: Worker Profiles, Multilingual Training, Safety, Welfare Schemes & Support."""

from __future__ import annotations

from typing import List, Optional

from fastapi import APIRouter, Depends, File, Form, Query, UploadFile, status
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.core.security import get_current_user, require_roles
from app.db.session import get_db
from app.models.user import User, UserRole
from app.schemas.worker_welfare import (
    AdminSupportRequestOut,
    GroupInitiativeCreate,
    GroupInitiativeOut,
    ProgrammeAnalyticsOut,
    QuizSubmitRequest,
    QuizSubmitResponse,
    SafetyChecklistCreateRequest,
    SafetyChecklistOut,
    SafetyGuideOut,
    SafetyGuideUpsertRequest,
    SafetyIncidentAdminReviewRequest,
    SafetyIncidentOut,
    SupportRequestAdminUpdate,
    SupportRequestCreate,
    TrainingCertificateOut,
    TrainingCourseCreateRequest,
    TrainingCourseDetailOut,
    TrainingCourseSummaryOut,
    TrainingEnrollmentSummaryOut,
    WelfareSchemeOut,
    WelfareSchemeUpsertRequest,
    WorkerProfileOut,
    WorkerProfileUpdateRequest,
    WorkerSupportRequestOut,
)
from app.services import worker_welfare_service

router = APIRouter()


# ---------------------------------------------------------------------------
# PART A — Worker Digital Profile
# ---------------------------------------------------------------------------


@router.get("/profile", response_model=WorkerProfileOut)
def get_my_worker_profile(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkerProfileOut:
    return worker_welfare_service.get_worker_profile(db, current_user)


@router.put("/profile", response_model=WorkerProfileOut)
def update_my_worker_profile(
    payload: WorkerProfileUpdateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkerProfileOut:
    return worker_welfare_service.update_worker_profile(db, current_user, payload)


# ---------------------------------------------------------------------------
# PART B — Worker Training & Certification
# ---------------------------------------------------------------------------


@router.get("/training/courses", response_model=List[TrainingCourseSummaryOut])
def list_training_courses(
    category: Optional[str] = Query(default=None),
    level: Optional[str] = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[TrainingCourseSummaryOut]:
    return worker_welfare_service.list_courses(
        db, current_user, category=category, level=level
    )


@router.get("/training/courses/{course_id}", response_model=TrainingCourseDetailOut)
def get_training_course_detail(
    course_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TrainingCourseDetailOut:
    return worker_welfare_service.get_course_detail(db, current_user, course_id)


@router.post(
    "/admin/training/courses",
    response_model=TrainingCourseDetailOut,
    status_code=status.HTTP_201_CREATED,
)
def create_training_course_admin(
    payload: TrainingCourseCreateRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> TrainingCourseDetailOut:
    return worker_welfare_service.create_course_admin(db, admin_user, payload)


@router.post(
    "/training/courses/{course_id}/enroll",
    response_model=TrainingEnrollmentSummaryOut,
)
def enroll_training_course(
    course_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TrainingEnrollmentSummaryOut:
    return worker_welfare_service.enroll_in_course(db, current_user, course_id)


@router.post(
    "/training/courses/{course_id}/lessons/{lesson_id}/complete",
    response_model=TrainingEnrollmentSummaryOut,
)
def complete_training_lesson(
    course_id: str,
    lesson_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> TrainingEnrollmentSummaryOut:
    return worker_welfare_service.complete_lesson(
        db, current_user, course_id, lesson_id
    )


@router.post(
    "/training/courses/{course_id}/quiz",
    response_model=QuizSubmitResponse,
)
def submit_training_quiz(
    course_id: str,
    payload: QuizSubmitRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> QuizSubmitResponse:
    return worker_welfare_service.submit_quiz(db, current_user, course_id, payload)


@router.get("/training/certificates", response_model=List[TrainingCertificateOut])
def get_my_certificates(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[TrainingCertificateOut]:
    return worker_welfare_service.list_my_certificates(db, current_user)


# ---------------------------------------------------------------------------
# PART C — Safety Checklists, Guides & Incident Reporting
# ---------------------------------------------------------------------------


@router.get("/safety/guides", response_model=List[SafetyGuideOut])
def list_safety_guides(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[SafetyGuideOut]:
    return worker_welfare_service.list_safety_guides(db, current_user)


@router.post("/admin/safety/guides", response_model=SafetyGuideOut)
def upsert_safety_guide_admin(
    payload: SafetyGuideUpsertRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> SafetyGuideOut:
    return worker_welfare_service.upsert_safety_guide_admin(db, admin_user, payload)


@router.post(
    "/safety/checklists",
    response_model=SafetyChecklistOut,
    status_code=status.HTTP_201_CREATED,
)
def submit_daily_safety_checklist(
    payload: SafetyChecklistCreateRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SafetyChecklistOut:
    return worker_welfare_service.log_safety_checklist(db, current_user, payload)


@router.get("/safety/checklists", response_model=List[SafetyChecklistOut])
def list_my_safety_checklists(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[SafetyChecklistOut]:
    return worker_welfare_service.list_my_checklists(db, current_user)


@router.post(
    "/safety/incidents",
    response_model=SafetyIncidentOut,
    status_code=status.HTTP_201_CREATED,
)
async def report_safety_incident(
    hazard_category: str = Form(...),
    report_type: str = Form(default="near_miss"),
    description: str = Form(...),
    approx_work_area: Optional[str] = Form(default=None),
    evidence: Optional[UploadFile] = File(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SafetyIncidentOut:
    ev_bytes = await evidence.read() if evidence is not None else None
    return worker_welfare_service.submit_safety_incident(
        db,
        current_user,
        hazard_category=hazard_category,
        report_type=report_type,
        description=description,
        approx_work_area=approx_work_area,
        evidence_bytes=ev_bytes,
    )


@router.get("/safety/incidents", response_model=List[SafetyIncidentOut])
def list_safety_incidents(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[SafetyIncidentOut]:
    return worker_welfare_service.list_incidents(db, current_user)


@router.get("/safety/incidents/{incident_id}/evidence")
def download_safety_incident_evidence(
    incident_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    path, mime = worker_welfare_service.resolve_incident_evidence_path(
        db, current_user, incident_id
    )
    return FileResponse(path=str(path), media_type=mime)


@router.patch("/admin/safety/incidents/{incident_id}", response_model=SafetyIncidentOut)
def review_safety_incident_admin(
    incident_id: str,
    payload: SafetyIncidentAdminReviewRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> SafetyIncidentOut:
    return worker_welfare_service.review_incident_admin(
        db, admin_user, incident_id, payload
    )


# ---------------------------------------------------------------------------
# PART D — Verified Welfare Scheme Catalogue
# ---------------------------------------------------------------------------


@router.get("/schemes", response_model=List[WelfareSchemeOut])
def list_welfare_schemes(
    category: Optional[str] = Query(default=None),
    search: Optional[str] = Query(default=None),
    saved_only: bool = Query(default=False),
    include_unverified: bool = Query(default=False),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[WelfareSchemeOut]:
    return worker_welfare_service.list_welfare_schemes(
        db,
        current_user,
        category=category,
        search=search,
        saved_only=saved_only,
        include_unverified_or_expired=include_unverified,
    )


@router.post("/schemes/{scheme_id}/save", response_model=WelfareSchemeOut)
def toggle_save_welfare_scheme(
    scheme_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WelfareSchemeOut:
    return worker_welfare_service.toggle_save_scheme(db, current_user, scheme_id)


@router.post(
    "/admin/schemes",
    response_model=WelfareSchemeOut,
    status_code=status.HTTP_201_CREATED,
)
def create_welfare_scheme_admin(
    payload: WelfareSchemeUpsertRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> WelfareSchemeOut:
    return worker_welfare_service.upsert_welfare_scheme_admin(db, admin_user, payload)


@router.put("/admin/schemes/{scheme_id}", response_model=WelfareSchemeOut)
def update_welfare_scheme_admin(
    scheme_id: str,
    payload: WelfareSchemeUpsertRequest,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> WelfareSchemeOut:
    return worker_welfare_service.upsert_welfare_scheme_admin(
        db, admin_user, payload, scheme_id=scheme_id
    )


# ---------------------------------------------------------------------------
# PART E — Worker Support & Referral Requests
# ---------------------------------------------------------------------------


@router.post(
    "/support-requests",
    response_model=WorkerSupportRequestOut,
    status_code=status.HTTP_201_CREATED,
)
def create_worker_support_request(
    payload: SupportRequestCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> WorkerSupportRequestOut:
    return worker_welfare_service.create_support_request(db, current_user, payload)


@router.get("/support-requests", response_model=List[WorkerSupportRequestOut])
def list_my_worker_support_requests(
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[WorkerSupportRequestOut]:
    return worker_welfare_service.list_my_support_requests(db, current_user)


@router.get("/admin/support-requests", response_model=List[AdminSupportRequestOut])
def list_admin_worker_support_requests(
    status_filter: Optional[str] = Query(default=None),
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> List[AdminSupportRequestOut]:
    return worker_welfare_service.list_all_support_requests_admin(
        db, status_filter=status_filter
    )


@router.patch(
    "/admin/support-requests/{request_id}",
    response_model=AdminSupportRequestOut,
)
def update_admin_worker_support_request(
    request_id: str,
    payload: SupportRequestAdminUpdate,
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> AdminSupportRequestOut:
    return worker_welfare_service.admin_update_support_request(
        db, admin_user, request_id, payload
    )


# ---------------------------------------------------------------------------
# PART F — Collective Group Initiatives Integration
# ---------------------------------------------------------------------------


@router.post(
    "/group-initiatives",
    response_model=GroupInitiativeOut,
    status_code=status.HTTP_201_CREATED,
)
def create_group_initiative(
    payload: GroupInitiativeCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> GroupInitiativeOut:
    return worker_welfare_service.create_group_initiative(db, current_user, payload)


@router.get("/group-initiatives", response_model=List[GroupInitiativeOut])
def list_group_initiatives(
    group_id: Optional[str] = Query(default=None),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> List[GroupInitiativeOut]:
    return worker_welfare_service.list_group_initiatives(
        db, current_user, group_id=group_id
    )


@router.post(
    "/group-initiatives/{initiative_id}/attend",
    response_model=GroupInitiativeOut,
)
def attend_group_initiative(
    initiative_id: str,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> GroupInitiativeOut:
    return worker_welfare_service.mark_group_attendance(
        db, current_user, initiative_id
    )


@router.post(
    "/admin/group-initiatives/{initiative_id}/review",
    response_model=GroupInitiativeOut,
)
def review_group_initiative_admin(
    initiative_id: str,
    admin_reviewed: bool = Query(default=True),
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> GroupInitiativeOut:
    return worker_welfare_service.admin_review_group_initiative(
        db, admin_user, initiative_id, admin_reviewed=admin_reviewed
    )


# ---------------------------------------------------------------------------
# PART G — Admin Programme Analytics
# ---------------------------------------------------------------------------


@router.get("/admin/analytics", response_model=ProgrammeAnalyticsOut)
def get_admin_programme_analytics(
    admin_user: User = Depends(require_roles(UserRole.admin.value)),
    db: Session = Depends(get_db),
) -> ProgrammeAnalyticsOut:
    return worker_welfare_service.get_admin_programme_analytics(db)
