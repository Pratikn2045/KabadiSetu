"""Service layer for Phase 7: Worker Profiles, Multilingual Training, Safety, Welfare Schemes, Support & Group Initiatives."""

from __future__ import annotations

import io
import json
import uuid
from datetime import date, datetime, timezone
from pathlib import Path
from typing import Dict, List, Optional, Tuple

from fastapi import HTTPException, status
from PIL import Image
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.config import BACKEND_ROOT
from app.models.collector_pooling import CollectorGroup, CollectorGroupMember
from app.models.user import AuditLog, User, UserRole
from app.models.worker_welfare import (
    HAZARD_CATEGORIES,
    TRAINING_CATEGORIES,
    GroupInitiativeAttendance,
    GroupWorkerInitiative,
    SafetyChecklistLog,
    SafetyGuide,
    SafetyIncidentReport,
    TrainingCertificate,
    TrainingCourse,
    TrainingEnrollment,
    TrainingLesson,
    WelfareScheme,
    WorkerProfile,
    WorkerSavedScheme,
    WorkerSupportRequest,
)
from app.schemas.worker_welfare import (
    AdminSupportRequestOut,
    GroupInitiativeCreate,
    GroupInitiativeOut,
    GroupMembershipSummary,
    ProgrammeAnalyticsOut,
    QuizQuestionPublic,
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
    TrainingLessonOut,
    WelfareSchemeOut,
    WelfareSchemeUpsertRequest,
    WorkerProfileOut,
    WorkerProfileUpdateRequest,
    WorkerSupportRequestOut,
)

SAFETY_EVIDENCE_DIR = BACKEND_ROOT / "uploads" / "safety_evidence"
MAX_EVIDENCE_BYTES = 5 * 1024 * 1024
SAFETY_CATEGORIES = {"ppe", "safe_handling", "fire_chemical_hazard", "first_aid"}

DEFAULT_COURSES_DATA = [
    {
        "slug": "waste-segregation-basics",
        "category": "waste_segregation",
        "level": "beginner",
        "audience_role": "all_workers",
        "title_en": "Dry, Wet & Hazardous Waste Segregation Basics",
        "title_hi": "सूखा, गीला और खतरनाक कचरा पृथक्करण",
        "title_mr": "सुका, ओला आणि धोकादायक कचरा वर्गीकरण",
        "summary_en": "Identify the six KabadiSetu waste streams cleanly so recyclers accept materials without contamination deductions.",
        "summary_hi": "कबाड़ीसेतु की 6 प्रमुख श्रेणियों को साफ-साफ अलग करना सीखें ताकि कटौती न हो।",
        "summary_mr": "कचऱ्याचे ६ प्रकार स्वच्छपणे वेगळे करणे शिका जेणेकरून रीसायक्लर कपात करणार नाहीत.",
        "objectives": [
            "Separate clean dry plastic, paper, metal and glass from wet organic waste.",
            "Isolate batteries and broken e-waste from regular household scrap.",
        ],
        "estimated_minutes": 12,
        "pass_score_pct": 70,
        "lessons": [
            {
                "order_index": 0,
                "lesson_type": "image_guide",
                "title_en": "Six Core Recyclable & Organic Streams",
                "title_hi": "छह मुख्य कचरा श्रेणियां",
                "title_mr": "सहा मुख्य कचरा प्रकार",
                "content_en": "Keep dry PET/HDPE plastic, dry cardboard/paper, metal scrap and intact glass in clean bags. Never mix wet kitchen waste with paper or electronics.",
                "content_hi": "सूखा प्लास्टिक, गत्ता/कागज, धातु और साफ कांच अलग रखें। गीला कचरा कागज या ई-वेस्ट में न मिलाएं।",
                "content_mr": "सुका प्लास्टिक, कागद/पुठ्ठा, धातू आणि काच वेगळी ठेवा. ओला कचरा कागद किंवा ई-वेस्टमध्ये मिसळू नका.",
            },
            {
                "order_index": 1,
                "lesson_type": "text",
                "title_en": "Why Clean Segregation Increases Net Earnings",
                "title_hi": "साफ छंटाई से शुद्ध कमाई कैसे बढ़ती है",
                "title_mr": "स्वच्छ वर्गीकरणामुळे निव्वळ उत्पन्न कसे वाढते",
                "content_en": "Mixed or wet bales face 10-35% moisture and contamination deductions at mandi buyers. Pre-sorting at pickup protects your margin.",
                "content_hi": "गीले या मिले कचरे पर खरीदार 10-35% वजन कटौती करते हैं। साफ छंटाई आपकी आय बचाती है।",
                "content_mr": "ओल्या किंवा मिश्रित मालावर खरेदीदार १०-३५% कपात करतात. जागेवर वर्गीकरण केल्यास तुमचा नफा वाचतो.",
            },
        ],
        "quiz_questions": [
            {
                "question_id": "q1",
                "prompt_en": "What happens if wet food waste is mixed into dry cardboard bundles?",
                "prompt_hi": "सूखे गत्ते में गीला कचरा मिलाने से क्या होता है?",
                "prompt_mr": "सुक्या पुठ्ठ्यात ओला कचरा मिसळल्यास काय होते?",
                "options_en": [
                    "Paper fibers weaken and buyers cut price for contamination",
                    "Cardboard weighs more and always earns more",
                ],
                "options_hi": [
                    "कागज खराब होता है और खरीदार कटौती करते हैं",
                    "गत्ता हमेशा ज्यादा दाम पर बिकता है",
                ],
                "options_mr": [
                    "कागद खराब होतो आणि खरेदीदार दर कपात करतात",
                    "पुठ्ठ्याला नेहमीच जास्त भाव मिळतो",
                ],
                "correct_index": 0,
            },
            {
                "question_id": "q2",
                "prompt_en": "Where should used batteries and small electronics go?",
                "prompt_hi": "पुरानी बैटरी और इलेक्ट्रॉनिक कचरा कहां रखना चाहिए?",
                "prompt_mr": "जुन्या बॅटरी आणि ई-कचरा कुठे ठेवावा?",
                "options_en": [
                    "Mixed inside wet organic compost sacks",
                    "Isolated cleanly in the E-Waste container",
                ],
                "options_hi": [
                    "गीले कचरे के साथ",
                    "ई-वेस्ट बॉक्स में अलग सुरक्षित रखें",
                ],
                "options_mr": [
                    "ओल्या कचऱ्याच्या पिशवीत",
                    "ई-वेस्ट विभागात सुरक्षितपणे वेगळा ठेवा",
                ],
                "correct_index": 1,
            },
        ],
    },
    {
        "slug": "ppe-and-safe-scrap-handling",
        "category": "ppe",
        "level": "beginner",
        "audience_role": "all_workers",
        "title_en": "PPE & Safe Material Handling for Collectors & Sorters",
        "title_hi": "पीपीई (सुरक्षा उपकरण) और सुरक्षित कचरा हैंडलिंग",
        "title_mr": "पीपीई (सुरक्षा साधने) व सुरक्षित कचरा हाताळणी",
        "summary_en": "Prevent cuts, glass punctures, dust inhalation, and back strain using gloves, footwear, masks, and safe lifting.",
        "summary_hi": "दस्ताने, सुरक्षित जूते, मास्क और सही तरीके से उठाने से चोट व धूल से बचें।",
        "summary_mr": "हातमोजे, बूट, मास्क आणि योग्य उचलण्याच्या पद्धतीमुळे इजा व धूळ टाळा.",
        "objectives": [
            "Wear puncture-resistant gloves, closed shoes and dust masks before sorting.",
            "Inspect sacks visually for sharp glass or needles before reaching inside.",
        ],
        "estimated_minutes": 15,
        "pass_score_pct": 70,
        "lessons": [
            {
                "order_index": 0,
                "lesson_type": "image_guide",
                "title_en": "Essential Daily PPE Check",
                "title_hi": "दैनिक सुरक्षा उपकरण जांच",
                "title_mr": "दैनंदिन सुरक्षा साधनांची तपासणी",
                "content_en": "Check gloves for tears, wear closed rubber-sole shoes, and use a mask in dusty sorting sheds. Never reach blindly into sealed sacks.",
                "content_hi": "कटे-फटे दस्ताने न पहनें, बंद जूते पहनें, धूल वाली जगह मास्क लगाएं और बिना देखे बोरे में हाथ न डालें।",
                "content_mr": "फाटलेले हातमोजे वापरू नका, बंद बूट वापरा, धुळीत मास्क घाला आणि न पाहता पोत्यात हात घालू नका.",
            },
            {
                "order_index": 1,
                "lesson_type": "text",
                "title_en": "Handling Broken Glass, Lithium Batteries & Chemicals",
                "title_hi": "टूटा कांच, बैटरी और केमिकल की सुरक्षित संभाल",
                "title_mr": "फुटलेली काच, बॅटरी व रसायनांची हाताळणी",
                "content_en": "Never crush swollen lithium batteries; isolate them away from heat. Use a brush/scoop for broken glass instead of bare fingers.",
                "content_hi": "फूली हुई बैटरी को न दबाएं और आग/गर्मी से दूर रखें। कांच उठाने के लिए झाड़ू-सूप का उपयोग करें।",
                "content_mr": "फुगलेली बॅटरी दाबू नका व उष्णतेपासून दूर ठेवा. फुटलेली काच हाताने न उचलता ब्रश/फावड्याने उचला.",
            },
        ],
        "quiz_questions": [
            {
                "question_id": "q1",
                "prompt_en": "Before sorting inside an unknown scrap bag, what is safest?",
                "prompt_hi": "अज्ञात बोरे में छंटाई से पहले सबसे सुरक्षित तरीका क्या है?",
                "prompt_mr": "अनोळखी कचऱ्याचे पोते तपासण्यापूर्वी सर्वात सुरक्षित कृती कोणती?",
                "options_en": [
                    "Tip contents out carefully while wearing gloves and closed shoes",
                    "Reach directly inside bare-handed to pull items out fast",
                ],
                "options_hi": [
                    "दस्ताने व जूते पहनकर बोरे को सावधानी से पलटकर देखें",
                    "सीधे खाली हाथ डालकर तेजी से छंटाई करें",
                ],
                "options_mr": [
                    "हातमोजे व बूट घालून पोते हळूवार रिकामे करून पहा",
                    "थेट रिकाम्या हाताने आत तपासा",
                ],
                "correct_index": 0,
            },
        ],
    },
    {
        "slug": "digital-payments-and-fair-weighing",
        "category": "digital_payments",
        "level": "intermediate",
        "audience_role": "collector",
        "title_en": "Scrap Weighing Verification, Digital Payments & Fair Negotiation",
        "title_hi": "सही तौल जांच, डिजिटल भुगतान और उचित मोलभाव",
        "title_mr": "अचूक वजन तपासणी, डिजिटल पेमेंट व योग्य वाटाघाटी",
        "summary_en": "Verify tare weight, record every transaction in KabadiSetu Business Hub, and check net return before selling.",
        "summary_hi": "खाली बोरे का वजन (टारे) जांचें, डिजिटल भुगतान रिकॉर्ड करें और बेचने से पहले नेट रिटर्न देखें।",
        "summary_mr": "रिकाम्या पोत्याचे वजन तपासा, डिजिटल पेमेंट नोंदवा आणि विक्रीपूर्वी निव्वळ नफा तपासा.",
        "objectives": [
            "Check zero-tare balance before weighing scrap bundles.",
            "Record partial vs full UPI/cash payments cleanly without losing customer dues.",
        ],
        "estimated_minutes": 14,
        "pass_score_pct": 70,
        "lessons": [
            {
                "order_index": 0,
                "lesson_type": "text",
                "title_en": "Scale Zero Check & Tare Weight",
                "title_hi": "कांटे का शून्य और टारे वजन",
                "title_mr": "वजनकाट्याचा शून्य व बारदाना वजन",
                "content_en": "Always confirm the digital scale reads 0.00 kg before placing scrap, and note bag/carton weight deductions explicitly.",
                "content_hi": "तौल से पहले कांटा 0.00 पर जांचें और बारदाने की कटौती लिखकर तय करें।",
                "content_mr": "वजन करण्यापूर्वी काटा ०.०० वर आहे याची खात्री करा आणि बारदाना कपात स्पष्टपणे नोंदवा.",
            },
        ],
        "quiz_questions": [
            {
                "question_id": "q1",
                "prompt_en": "What should you confirm before loading scrap onto a weighing scale?",
                "prompt_hi": "कांटे पर माल रखने से पहले क्या जांचना चाहिए?",
                "prompt_mr": "काट्यावर माल ठेवण्यापूर्वी काय तपासावे?",
                "options_en": [
                    "That the scale is calibrated at 0.00 kg on level ground",
                    "Guess weight from look without weighing",
                ],
                "options_hi": [
                    "कांटा समतल जमीन पर 0.00 दिखा रहा हो",
                    "अंदाजे से तौल मान लेना",
                ],
                "options_mr": [
                    "काटा सपाट जमिनीवर ०.०० दाखवत आहे का ते पहावे",
                    "अंदाजाने वजन मानावे",
                ],
                "correct_index": 0,
            },
        ],
    },
]

