# KabadiSetu Production Deployment & Operations Runbook

This runbook documents production setup, PostgreSQL provisioning, backup/recovery, YOLOv8 vision training, LLM provider setup, admin onboarding, role-based user guides, and API documentation for **KabadiSetu**.

---

## 1. Environment & Configuration

### Backend (`backend/.env`)
Copy `backend/.env.example` to `backend/.env` and configure required production variables:

```env
ENVIRONMENT=production
DEBUG=False
SECRET_KEY=<generate-at-least-32-random-characters>
HOST=0.0.0.0
PORT=8001

# Strict explicit HTTPS origins (wildcard "*" is rejected in production)
BACKEND_CORS_ORIGINS=["https://app.your-domain.com"]

# PostgreSQL (required in ENVIRONMENT=production; SQLite fallback is blocked)
DATABASE_URL=postgresql+psycopg2://kabadisetu_user:<strong_password>@<pg_host>:5432/kabadisetu_db

# Rate Limiting
RATE_LIMIT_ENABLED=True
RATE_LIMIT_PER_MINUTE=60
AUTH_RATE_LIMIT_PER_MINUTE=120

# Kabadi AI Server-Side Credentials (never ship keys in Flutter)
KABADI_AI_PROVIDER=auto   # auto | openai | gemini
OPENAI_API_KEY=<server_only_key>
OPENAI_MODEL=gpt-4o-mini
GEMINI_API_KEY=<server_only_key>
GEMINI_MODEL=gemini-3.5-flash-lite

# YOLOv8 Vision Model
YOLO_MODEL_PATH=ai_vision/models/best.pt
CONFIDENCE_THRESHOLD=0.50
```

