# KabadiSetu Backend Module

High-performance, asynchronous REST API built with **FastAPI**, **SQLAlchemy**, and **PostgreSQL**.

---

## 📁 Directory Structure

```text
backend/
├── app/
│   ├── __init__.py
│   ├── main.py              # Application entrypoint & health checks
│   ├── core/
│   │   ├── __init__.py
│   │   └── config.py        # Pydantic Settings & environment loader
│   ├── api/
│   │   ├── __init__.py
│   │   └── v1/
│   │       ├── __init__.py
│   │       ├── router.py    # Aggregates v1 sub-routers
│   │       └── endpoints/
│   │           ├── __init__.py
│   │           ├── health.py
│   │           ├── waste.py
│   │           └── kabadi_ai.py
│   ├── db/
│   │   ├── __init__.py
│   │   └── session.py       # SQLAlchemy engine & session factory
│   ├── models/              # SQLAlchemy ORM models
│   ├── schemas/             # Pydantic request/response schemas
│   └── services/            # Business logic and external service adapters
├── requirements.txt         # Production and development dependencies
├── .env.example             # Backend environment template
└── README.md
```

---

## 🚀 Running Locally

### 1. Create and Activate Virtual Environment

From repository root:
```bash
# Create virtual environment
python -m venv venv

# Activate (Windows PowerShell)
.\venv\Scripts\Activate.ps1

# Activate (Linux / macOS)
# source venv/bin/activate
```

### 2. Install Dependencies

```bash
cd backend
pip install -r requirements.txt
```

### 3. Configure Environment

```bash
# Windows
copy .env.example .env

# Linux / macOS
cp .env.example .env
```

### 4. Run Development Server

```bash
uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
```

### 5. Verify Endpoints

- **Health Check:** [http://127.0.0.1:8000/health](http://127.0.0.1:8000/health)
- **Interactive Swagger Docs:** [http://127.0.0.1:8000/docs](http://127.0.0.1:8000/docs)
- **ReDoc Documentation:** [http://127.0.0.1:8000/redoc](http://127.0.0.1:8000/redoc)