DEFAULT_SAFETY_GUIDES_DATA = [
    {
        "category": "ppe",
        "title_en": "Daily PPE & Sharp-Hazard Safety Guide",
        "title_hi": "दैनिक पीपीई व नुकीले कचरे से सुरक्षा मार्गदर्शिका",
        "title_mr": "दैनंदिन पीपीई व टोकदार कचरा सुरक्षा मार्गदर्शक",
        "body_en": "Wear puncture-resistant gloves, closed shoes, and dust mask when sorting glass, metal edges, or dusty paper bundles. Isolate chemical bottles, sharp medical needles, and swollen batteries in a separate rigid box.",
        "body_hi": "कांच, लोहा व धूल छांटते समय मजबूत दस्ताने, बंद जूते और मास्क पहनें। केमिकल की बोतलें, सुइयां और फूली बैटरियां अलग मजबूत डिब्बे में रखें।",
        "body_mr": "काच, लोखंड व धूळ निवडताना मजबूत हातमोजे, बंद बूट आणि मास्क वापरा. रसायनांच्या बाटल्या, सुया व फुगलेल्या बॅटरी वेगळ्या मजबूत डब्यात ठेवा.",
        "ppe_items": [
            "Cut-resistant / heavy work gloves",
            "Closed protective footwear",
            "Dust mask or respirator in dry sorting sheds",
            "Reflective vest during roadside dawn/dusk collection",
        ],
        "emergency_notice_en": "Informational safety guidance only — never a substitute for medical care. Call 112 / 108 immediately for cuts, burns, chemical splashes, or breathing distress.",
        "emergency_notice_hi": "यह केवल सामान्य सुरक्षा जानकारी है, चिकित्सा उपचार का विकल्प नहीं। चोट, जलन या सांस की तकलीफ में तुरंत 112 / 108 पर कॉल करें।",
        "emergency_notice_mr": "ही केवळ माहितीपर सुरक्षा मार्गदर्शिका आहे, वैद्यकीय उपचाराचा पर्याय नाही. दुखापत, भाजणे किंवा श्वासोच्छ्वासाचा त्रास झाल्यास तात्काळ ११२ / १०८ वर संपर्क साधा.",
    },
    {
        "category": "fire_chemical_hazard",
        "title_en": "Fire, Battery & Chemical Hazard Awareness",
        "title_hi": "आग, बैटरी और केमिकल खतरे की चेतावनी",
        "title_mr": "आग, बॅटरी व रासायनिक धोक्यांबाबत जागरूकता",
        "body_en": "Never puncture lithium-ion batteries or burn PVC/coated wires in open fires. Store solvent drums tightly sealed away from sparks and electrical panels.",
        "body_hi": "लिथियम बैटरी को कभी न तोड़ें और पीवीसी तार न जलाएं। केमिकल डिब्बों को चिंगारी व बिजली के बोर्ड से दूर रखें।",
        "body_mr": "लिथियम बॅटरी कधीही फोडू नका आणि प्लास्टिक वायर जाळू नका. रासायनिक डबे ठिणगी व विजेच्या बोर्डपासून दूर ठेवा.",
        "ppe_items": [
            "Dry sand bucket or ABC fire extinguisher near e-waste bays",
            "Chemical splash goggles when checking sealed drums",
        ],
        "emergency_notice_en": "If smoke, battery thermal venting, or fire starts: evacuate upwind immediately and call Fire Service (101) / Emergency (112).",
        "emergency_notice_hi": "धुआं, बैटरी फटने या आग की स्थिति में तुरंत खुली हवा में बाहर निकलें और फायर सर्विस (101) / 112 पर कॉल करें।",
        "emergency_notice_mr": "धूर, बॅटरी फुटणे किंवा आग लागल्यास तात्काळ सुरक्षित बाहेर पडा आणि अग्निशमन दल (१०१) / ११२ ला कॉल करा.",
    },
]


def _utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _loads_str_list(raw: Optional[str]) -> List[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(x).strip() for x in parsed if str(x).strip()]
    except Exception:
        pass
    return []


def _ensure_worker_capable_user(user: User) -> None:
    if user.role not in (UserRole.kabadiwala.value, UserRole.recycler.value, UserRole.admin.value):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Informal worker support modules are restricted to collector, recycler, or admin accounts.",
        )