Startup validation in [config.py](file:///C:/KabadiSetu/backend/app/core/config.py) fails loudly if `ENVIRONMENT=production` attempts to run with SQLite, the default/short `SECRET_KEY`, or wildcard `BACKEND_CORS_ORIGINS`.

### Flutter (`mobile_app`)
All Flutter services resolve endpoints via `--dart-define=API_BASE_URL=...`:

```powershell
# Local development (matches backend default port 8001)
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8001

# Production Web build
flutter build web --dart-define=API_BASE_URL=https://api.your-domain.com
```

---

## 2. PostgreSQL Setup, Migrations, Backup & Recovery

Detailed PostgreSQL installation and migration commands live in [POSTGRES_DEPLOYMENT.md](file:///C:/KabadiSetu/docs/POSTGRES_DEPLOYMENT.md).

### Migration Chain Verification (`0001` – `0008`)
```powershell
cd c:\KabadiSetu\backend
..\venv\Scripts\python.exe -m alembic upgrade head
..\venv\Scripts\python.exe -m alembic current
```

### Backup & Recovery
- **Logical Backup (`pg_dump`):**
  ```bash
  pg_dump --format=custom --no-owner --file="kabadisetu_$(date +%Y%m%d_%H%M%S).dump" "$DATABASE_URL"
  ```
- **Restore (`pg_restore`):**
  ```bash
  pg_restore --clean --if-exists --no-owner --dbname="$DATABASE_URL" kabadisetu_YYYYMMDD_HHMMSS.dump
  ```
- **Pre-Upgrade Checklist:** Take a `pg_dump` snapshot before running `alembic upgrade head`; verify with `alembic current` and `/health`.

---

## 3. YOLOv8 Waste Detection Dataset & Training

1. Install vision dependencies (`ai_vision/requirements.txt`): `ultralytics`, `opencv-python-headless`, `torch`, `numpy`.
2. Populate annotated YOLO dataset folders using classes defined in [data.yaml](file:///C:/KabadiSetu/ai_vision/dataset/data.yaml) (`0: plastic`, `1: paper`, `2: glass`, `3: metal`, `4: ewaste`, `5: organic`):
   ```text
   ai_vision/dataset/
   ├── data.yaml
   ├── images/{train,val}/
   └── labels/{train,val}/
   ```
3. Validate annotations and train model weights (`ai_vision/models/best.pt`):
   ```powershell
   python ai_vision/src/train.py --validate-only
   python ai_vision/src/train.py --epochs 50 --imgsz 640
   ```
4. Check `GET /api/v1/vision/status` to verify `configured: true`. When weights are missing, `POST /api/v1/vision/detect` returns HTTP `503` without fabricating detections.

---

## 4. Kabadi AI LLM Provider Configuration

- Supported server-side providers:
  - **OpenAI** (`OPENAI_API_KEY`, `OPENAI_MODEL`, requires `openai` package)
  - **Google Gemini** (`GEMINI_API_KEY`, `GEMINI_MODEL=gemini-3.5-flash-lite`, via HTTPS REST `v1beta/models/{model}:generateContent` with `x-goog-api-key` header)
- Selection is controlled via `KABADI_AI_PROVIDER` (`auto`, `openai`, or `gemini`).
- When no live API key is configured, `GET /api/v1/kabadi-ai/status` reports `llm_configured: false` and `POST /api/v1/kabadi-ai/ask` serves multilingual document retrieval (`en`, `hi`, `mr`) with citations.

---

## 5. Admin Initial Setup

Admin accounts cannot be self-registered via `/api/v1/auth/register`. Provision the first Admin directly in the database or via SQLAlchemy seed script:

```powershell
cd c:\KabadiSetu\backend
..\venv\Scripts\python.exe -c "from app.db.session import SessionLocal; from app.models.user import User, UserRole; from app.core.security import hash_password; db=SessionLocal(); db.add(User(email='admin@your-domain.com', full_name='Platform Admin', password_hash=hash_password('ChangeMeStrong!23'), role=UserRole.admin.value, is_active=True, is_verified=True)); db.commit()"
```

---

## 6. Role User Manuals

- **Household:** Register/sign in -> scan scrap (or create manual draft) -> check DB-backed Valuation & matched verified Recyclers -> publish listing -> review Kabadiwala offers & accept -> confirm physical handover & inspect ScrapDNA QR custody trail.
- **Kabadiwala (Collector):** Register/sign in -> browse & filter open listings (`Waste Listings`) -> submit/withdraw offers -> manage pickup transitions (`accept` -> `schedule` -> `start` -> `collect` actual weight) -> verify handover & view payouts (`Pickups & Settlements`).
- **Recycler:** Register/sign in -> create facility profile (`My Facility`) -> await Admin verification -> record intake batches linked to collected/completed pickups and settle stages (`received` -> `processed`).
- **Admin:** Open **Admin Workspace** -> inspect ecosystem analytics & transactions -> manage user roles/activation -> verify recyclers -> publish material categories & market rates (`/valuation/rates/{id}`) -> moderate listings & review security audit logs.

---

## 7. Core API Documentation

Interactive OpenAPI / Swagger UI is served at `/docs` and ReDoc at `/redoc`:
- **Auth & RBAC:** `POST /api/v1/auth/register`, `POST /api/v1/auth/login`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`, `GET/PATCH /api/v1/auth/me`
- **Vision:** `GET /api/v1/vision/status`, `POST /api/v1/vision/detect`, `GET /api/v1/vision/scans`
- **Listings & Matching:** `GET/POST /api/v1/listings`, `PATCH/DELETE /api/v1/listings/{id}`, `GET /api/v1/matching/listings/{id}`
- **Offers & Pickups:** `GET/POST /api/v1/offers`, `POST /api/v1/offers/{id}/{accept,reject,withdraw}`, `GET/POST /api/v1/pickups`, `POST /api/v1/pickups/{id}/{assign,accept,reject,schedule,start,collect,confirm-handover,complete,cancel}`
- **Valuation & Recyclers:** `GET /api/v1/valuation/rates`, `PUT /api/v1/valuation/rates/{material_id}`, `POST /api/v1/valuation/calculate`, `GET/PUT /api/v1/recyclers/*`
- **ScrapDNA:** `POST /api/v1/scrap-dna`, `GET /api/v1/scrap-dna/public/{code}`, `GET /api/v1/scrap-dna/{code}`, `POST /api/v1/scrap-dna/{code}/events`, `POST /api/v1/scrap-dna/{code}/transfer`
- **Kabadi AI & Admin:** `GET /api/v1/kabadi-ai/status`, `POST /api/v1/kabadi-ai/ask`, `GET /api/v1/analytics/summary`, `/api/v1/admin/*`
