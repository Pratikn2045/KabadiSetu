# KabadiSetu PostgreSQL & Deployment Readiness Guide

## 1. `DATABASE_URL` Configuration

KabadiSetu uses SQLAlchemy + Alembic across **PostgreSQL** (recommended for staging/production) and **local SQLite** (`backend/kabadisetu.db` fallback strictly in `development`).

### Production Safeguard
When `ENVIRONMENT=production` is set in `.env`, [config.py](file:///C:/KabadiSetu/backend/app/core/config.py) explicitly rejects missing or `sqlite://` `DATABASE_URL` values so production deployments never silently write to a local SQLite file.

### Required `.env` Variables (Do Not Commit Secrets)
Copy and configure in `backend/.env` or project `.env`:
```env
ENVIRONMENT=production
SECRET_KEY=<generate-strong-32+-byte-random-secret>
DATABASE_URL=postgresql+psycopg2://<db_user>:<db_password>@<host>:5432/<db_name>
```

---

## 2. Local PostgreSQL Setup (Docker or Native Service)

### Option A: Docker PostgreSQL
```bash
docker run --name kabadisetu-postgres \
  -e POSTGRES_USER=kabadisetu_user \
  -e POSTGRES_PASSWORD=<choose-strong-password> \
  -e POSTGRES_DB=kabadisetu_db \
  -p 5432:5432 -d postgres:16
```

### Option B: Local Windows / Linux PostgreSQL Service
1. Install PostgreSQL 15+ and ensure `psql` is available.
2. Create role and database:
```sql
CREATE USER kabadisetu_user WITH PASSWORD '<choose-strong-password>';
CREATE DATABASE kabadisetu_db OWNER kabadisetu_user;
```
3. Set `DATABASE_URL=postgresql+psycopg2://kabadisetu_user:<password>@localhost:5432/kabadisetu_db` in `.env`.

---

## 3. Running Alembic Migrations

From `backend/` using the project virtual environment:
```powershell
..\venv\Scripts\python.exe -m alembic upgrade head
```

Verify migration chain:
- `0001_auth_rbac_core`: `users`, `refresh_tokens`, `audit_logs`
- `0002_listings_and_vision_scans`: `vision_scans`, `waste_listings`
- `0003_materials_and_market_prices`: `materials` (canonical taxonomy), `market_prices`
- `0004_pickups_and_transactions`: `pickup_requests`, `transactions`
- `0005_recyclers_and_scrapdna`: `recycler_profiles`, `recycler_batches`, `scrap_dna_passports`, `scrap_dna_events`
- `0006_pickup_offers`: `pickup_offers`
- `0007_matching_composite_indexes`: composite index `ix_recycler_profiles_verified_city`
- `0008_phase3_pickup_scrapdna_intake`: full pickup state timestamps + `pickup_status_history`, ScrapDNA expiration & HMAC integrity hash, and `recycler_batches.transaction_id` + unique `pickup_id` constraint.

### SQLite Compatibility Audit Notes
- All Alembic revisions use portable SQLAlchemy types (`String`, `Boolean`, `Float`, `Integer`, `Text`, `DateTime(timezone=True)`).
- Schema alterations in `0008` use `op.batch_alter_table(...)` and `render_as_batch=True` in `alembic/env.py` for clean execution on both SQLite and PostgreSQL.
- No SQLite-only syntax (like `AUTOINCREMENT` or unindexed triggers) is used in any migration.