def ensure_default_learning_content(db: Session) -> None:
    """Idempotently seed baseline EN/HI/MR training courses and safety guides (never schemes)."""
    existing_slugs = {
        row[0] for row in db.execute(select(TrainingCourse.slug)).all()
    }
    now = _utcnow()
    added_any = False

    for c_data in DEFAULT_COURSES_DATA:
        if c_data["slug"] in existing_slugs:
            continue
        course = TrainingCourse(
            slug=c_data["slug"],
            category=c_data["category"],
            level=c_data["level"],
            audience_role=c_data["audience_role"],
            title_en=c_data["title_en"],
            title_hi=c_data.get("title_hi"),
            title_mr=c_data.get("title_mr"),
            summary_en=c_data["summary_en"],
            summary_hi=c_data.get("summary_hi"),
            summary_mr=c_data.get("summary_mr"),
            objectives_json=json.dumps(c_data.get("objectives", [])),
            quiz_questions_json=json.dumps(c_data.get("quiz_questions", [])),
            estimated_minutes=c_data["estimated_minutes"],
            pass_score_pct=c_data["pass_score_pct"],
            offline_cacheable=True,
            is_published=True,
            created_at=now,
            updated_at=now,
        )
        db.add(course)
        db.flush()
        for l_data in c_data["lessons"]:
            db.add(
                TrainingLesson(
                    course_id=course.id,
                    order_index=l_data["order_index"],
                    lesson_type=l_data["lesson_type"],
                    title_en=l_data["title_en"],
                    title_hi=l_data.get("title_hi"),
                    title_mr=l_data.get("title_mr"),
                    content_en=l_data["content_en"],
                    content_hi=l_data.get("content_hi"),
                    content_mr=l_data.get("content_mr"),
                )
            )
        added_any = True

    guides_count = db.scalar(select(func.count(SafetyGuide.id))) or 0
    if guides_count == 0:
        for g_data in DEFAULT_SAFETY_GUIDES_DATA:
            db.add(
                SafetyGuide(
                    category=g_data["category"],
                    title_en=g_data["title_en"],
                    title_hi=g_data.get("title_hi"),
                    title_mr=g_data.get("title_mr"),
                    body_en=g_data["body_en"],
                    body_hi=g_data.get("body_hi"),
                    body_mr=g_data.get("body_mr"),
                    ppe_items_json=json.dumps(g_data.get("ppe_items", [])),
                    emergency_notice_en=g_data["emergency_notice_en"],
                    emergency_notice_hi=g_data.get("emergency_notice_hi"),
                    emergency_notice_mr=g_data.get("emergency_notice_mr"),
                    is_active=True,
                    updated_at=now,
                )
            )
        added_any = True

    if added_any:
        db.commit()


# ---------------------------------------------------------------------------
# PART A — Worker Digital Profile
# ---------------------------------------------------------------------------


def _build_worker_profile_out(
    db: Session,
    user: User,
    profile: WorkerProfile,
) -> WorkerProfileOut:
    memberships = db.execute(
        select(CollectorGroupMember, CollectorGroup)
        .join(CollectorGroup, CollectorGroup.id == CollectorGroupMember.group_id)
        .where(
            CollectorGroupMember.user_id == user.id,
            CollectorGroupMember.status == "active",
        )
    ).all()

    group_summaries = [
        GroupMembershipSummary(
            group_id=grp.id,
            group_name=grp.name,
            member_role=mem.member_role,
            status=mem.status,
        )
        for mem, grp in memberships
    ]

    completed_courses_count = (
        db.scalar(
            select(func.count(TrainingEnrollment.id)).where(
                TrainingEnrollment.user_id == user.id,
                TrainingEnrollment.status == "completed",
            )
        )
        or 0
    )
    certificates_count = (
        db.scalar(
            select(func.count(TrainingCertificate.id)).where(
                TrainingCertificate.user_id == user.id,
            )
        )
        or 0
    )

    return WorkerProfileOut(
        id=profile.id,
        user_id=user.id,
        role=user.role,
        display_name=profile.display_name,
        preferred_language=profile.preferred_language,  # type: ignore[arg-type]
        support_notification_language=profile.support_notification_language,  # type: ignore[arg-type]
        worker_type=profile.worker_type,  # type: ignore[arg-type]
        experience_years=profile.experience_years,
        work_areas=_loads_str_list(profile.work_areas_json),
        work_categories=_loads_str_list(profile.work_categories_json),
        skills=_loads_str_list(profile.skills_json),
        cooperative_affiliation=profile.cooperative_affiliation,
        collector_groups=group_summaries,
        safety_trained=profile.safety_trained,
        last_safety_training_at=profile.last_safety_training_at,
        completed_courses_count=int(completed_courses_count),
        certificates_count=int(certificates_count),
        support_status=profile.support_status,
        updated_at=profile.updated_at,
    )


def get_or_create_worker_profile(db: Session, user: User) -> WorkerProfile:
    _ensure_worker_capable_user(user)
    profile = db.scalar(select(WorkerProfile).where(WorkerProfile.user_id == user.id))
    if profile is None:
        now = _utcnow()
        profile = WorkerProfile(
            user_id=user.id,
            display_name=user.full_name,
            preferred_language="en",
            support_notification_language="en",
            worker_type="scrap_aggregator" if user.role == UserRole.recycler.value else "independent_collector",
            created_at=now,
            updated_at=now,
        )
        db.add(profile)
        db.commit()
        db.refresh(profile)
    return profile


def get_worker_profile(db: Session, user: User) -> WorkerProfileOut:
    profile = get_or_create_worker_profile(db, user)
    return _build_worker_profile_out(db, user, profile)


def update_worker_profile(
    db: Session,
    user: User,
    payload: WorkerProfileUpdateRequest,
) -> WorkerProfileOut:
    profile = get_or_create_worker_profile(db, user)
    if payload.display_name is not None:
        profile.display_name = payload.display_name.strip()
    if payload.preferred_language is not None:
        profile.preferred_language = payload.preferred_language
    if payload.support_notification_language is not None:
        profile.support_notification_language = payload.support_notification_language
    if payload.worker_type is not None:
        profile.worker_type = payload.worker_type
    if payload.experience_years is not None:
        profile.experience_years = payload.experience_years
    if payload.work_areas is not None:
        profile.work_areas_json = json.dumps([x.strip() for x in payload.work_areas if x.strip()])
    if payload.work_categories is not None:
        profile.work_categories_json = json.dumps(
            [x.strip() for x in payload.work_categories if x.strip()]
        )
    if payload.skills is not None:
        profile.skills_json = json.dumps([x.strip() for x in payload.skills if x.strip()])
    if payload.cooperative_affiliation is not None:
        profile.cooperative_affiliation = payload.cooperative_affiliation.strip() or None

    profile.updated_at = _utcnow()
    db.commit()
    db.refresh(profile)
    return _build_worker_profile_out(db, user, profile)


# ---------------------------------------------------------------------------
# PART B — Worker Training, Quizzes & Certification
# ---------------------------------------------------------------------------


def _serialize_enrollment(e: TrainingEnrollment) -> TrainingEnrollmentSummaryOut:
    return TrainingEnrollmentSummaryOut(
        id=e.id,
        course_id=e.course_id,
        user_id=e.user_id,
        status=e.status,
        completed_lesson_ids=_loads_str_list(e.completed_lesson_ids_json),
        progress_pct=e.progress_pct,
        quiz_score_pct=e.quiz_score_pct,
        quiz_passed=e.quiz_passed,
        quiz_attempts=e.quiz_attempts,
        enrolled_at=e.enrolled_at,
        completed_at=e.completed_at,
    )


def _serialize_course_summary(
    course: TrainingCourse,
    enrollment: Optional[TrainingEnrollment],
) -> TrainingCourseSummaryOut:
    try:
        quiz_raw = json.loads(course.quiz_questions_json or "[]")
    except Exception:
        quiz_raw = []
    return TrainingCourseSummaryOut(
        id=course.id,
        slug=course.slug,
        category=course.category,
        level=course.level,
        audience_role=course.audience_role,
        title_en=course.title_en,
        title_hi=course.title_hi,
        title_mr=course.title_mr,
        summary_en=course.summary_en,
        summary_hi=course.summary_hi,
        summary_mr=course.summary_mr,
        objectives=_loads_str_list(course.objectives_json),
        estimated_minutes=course.estimated_minutes,
        pass_score_pct=course.pass_score_pct,
        offline_cacheable=course.offline_cacheable,
        is_published=course.is_published,
        content_version=course.content_version,
        lessons_count=len(course.lessons),
        quiz_count=len(quiz_raw),
        enrollment=_serialize_enrollment(enrollment) if enrollment else None,
    )


def _serialize_course_detail(
    course: TrainingCourse,
    enrollment: Optional[TrainingEnrollment],
) -> TrainingCourseDetailOut:
    summary = _serialize_course_summary(course, enrollment)
    try:
        quiz_raw = json.loads(course.quiz_questions_json or "[]")
    except Exception:
        quiz_raw = []
    public_quiz = [
        QuizQuestionPublic(
            question_id=str(q.get("question_id", "")),
            prompt_en=str(q.get("prompt_en", "")),
            prompt_hi=q.get("prompt_hi"),
            prompt_mr=q.get("prompt_mr"),
            options_en=[str(opt) for opt in q.get("options_en", [])],
            options_hi=q.get("options_hi"),
            options_mr=q.get("options_mr"),
        )
        for q in quiz_raw
        if isinstance(q, dict)
    ]
    lessons = [
        TrainingLessonOut(
            id=l.id,
            order_index=l.order_index,
            lesson_type=l.lesson_type,
            title_en=l.title_en,
            title_hi=l.title_hi,
            title_mr=l.title_mr,
            content_en=l.content_en,
            content_hi=l.content_hi,
            content_mr=l.content_mr,
            media_reference=l.media_reference,
        )
        for l in sorted(course.lessons, key=lambda x: x.order_index)
    ]
    return TrainingCourseDetailOut(
        **summary.model_dump(),
        lessons=lessons,
        quiz_questions=public_quiz,
    )


def list_courses(
    db: Session,
    user: User,
    category: Optional[str] = None,
    level: Optional[str] = None,
) -> List[TrainingCourseSummaryOut]:
    _ensure_worker_capable_user(user)
    ensure_default_learning_content(db)

    query = db.query(TrainingCourse)
    if user.role != UserRole.admin.value:
        query = query.filter(TrainingCourse.is_published.is_(True))
    if category:
        query = query.filter(TrainingCourse.category == category.strip().lower())
    if level:
        query = query.filter(TrainingCourse.level == level.strip().lower())

    courses = query.order_by(TrainingCourse.created_at.asc()).all()
    enrollments = {
        e.course_id: e
        for e in db.query(TrainingEnrollment)
        .filter(TrainingEnrollment.user_id == user.id)
        .all()
    }
    return [_serialize_course_summary(c, enrollments.get(c.id)) for c in courses]


def get_course_detail(db: Session, user: User, course_id: str) -> TrainingCourseDetailOut:
    _ensure_worker_capable_user(user)
    ensure_default_learning_content(db)
    course = db.get(TrainingCourse, course_id)
    if not course or (not course.is_published and user.role != UserRole.admin.value):
        raise HTTPException(status_code=404, detail="Training course not found.")
    enrollment = db.scalar(
        select(TrainingEnrollment).where(
            TrainingEnrollment.course_id == course.id,
            TrainingEnrollment.user_id == user.id,
        )
    )
    return _serialize_course_detail(course, enrollment)


def create_course_admin(
    db: Session,
    admin_user: User,
    payload: TrainingCourseCreateRequest,
) -> TrainingCourseDetailOut:
    if db.scalar(select(TrainingCourse.id).where(TrainingCourse.slug == payload.slug)):
        raise HTTPException(status_code=409, detail="Course slug already exists.")

    for q in payload.quiz_questions:
        if q.correct_index >= len(q.options_en):
            raise HTTPException(
                status_code=400,
                detail=f"Quiz question '{q.question_id}' has out-of-range correct_index.",
            )

    now = _utcnow()
    course = TrainingCourse(
        slug=payload.slug.strip(),
        category=payload.category,
        level=payload.level,
        audience_role=payload.audience_role,
        title_en=payload.title_en.strip(),
        title_hi=payload.title_hi,
        title_mr=payload.title_mr,
        summary_en=payload.summary_en.strip(),
        summary_hi=payload.summary_hi,
        summary_mr=payload.summary_mr,
        objectives_json=json.dumps(payload.objectives),
        quiz_questions_json=json.dumps([q.model_dump() for q in payload.quiz_questions]),
        estimated_minutes=payload.estimated_minutes,
        pass_score_pct=payload.pass_score_pct,
        offline_cacheable=payload.offline_cacheable,
        is_published=payload.is_published,
        created_by_user_id=admin_user.id,
        created_at=now,
        updated_at=now,
    )
    db.add(course)
    db.flush()

    for idx, l_in in enumerate(payload.lessons):
        db.add(
            TrainingLesson(
                course_id=course.id,
                order_index=l_in.order_index if l_in.order_index else idx,
                lesson_type=l_in.lesson_type,
                title_en=l_in.title_en.strip(),
                title_hi=l_in.title_hi,
                title_mr=l_in.title_mr,
                content_en=l_in.content_en.strip(),
                content_hi=l_in.content_hi,
                content_mr=l_in.content_mr,
                media_reference=l_in.media_reference,
            )
        )

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_training.course_created",
            resource_type="training_course",
            resource_id=course.id,
            detail=f"slug={course.slug};category={course.category}",
        )
    )
    db.commit()
    db.refresh(course)
    return _serialize_course_detail(course, None)


def enroll_in_course(
    db: Session,
    user: User,
    course_id: str,
) -> TrainingEnrollmentSummaryOut:
    _ensure_worker_capable_user(user)
    ensure_default_learning_content(db)
    course = db.get(TrainingCourse, course_id)
    if not course or not course.is_published:
        raise HTTPException(status_code=404, detail="Published training course not found.")

    existing = db.scalar(
        select(TrainingEnrollment).where(
            TrainingEnrollment.course_id == course.id,
            TrainingEnrollment.user_id == user.id,
        )
    )
    if existing:
        return _serialize_enrollment(existing)

    now = _utcnow()
    enrollment = TrainingEnrollment(
        course_id=course.id,
        user_id=user.id,
        status="enrolled",
        completed_lesson_ids_json="[]",
        progress_pct=0,
        enrolled_at=now,
        updated_at=now,
    )
    db.add(enrollment)
    db.commit()
    db.refresh(enrollment)
    return _serialize_enrollment(enrollment)


def _sync_completion_and_certificate(
    db: Session,
    user: User,
    course: TrainingCourse,
    enrollment: TrainingEnrollment,
) -> Optional[TrainingCertificate]:
    total_lessons = len(course.lessons)
    completed_ids = set(_loads_str_list(enrollment.completed_lesson_ids_json))
    valid_lesson_ids = {l.id for l in course.lessons}
    completed_valid = completed_ids & valid_lesson_ids

    all_lessons_done = total_lessons > 0 and len(completed_valid) >= total_lessons
    lesson_pct = int(round((len(completed_valid) / max(1, total_lessons)) * 70))
    quiz_pct = 30 if enrollment.quiz_passed else 0
    enrollment.progress_pct = min(100, lesson_pct + quiz_pct)

    cert: Optional[TrainingCertificate] = None
    if all_lessons_done and enrollment.quiz_passed:
        enrollment.status = "completed"
        enrollment.progress_pct = 100
        if enrollment.completed_at is None:
            enrollment.completed_at = _utcnow()

        cert = db.scalar(
            select(TrainingCertificate).where(
                TrainingCertificate.enrollment_id == enrollment.id
            )
        )
        if cert is None:
            profile = get_or_create_worker_profile(db, user)
            cert = TrainingCertificate(
                certificate_code=f"KS-TRN-{uuid.uuid4().hex[:8].upper()}",
                enrollment_id=enrollment.id,
                course_id=course.id,
                user_id=user.id,
                holder_name=profile.display_name,
                course_title_en=course.title_en,
                score_pct=enrollment.quiz_score_pct or course.pass_score_pct,
                issued_at=_utcnow(),
            )
            db.add(cert)

        if course.category in SAFETY_CATEGORIES:
            profile = get_or_create_worker_profile(db, user)
            profile.safety_trained = True
            profile.last_safety_training_at = _utcnow()
            profile.updated_at = _utcnow()
    elif len(completed_valid) > 0 or enrollment.quiz_attempts > 0:
        enrollment.status = "in_progress"

    return cert


def complete_lesson(
    db: Session,
    user: User,
    course_id: str,
    lesson_id: str,
) -> TrainingEnrollmentSummaryOut:
    _ensure_worker_capable_user(user)
    course = db.get(TrainingCourse, course_id)
    if not course or not course.is_published:
        raise HTTPException(status_code=404, detail="Training course not found.")

    if not any(l.id == lesson_id for l in course.lessons):
        raise HTTPException(status_code=404, detail="Lesson does not belong to this course.")

    enrollment = db.scalar(
        select(TrainingEnrollment).where(
            TrainingEnrollment.course_id == course.id,
            TrainingEnrollment.user_id == user.id,
        )
    )
    if enrollment is None:
        enrollment = TrainingEnrollment(
            course_id=course.id,
            user_id=user.id,
            status="in_progress",
            completed_lesson_ids_json="[]",
            enrolled_at=_utcnow(),
            updated_at=_utcnow(),
        )
        db.add(enrollment)
        db.flush()

    completed = set(_loads_str_list(enrollment.completed_lesson_ids_json))
    completed.add(lesson_id)
    enrollment.completed_lesson_ids_json = json.dumps(sorted(completed))
    enrollment.updated_at = _utcnow()
    _sync_completion_and_certificate(db, user, course, enrollment)
    db.commit()
    db.refresh(enrollment)
    return _serialize_enrollment(enrollment)


def submit_quiz(
    db: Session,
    user: User,
    course_id: str,
    payload: QuizSubmitRequest,
) -> QuizSubmitResponse:
    _ensure_worker_capable_user(user)
    course = db.get(TrainingCourse, course_id)
    if not course or not course.is_published:
        raise HTTPException(status_code=404, detail="Training course not found.")

    enrollment = db.scalar(
        select(TrainingEnrollment).where(
            TrainingEnrollment.course_id == course.id,
            TrainingEnrollment.user_id == user.id,
        )
    )
    if enrollment is None:
        raise HTTPException(
            status_code=400,
            detail="Please enroll in this course before submitting the assessment quiz.",
        )

    questions = json.loads(course.quiz_questions_json or "[]")
    if not questions:
        raise HTTPException(status_code=400, detail="This course has no assessment quiz.")

    correct = 0
    for q in questions:
        qid = str(q.get("question_id", ""))
        chosen = payload.answers.get(qid)
        if chosen is not None and chosen == q.get("correct_index"):
            correct += 1

    score_pct = int(round((correct / len(questions)) * 100))
    passed = score_pct >= course.pass_score_pct

    enrollment.quiz_attempts += 1
    enrollment.quiz_score_pct = max(enrollment.quiz_score_pct or 0, score_pct)
    if passed:
        enrollment.quiz_passed = True
    enrollment.updated_at = _utcnow()

    cert = _sync_completion_and_certificate(db, user, course, enrollment)
    db.commit()
    db.refresh(enrollment)
    if cert is not None:
        db.refresh(cert)

    valid_lesson_ids = {l.id for l in course.lessons}
    completed_ids = set(_loads_str_list(enrollment.completed_lesson_ids_json))
    all_lessons_done = len(valid_lesson_ids) > 0 and len(completed_ids & valid_lesson_ids) >= len(
        valid_lesson_ids
    )

    if cert is not None:
        msg = f"Course completed with {score_pct}%! Certificate {cert.certificate_code} issued."
    elif passed and not all_lessons_done:
        msg = f"Quiz passed ({score_pct}%). Complete all lessons to unlock your completion certificate."
    else:
        msg = f"Scored {score_pct}% (pass mark: {course.pass_score_pct}%). Review lessons and retry."

    return QuizSubmitResponse(
        enrollment=_serialize_enrollment(enrollment),
        score_pct=score_pct,
        passed=passed,
        pass_score_pct=course.pass_score_pct,
        all_lessons_completed=all_lessons_done,
        certificate=TrainingCertificateOut(
            id=cert.id,
            certificate_code=cert.certificate_code,
            course_id=cert.course_id,
            course_title_en=cert.course_title_en,
            holder_name=cert.holder_name,
            score_pct=cert.score_pct,
            issued_at=cert.issued_at,
        )
        if cert
        else None,
        message=msg,
    )


def list_my_certificates(db: Session, user: User) -> List[TrainingCertificateOut]:
    _ensure_worker_capable_user(user)
    rows = (
        db.query(TrainingCertificate)
        .filter(TrainingCertificate.user_id == user.id)
        .order_by(TrainingCertificate.issued_at.desc())
        .all()
    )
    return [
        TrainingCertificateOut(
            id=c.id,
            certificate_code=c.certificate_code,
            course_id=c.course_id,
            course_title_en=c.course_title_en,
            holder_name=c.holder_name,
            score_pct=c.score_pct,
            issued_at=c.issued_at,
        )
        for c in rows
    ]


# ---------------------------------------------------------------------------
# PART C — Safety Checklists, Guides & Incident Reports
# ---------------------------------------------------------------------------


def list_safety_guides(db: Session, user: User) -> List[SafetyGuideOut]:
    _ensure_worker_capable_user(user)
    ensure_default_learning_content(db)
    query = db.query(SafetyGuide)
    if user.role != UserRole.admin.value:
        query = query.filter(SafetyGuide.is_active.is_(True))
    guides = query.order_by(SafetyGuide.category.asc()).all()
    return [
        SafetyGuideOut(
            id=g.id,
            category=g.category,
            title_en=g.title_en,
            title_hi=g.title_hi,
            title_mr=g.title_mr,
            body_en=g.body_en,
            body_hi=g.body_hi,
            body_mr=g.body_mr,
            ppe_items=_loads_str_list(g.ppe_items_json),
            emergency_notice_en=g.emergency_notice_en,
            emergency_notice_hi=g.emergency_notice_hi,
            emergency_notice_mr=g.emergency_notice_mr,
            is_active=g.is_active,
            updated_at=g.updated_at,
        )
        for g in guides
    ]


def upsert_safety_guide_admin(
    db: Session,
    admin_user: User,
    payload: SafetyGuideUpsertRequest,
) -> SafetyGuideOut:
    now = _utcnow()
    guide = db.get(SafetyGuide, payload.id) if payload.id else None
    if guide is None:
        guide = SafetyGuide(
            category=payload.category.strip(),
            title_en=payload.title_en.strip(),
            title_hi=payload.title_hi,
            title_mr=payload.title_mr,
            body_en=payload.body_en.strip(),
            body_hi=payload.body_hi,
            body_mr=payload.body_mr,
            ppe_items_json=json.dumps(payload.ppe_items),
            emergency_notice_en=payload.emergency_notice_en.strip(),
            emergency_notice_hi=payload.emergency_notice_hi,
            emergency_notice_mr=payload.emergency_notice_mr,
            is_active=payload.is_active,
            created_by_user_id=admin_user.id,
            updated_at=now,
        )
        db.add(guide)
    else:
        guide.category = payload.category.strip()
        guide.title_en = payload.title_en.strip()
        guide.title_hi = payload.title_hi
        guide.title_mr = payload.title_mr
        guide.body_en = payload.body_en.strip()
        guide.body_hi = payload.body_hi
        guide.body_mr = payload.body_mr
        guide.ppe_items_json = json.dumps(payload.ppe_items)
        guide.emergency_notice_en = payload.emergency_notice_en.strip()
        guide.emergency_notice_hi = payload.emergency_notice_hi
        guide.emergency_notice_mr = payload.emergency_notice_mr
        guide.is_active = payload.is_active
        guide.updated_at = now
    db.flush()
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_safety.guide_upserted",
            resource_type="safety_guide",
            resource_id=guide.id,
            detail=f"category={guide.category}",
        )
    )
    db.commit()
    db.refresh(guide)
    return SafetyGuideOut(
        id=guide.id,
        category=guide.category,
        title_en=guide.title_en,
        title_hi=guide.title_hi,
        title_mr=guide.title_mr,
        body_en=guide.body_en,
        body_hi=guide.body_hi,
        body_mr=guide.body_mr,
        ppe_items=_loads_str_list(guide.ppe_items_json),
        emergency_notice_en=guide.emergency_notice_en,
        emergency_notice_hi=guide.emergency_notice_hi,
        emergency_notice_mr=guide.emergency_notice_mr,
        is_active=guide.is_active,
        updated_at=guide.updated_at,
    )


def _serialize_checklist(c: SafetyChecklistLog) -> SafetyChecklistOut:
    checks = [
        c.gloves_available,
        c.protective_footwear,
        c.mask_available,
        c.sharp_objects_checked,
        c.batteries_ewaste_separated,
        c.hazardous_materials_isolated,
        c.safe_storage_transport,
    ]
    return SafetyChecklistOut(
        id=c.id,
        user_id=c.user_id,
        check_date=c.check_date,
        gloves_available=c.gloves_available,
        protective_footwear=c.protective_footwear,
        mask_available=c.mask_available,
        sharp_objects_checked=c.sharp_objects_checked,
        batteries_ewaste_separated=c.batteries_ewaste_separated,
        hazardous_materials_isolated=c.hazardous_materials_isolated,
        safe_storage_transport=c.safe_storage_transport,
        completed_items_count=sum(1 for x in checks if x),
        total_items_count=7,
        notes=c.notes,
        created_at=c.created_at,
    )


def log_safety_checklist(
    db: Session,
    user: User,
    payload: SafetyChecklistCreateRequest,
) -> SafetyChecklistOut:
    _ensure_worker_capable_user(user)
    row = SafetyChecklistLog(
        user_id=user.id,
        check_date=payload.check_date or date.today(),
        gloves_available=payload.gloves_available,
        protective_footwear=payload.protective_footwear,
        mask_available=payload.mask_available,
        sharp_objects_checked=payload.sharp_objects_checked,
        batteries_ewaste_separated=payload.batteries_ewaste_separated,
        hazardous_materials_isolated=payload.hazardous_materials_isolated,
        safe_storage_transport=payload.safe_storage_transport,
        notes=payload.notes.strip() if payload.notes else None,
        created_at=_utcnow(),
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    return _serialize_checklist(row)


def list_my_checklists(db: Session, user: User) -> List[SafetyChecklistOut]:
    _ensure_worker_capable_user(user)
    rows = (
        db.query(SafetyChecklistLog)
        .filter(SafetyChecklistLog.user_id == user.id)
        .order_by(SafetyChecklistLog.check_date.desc(), SafetyChecklistLog.created_at.desc())
        .limit(30)
        .all()
    )
    return [_serialize_checklist(r) for r in rows]


def _validate_and_store_evidence(
    incident_id: str,
    evidence_bytes: bytes,
) -> Tuple[str, str]:
    if len(evidence_bytes) > MAX_EVIDENCE_BYTES:
        raise HTTPException(status_code=413, detail="Evidence file exceeds 5 MB limit.")
    if len(evidence_bytes) == 0:
        raise HTTPException(status_code=400, detail="Uploaded evidence file is empty.")

    if evidence_bytes.startswith(b"%PDF"):
        ext = ".pdf"
        mime = "application/pdf"
    else:
        try:
            with Image.open(io.BytesIO(evidence_bytes)) as img:
                img.verify()
            with Image.open(io.BytesIO(evidence_bytes)) as img2:
                fmt = (img2.format or "").upper()
        except Exception as exc:
            raise HTTPException(
                status_code=400,
                detail="Unsupported or corrupted evidence file. Upload JPG, PNG, WEBP, or PDF.",
            ) from exc
        fmt_map = {
            "JPEG": (".jpg", "image/jpeg"),
            "PNG": (".png", "image/png"),
            "WEBP": (".webp", "image/webp"),
        }
        if fmt not in fmt_map:
            raise HTTPException(status_code=400, detail=f"Unsupported image format '{fmt}'.")
        ext, mime = fmt_map[fmt]

    SAFETY_EVIDENCE_DIR.mkdir(parents=True, exist_ok=True)
    rel = f"safety_evidence/{incident_id}{ext}"
    (SAFETY_EVIDENCE_DIR / f"{incident_id}{ext}").write_bytes(evidence_bytes)
    return rel, mime


def _serialize_incident(inc: SafetyIncidentReport) -> SafetyIncidentOut:
    has_ev = bool(inc.evidence_path)
    return SafetyIncidentOut(
        id=inc.id,
        reporter_user_id=inc.reporter_user_id,
        hazard_category=inc.hazard_category,
        report_type=inc.report_type,
        occurred_at=inc.occurred_at,
        approx_work_area=inc.approx_work_area,
        description=inc.description,
        has_evidence=has_ev,
        evidence_url=f"/api/v1/worker-welfare/safety/incidents/{inc.id}/evidence"
        if has_ev
        else None,
        status=inc.status,
        admin_review_notes=inc.admin_review_notes,
        reviewed_at=inc.reviewed_at,
        created_at=inc.created_at,
    )


def submit_safety_incident(
    db: Session,
    user: User,
    *,
    hazard_category: str,
    report_type: str,
    description: str,
    approx_work_area: Optional[str] = None,
    occurred_at: Optional[datetime] = None,
    evidence_bytes: Optional[bytes] = None,
) -> SafetyIncidentOut:
    _ensure_worker_capable_user(user)
    cat = hazard_category.strip().lower()
    if cat not in HAZARD_CATEGORIES:
        raise HTTPException(status_code=400, detail="Invalid hazard category.")
    rtype = report_type.strip().lower()
    if rtype not in ("near_miss", "injury", "hazard"):
        raise HTTPException(status_code=400, detail="Invalid incident report type.")
    if len(description.strip()) < 6:
        raise HTTPException(status_code=400, detail="Incident description must be at least 6 characters.")

    inc_id = str(uuid.uuid4())
    ev_path: Optional[str] = None
    ev_mime: Optional[str] = None
    if evidence_bytes is not None:
        ev_path, ev_mime = _validate_and_store_evidence(inc_id, evidence_bytes)

    row = SafetyIncidentReport(
        id=inc_id,
        reporter_user_id=user.id,
        hazard_category=cat,
        report_type=rtype,
        occurred_at=occurred_at or _utcnow(),
        approx_work_area=approx_work_area.strip() if approx_work_area else None,
        description=description.strip(),
        evidence_path=ev_path,
        evidence_mime=ev_mime,
        status="reported",
        created_at=_utcnow(),
    )
    db.add(row)
    db.commit()
    db.refresh(row)
    return _serialize_incident(row)


def list_incidents(db: Session, user: User) -> List[SafetyIncidentOut]:
    _ensure_worker_capable_user(user)
    query = db.query(SafetyIncidentReport)
    if user.role != UserRole.admin.value:
        query = query.filter(SafetyIncidentReport.reporter_user_id == user.id)
    rows = query.order_by(SafetyIncidentReport.created_at.desc()).limit(50).all()
    return [_serialize_incident(r) for r in rows]


def review_incident_admin(
    db: Session,
    admin_user: User,
    incident_id: str,
    payload: SafetyIncidentAdminReviewRequest,
) -> SafetyIncidentOut:
    inc = db.get(SafetyIncidentReport, incident_id)
    if not inc:
        raise HTTPException(status_code=404, detail="Safety incident report not found.")
    inc.status = payload.status
    inc.admin_review_notes = (
        payload.admin_review_notes.strip() if payload.admin_review_notes else None
    )
    inc.reviewed_by_user_id = admin_user.id
    inc.reviewed_at = _utcnow()
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_safety.incident_reviewed",
            resource_type="safety_incident",
            resource_id=inc.id,
            detail=f"status={inc.status}",
        )
    )
    db.commit()
    db.refresh(inc)
    return _serialize_incident(inc)


def resolve_incident_evidence_path(
    db: Session,
    user: User,
    incident_id: str,
) -> Tuple[Path, str]:
    inc = db.get(SafetyIncidentReport, incident_id)
    if not inc or not inc.evidence_path:
        raise HTTPException(status_code=404, detail="Incident evidence not found.")
    if inc.reporter_user_id != user.id and user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=403,
            detail="Only the reporter or an admin may view this private safety evidence.",
        )
    uploads_root = (BACKEND_ROOT / "uploads").resolve()
    candidate = (uploads_root / inc.evidence_path).resolve()
    if not str(candidate).startswith(str(uploads_root)) or not candidate.is_file():
        raise HTTPException(status_code=404, detail="Evidence file not found on disk.")
    return candidate, inc.evidence_mime or "application/octet-stream"


# ---------------------------------------------------------------------------
# PART D — Verified Welfare Scheme Catalogue
# ---------------------------------------------------------------------------


def _serialize_scheme(
    scheme: WelfareScheme,
    saved_ids: set[str],
) -> WelfareSchemeOut:
    today = date.today()
    is_expired = (
        scheme.status == "expired"
        or (scheme.expiry_date is not None and scheme.expiry_date < today)
    )
    is_verified = (
        scheme.source_verification_date is not None
        and scheme.status in ("active", "expired")
    )

    warning_banner: Optional[str] = None
    effective_status = "expired" if is_expired else scheme.status
    if is_expired:
        warning_banner = (
            "EXPIRED ENTRY — Do not treat as a currently active government benefit. Verify current status on the official authority portal."
        )
    elif not is_verified or scheme.status == "verification_required":
        warning_banner = (
            "UNVERIFIED / PENDING ADMIN REVIEW — Source details have not yet been verified; not published as an active benefit."
        )
    elif scheme.status == "inactive":
        warning_banner = "INACTIVE ENTRY — Currently marked inactive by programme administrators."

    return WelfareSchemeOut(
        id=scheme.id,
        scheme_name=scheme.scheme_name,
        issuing_authority=scheme.issuing_authority,
        category=scheme.category,
        description=scheme.description,
        state_applicability=scheme.state_applicability,
        intended_beneficiaries=scheme.intended_beneficiaries,
        eligibility_summary=scheme.eligibility_summary,
        required_documents=_loads_str_list(scheme.required_documents_json),
        official_application_url=scheme.official_application_url,
        official_info_url=scheme.official_info_url,
        source_authority=scheme.source_authority,
        source_verification_date=scheme.source_verification_date,
        last_reviewed_at=scheme.last_reviewed_at,
        effective_date=scheme.effective_date,
        expiry_date=scheme.expiry_date,
        status=effective_status,
        is_expired=is_expired,
        is_verified=is_verified,
        warning_banner=warning_banner,
        is_saved=scheme.id in saved_ids,
        updated_at=scheme.updated_at,
    )


def upsert_welfare_scheme_admin(
    db: Session,
    admin_user: User,
    payload: WelfareSchemeUpsertRequest,
    scheme_id: Optional[str] = None,
) -> WelfareSchemeOut:
    today = date.today()
    now = _utcnow()

    if payload.status == "active" and not payload.mark_verified:
        raise HTTPException(
            status_code=400,
            detail="Schemes cannot be published with status 'active' unless mark_verified=True and source verification is confirmed.",
        )
    if payload.expiry_date is not None and payload.expiry_date < today and payload.status == "active":
        raise HTTPException(
            status_code=400,
            detail="Cannot publish an already-expired scheme as active.",
        )

    scheme = db.get(WelfareScheme, scheme_id) if scheme_id else None
    final_status = (
        "expired"
        if (payload.expiry_date is not None and payload.expiry_date < today)
        else payload.status
    )

    if scheme is None:
        scheme = WelfareScheme(
            scheme_name=payload.scheme_name.strip(),
            issuing_authority=payload.issuing_authority.strip(),
            category=payload.category,
            description=payload.description.strip(),
            state_applicability=payload.state_applicability.strip(),
            intended_beneficiaries=payload.intended_beneficiaries.strip(),
            eligibility_summary=payload.eligibility_summary.strip(),
            required_documents_json=json.dumps(payload.required_documents),
            official_application_url=payload.official_application_url,
            official_info_url=payload.official_info_url,
            source_authority=payload.source_authority.strip(),
            source_verification_date=now if payload.mark_verified else None,
            last_reviewed_at=now,
            effective_date=payload.effective_date,
            expiry_date=payload.expiry_date,
            status=final_status,
            verified_by_user_id=admin_user.id if payload.mark_verified else None,
            created_at=now,
            updated_at=now,
        )
        db.add(scheme)
    else:
        scheme.scheme_name = payload.scheme_name.strip()
        scheme.issuing_authority = payload.issuing_authority.strip()
        scheme.category = payload.category
        scheme.description = payload.description.strip()
        scheme.state_applicability = payload.state_applicability.strip()
        scheme.intended_beneficiaries = payload.intended_beneficiaries.strip()
        scheme.eligibility_summary = payload.eligibility_summary.strip()
        scheme.required_documents_json = json.dumps(payload.required_documents)
        scheme.official_application_url = payload.official_application_url
        scheme.official_info_url = payload.official_info_url
        scheme.source_authority = payload.source_authority.strip()
        if payload.mark_verified and scheme.source_verification_date is None:
            scheme.source_verification_date = now
        scheme.last_reviewed_at = now
        scheme.effective_date = payload.effective_date
        scheme.expiry_date = payload.expiry_date
        scheme.status = final_status
        if payload.mark_verified:
            scheme.verified_by_user_id = admin_user.id
        scheme.updated_at = now

    db.flush()
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_welfare.scheme_upserted",
            resource_type="welfare_scheme",
            resource_id=scheme.id,
            detail=f"status={scheme.status};verified={payload.mark_verified};source={scheme.source_authority}",
        )
    )
    db.commit()
    db.refresh(scheme)
    return _serialize_scheme(scheme, set())


def list_welfare_schemes(
    db: Session,
    user: User,
    category: Optional[str] = None,
    search: Optional[str] = None,
    saved_only: bool = False,
    include_unverified_or_expired: bool = False,
) -> List[WelfareSchemeOut]:
    _ensure_worker_capable_user(user)
    query = db.query(WelfareScheme)
    if user.role != UserRole.admin.value and not include_unverified_or_expired:
        query = query.filter(
            WelfareScheme.status == "active",
            WelfareScheme.source_verification_date.is_not(None),
        )
    if category:
        query = query.filter(WelfareScheme.category == category.strip().lower())
    if search and search.strip():
        pattern = f"%{search.strip()}%"
        query = query.filter(
            WelfareScheme.scheme_name.ilike(pattern)
            | WelfareScheme.description.ilike(pattern)
            | WelfareScheme.issuing_authority.ilike(pattern)
        )

    rows = query.order_by(WelfareScheme.updated_at.desc()).all()
    saved_ids = {
        r[0]
        for r in db.execute(
            select(WorkerSavedScheme.scheme_id).where(WorkerSavedScheme.user_id == user.id)
        ).all()
    }
    serialized = [_serialize_scheme(s, saved_ids) for s in rows]
    if user.role != UserRole.admin.value and not include_unverified_or_expired:
        serialized = [s for s in serialized if not s.is_expired]
    if saved_only:
        serialized = [s for s in serialized if s.is_saved]
    return serialized


def toggle_save_scheme(db: Session, user: User, scheme_id: str) -> WelfareSchemeOut:
    _ensure_worker_capable_user(user)
    scheme = db.get(WelfareScheme, scheme_id)
    if not scheme:
        raise HTTPException(status_code=404, detail="Welfare scheme not found.")

    existing = db.scalar(
        select(WorkerSavedScheme).where(
            WorkerSavedScheme.user_id == user.id,
            WorkerSavedScheme.scheme_id == scheme.id,
        )
    )
    if existing:
        db.delete(existing)
        saved_ids: set[str] = set()
    else:
        db.add(
            WorkerSavedScheme(
                user_id=user.id,
                scheme_id=scheme.id,
                saved_at=_utcnow(),
            )
        )
        saved_ids = {scheme.id}
    db.commit()
    return _serialize_scheme(scheme, saved_ids)


# ---------------------------------------------------------------------------
# PART E — Worker Support & Referral Requests
# ---------------------------------------------------------------------------


def _serialize_worker_support(r: WorkerSupportRequest) -> WorkerSupportRequestOut:
    return WorkerSupportRequestOut(
        id=r.id,
        user_id=r.user_id,
        request_category=r.request_category,
        related_scheme_id=r.related_scheme_id,
        preferred_language=r.preferred_language,
        subject=r.subject,
        description=r.description,
        status=r.status,
        assigned_contact=r.assigned_contact,
        referral_detail=r.referral_detail,
        resolution_summary=r.resolution_summary,
        user_visible_notes=r.user_visible_notes,
        created_at=r.created_at,
        updated_at=r.updated_at,
    )


def create_support_request(
    db: Session,
    user: User,
    payload: SupportRequestCreate,
) -> WorkerSupportRequestOut:
    _ensure_worker_capable_user(user)
    if payload.related_scheme_id and not db.get(WelfareScheme, payload.related_scheme_id):
        raise HTTPException(status_code=404, detail="Referenced welfare scheme not found.")

    now = _utcnow()
    req = WorkerSupportRequest(
        user_id=user.id,
        request_category=payload.request_category,
        related_scheme_id=payload.related_scheme_id,
        preferred_language=payload.preferred_language,
        subject=payload.subject.strip(),
        description=payload.description.strip(),
        status="submitted",
        created_at=now,
        updated_at=now,
    )
    db.add(req)
    db.commit()
    db.refresh(req)
    return _serialize_worker_support(req)


def list_my_support_requests(db: Session, user: User) -> List[WorkerSupportRequestOut]:
    _ensure_worker_capable_user(user)
    rows = (
        db.query(WorkerSupportRequest)
        .filter(WorkerSupportRequest.user_id == user.id)
        .order_by(WorkerSupportRequest.updated_at.desc())
        .all()
    )
    return [_serialize_worker_support(r) for r in rows]


def list_all_support_requests_admin(
    db: Session,
    status_filter: Optional[str] = None,
) -> List[AdminSupportRequestOut]:
    query = db.query(WorkerSupportRequest, User).join(
        User, User.id == WorkerSupportRequest.user_id
    )
    if status_filter:
        query = query.filter(WorkerSupportRequest.status == status_filter.strip().lower())
    rows = query.order_by(WorkerSupportRequest.updated_at.desc()).all()
    return [
        AdminSupportRequestOut(
            **_serialize_worker_support(req).model_dump(),
            worker_name=u.full_name,
            internal_admin_notes=req.internal_admin_notes,
        )
        for req, u in rows
    ]


def admin_update_support_request(
    db: Session,
    admin_user: User,
    request_id: str,
    payload: SupportRequestAdminUpdate,
) -> AdminSupportRequestOut:
    req = db.get(WorkerSupportRequest, request_id)
    if not req:
        raise HTTPException(status_code=404, detail="Worker support request not found.")
    req.status = payload.status
    req.assigned_contact = payload.assigned_contact
    req.referral_detail = payload.referral_detail
    req.resolution_summary = payload.resolution_summary
    req.user_visible_notes = payload.user_visible_notes
    if payload.internal_admin_notes is not None:
        req.internal_admin_notes = payload.internal_admin_notes
    req.updated_by_user_id = admin_user.id
    req.updated_at = _utcnow()

    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_welfare.support_updated",
            resource_type="worker_support_request",
            resource_id=req.id,
            detail=f"status={req.status};assigned={req.assigned_contact or 'none'}",
        )
    )
    db.commit()
    db.refresh(req)
    worker = db.get(User, req.user_id)
    return AdminSupportRequestOut(
        **_serialize_worker_support(req).model_dump(),
        worker_name=worker.full_name if worker else None,
        internal_admin_notes=req.internal_admin_notes,
    )


# ---------------------------------------------------------------------------
# PART F — Collective Group Initiatives Integration
# ---------------------------------------------------------------------------


def _serialize_initiative(
    db: Session,
    init: GroupWorkerInitiative,
    user: User,
) -> GroupInitiativeOut:
    grp = db.get(CollectorGroup, init.group_id)
    count = (
        db.scalar(
            select(func.count(GroupInitiativeAttendance.id)).where(
                GroupInitiativeAttendance.initiative_id == init.id
            )
        )
        or 0
    )
    attended = (
        db.scalar(
            select(GroupInitiativeAttendance.id).where(
                GroupInitiativeAttendance.initiative_id == init.id,
                GroupInitiativeAttendance.user_id == user.id,
            )
        )
        is not None
    )
    return GroupInitiativeOut(
        id=init.id,
        group_id=init.group_id,
        group_name=grp.name if grp else None,
        course_id=init.course_id,
        initiative_type=init.initiative_type,
        title=init.title,
        description=init.description,
        scheduled_for=init.scheduled_for,
        admin_reviewed=init.admin_reviewed,
        attendance_count=int(count),
        attended_by_me=attended,
        created_at=init.created_at,
    )


def create_group_initiative(
    db: Session,
    user: User,
    payload: GroupInitiativeCreate,
) -> GroupInitiativeOut:
    _ensure_worker_capable_user(user)
    grp = db.get(CollectorGroup, payload.group_id)
    if not grp or not grp.is_active:
        raise HTTPException(status_code=404, detail="Active collector group not found.")

    is_member = (
        db.scalar(
            select(CollectorGroupMember.id).where(
                CollectorGroupMember.group_id == grp.id,
                CollectorGroupMember.user_id == user.id,
                CollectorGroupMember.status == "active",
            )
        )
        is not None
    )
    if not is_member and grp.leader_user_id != user.id and user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=403,
            detail="Only active members or admins may create an initiative for this group.",
        )

    init = GroupWorkerInitiative(
        group_id=grp.id,
        course_id=payload.course_id,
        initiative_type=payload.initiative_type,
        title=payload.title.strip(),
        description=payload.description.strip() if payload.description else None,
        scheduled_for=payload.scheduled_for,
        admin_reviewed=(user.role == UserRole.admin.value),
        reviewed_by_user_id=user.id if user.role == UserRole.admin.value else None,
        created_by_user_id=user.id,
        created_at=_utcnow(),
    )
    db.add(init)
    db.commit()
    db.refresh(init)
    return _serialize_initiative(db, init, user)


def list_group_initiatives(
    db: Session,
    user: User,
    group_id: Optional[str] = None,
) -> List[GroupInitiativeOut]:
    _ensure_worker_capable_user(user)
    query = db.query(GroupWorkerInitiative)
    if group_id:
        query = query.filter(GroupWorkerInitiative.group_id == group_id)
    elif user.role != UserRole.admin.value:
        my_group_ids = [
            r[0]
            for r in db.execute(
                select(CollectorGroupMember.group_id).where(
                    CollectorGroupMember.user_id == user.id,
                    CollectorGroupMember.status == "active",
                )
            ).all()
        ]
        if not my_group_ids:
            return []
        query = query.filter(GroupWorkerInitiative.group_id.in_(my_group_ids))
    rows = query.order_by(GroupWorkerInitiative.created_at.desc()).all()
    return [_serialize_initiative(db, i, user) for i in rows]


def mark_group_attendance(
    db: Session,
    user: User,
    initiative_id: str,
) -> GroupInitiativeOut:
    _ensure_worker_capable_user(user)
    init = db.get(GroupWorkerInitiative, initiative_id)
    if not init:
        raise HTTPException(status_code=404, detail="Group initiative not found.")

    is_member = (
        db.scalar(
            select(CollectorGroupMember.id).where(
                CollectorGroupMember.group_id == init.group_id,
                CollectorGroupMember.user_id == user.id,
                CollectorGroupMember.status == "active",
            )
        )
        is not None
    )
    if not is_member and user.role != UserRole.admin.value:
        raise HTTPException(
            status_code=403,
            detail="Only active members of this collector group may mark attendance.",
        )

    existing = db.scalar(
        select(GroupInitiativeAttendance).where(
            GroupInitiativeAttendance.initiative_id == init.id,
            GroupInitiativeAttendance.user_id == user.id,
        )
    )
    if existing is None:
        db.add(
            GroupInitiativeAttendance(
                initiative_id=init.id,
                user_id=user.id,
                attended_at=_utcnow(),
            )
        )
        db.commit()
    return _serialize_initiative(db, init, user)


def admin_review_group_initiative(
    db: Session,
    admin_user: User,
    initiative_id: str,
    admin_reviewed: bool = True,
) -> GroupInitiativeOut:
    init = db.get(GroupWorkerInitiative, initiative_id)
    if not init:
        raise HTTPException(status_code=404, detail="Group initiative not found.")
    init.admin_reviewed = admin_reviewed
    init.reviewed_by_user_id = admin_user.id
    db.add(
        AuditLog(
            actor_user_id=admin_user.id,
            action="worker_welfare.group_initiative_reviewed",
            resource_type="group_worker_initiative",
            resource_id=init.id,
            detail=f"reviewed={admin_reviewed}",
        )
    )
    db.commit()
    db.refresh(init)
    return _serialize_initiative(db, init, admin_user)


# ---------------------------------------------------------------------------
# PART G — Admin Aggregate Programme Analytics (Zero PII)
# ---------------------------------------------------------------------------


def get_admin_programme_analytics(db: Session) -> ProgrammeAnalyticsOut:
    enrolled_workers = (
        db.scalar(select(func.count(func.distinct(TrainingEnrollment.user_id)))) or 0
    )
    total_enrollments = db.scalar(select(func.count(TrainingEnrollment.id))) or 0
    completed_enrollments = (
        db.scalar(
            select(func.count(TrainingEnrollment.id)).where(
                TrainingEnrollment.status == "completed"
            )
        )
        or 0
    )
    completion_rate = (
        round((completed_enrollments / total_enrollments) * 100.0, 1)
        if total_enrollments > 0
        else 0.0
    )
    certs_count = db.scalar(select(func.count(TrainingCertificate.id))) or 0

    cat_rows = db.execute(
        select(TrainingCourse.category, func.count(TrainingEnrollment.id))
        .join(TrainingEnrollment, TrainingEnrollment.course_id == TrainingCourse.id)
        .group_by(TrainingCourse.category)
        .order_by(func.count(TrainingEnrollment.id).desc())
        .limit(5)
    ).all()
    top_categories = [{"category": row[0], "enrollments": int(row[1])} for row in cat_rows]

    safety_checklists = db.scalar(select(func.count(SafetyChecklistLog.id))) or 0
    safety_trained = (
        db.scalar(
            select(func.count(WorkerProfile.id)).where(
                WorkerProfile.safety_trained.is_(True)
            )
        )
        or 0
    )
    incidents_rows = db.execute(
        select(SafetyIncidentReport.status, func.count(SafetyIncidentReport.id)).group_by(
            SafetyIncidentReport.status
        )
    ).all()
    incidents_by_status = {str(r[0]): int(r[1]) for r in incidents_rows}

    support_rows = db.execute(
        select(WorkerSupportRequest.status, func.count(WorkerSupportRequest.id)).group_by(
            WorkerSupportRequest.status
        )
    ).all()
    support_by_status = {str(r[0]): int(r[1]) for r in support_rows}

    verified_schemes = (
        db.scalar(
            select(func.count(WelfareScheme.id)).where(
                WelfareScheme.status == "active",
                WelfareScheme.source_verification_date.is_not(None),
            )
        )
        or 0
    )
    saved_schemes = db.scalar(select(func.count(WorkerSavedScheme.id))) or 0
    group_inits = db.scalar(select(func.count(GroupWorkerInitiative.id))) or 0

    return ProgrammeAnalyticsOut(
        enrolled_workers_count=int(enrolled_workers),
        total_enrollments=int(total_enrollments),
        completed_enrollments=int(completed_enrollments),
        completion_rate_pct=completion_rate,
        certificates_issued=int(certs_count),
        top_categories=top_categories,
        safety_checklists_logged=int(safety_checklists),
        safety_trained_workers=int(safety_trained),
        reported_incidents_count=sum(incidents_by_status.values()),
        incidents_by_status=incidents_by_status,
        support_requests_by_status=support_by_status,
        verified_active_schemes_count=int(verified_schemes),
        saved_schemes_count=int(saved_schemes),
        group_initiatives_count=int(group_inits),
    )
