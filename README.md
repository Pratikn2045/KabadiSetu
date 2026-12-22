# KabadiSetu – AI-Powered Smart Waste Identification & Recycling Management System

[![FastAPI](https://img.shields.io/badge/Backend-FastAPI-009688.svg?logo=fastapi&logoColor=white)](https://fastapi.tiangolo.com)
[![Flutter](https://img.shields.io/badge/Mobile-Flutter-02569B.svg?logo=flutter&logoColor=white)](https://flutter.dev)
[![Python](https://img.shields.io/badge/Python-3.10%2B-3776AB.svg?logo=python&logoColor=white)](https://www.python.org)
[![PostgreSQL](https://img.shields.io/badge/Database-PostgreSQL-4169E1.svg?logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![YOLOv8](https://img.shields.io/badge/Computer_Vision-YOLOv8-FF6F00.svg)](https://github.com/ultralytics/ultralytics)
[![OpenAI](https://img.shields.io/badge/Kabadi_AI-OpenAI_API-412991.svg?logo=openai&logoColor=white)](https://openai.com)

**KabadiSetu** is an intelligent end-to-end smart waste management ecosystem designed to bridge the gap between households, commercial waste generators, and local scrap collectors (*kabadiwalas*) and recyclers. By combining edge/mobile visual detection, generative AI guidance, and an integrated recycling marketplace, KabadiSetu turns waste sorting and recycling into a transparent, rewarding, and sustainable daily habit.

---

## 🌟 Key Features (Planned)

1. **AI-Powered Waste Classification (YOLOv8 & OpenCV)**: Real-time visual identification of recyclables (plastics, paper/cardboard, glass, metals, e-waste, organics) via camera capture.
2. **Kabadi AI (LLM / Generative AI)**: Context-aware conversational assistant providing instant recycling tips, segregated disposal instructions, and estimated market scrap valuation.
3. **Smart Recycling Management System**: Connects citizens with verified local *kabadiwalas* and recycling centers for on-demand pickups and fair scrap price estimation.
4. **Cross-Platform Mobile Client (Flutter & Dart)**: Modern, responsive UI with image capture, history tracking, reward tokens, and vendor directories.
5. **Robust Scalable Backend (FastAPI & PostgreSQL)**: High-performance asynchronous API, modular services, secure authentication, and relational data management.

---

## 🏗️ Repository Architecture

```text
KabadiSetu/
├── backend/            # FastAPI REST API, database models, and service layer
│   ├── app/
│   │   ├── api/v1/     # Modular route endpoints
│   │   ├── core/       # Configurations and security
│   │   ├── db/         # SQLAlchemy sessions and migrations
│   │   ├── models/     # Relational database models
│   │   ├── schemas/    # Pydantic validation schemas
│   │   └── services/   # Business logic and external orchestrators
│   ├── requirements.txt
│   └── README.md
├── mobile_app/         # Flutter cross-platform mobile application
│   └── README.md
├── ai_vision/          # YOLOv8 waste detection training and inference pipeline
│   ├── dataset/        # Dataset references and annotations
│   ├── models/         # Model weights (.pt, .onnx)
│   ├── src/            # Inference and preprocessing scripts
│   ├── requirements.txt
│   └── README.md
├── kabadi_ai/          # Generative AI advisory and pricing engine
│   ├── prompts/        # System prompts and evaluation templates
│   ├── src/            # LLM chains and valuation logic
│   ├── requirements.txt
│   └── README.md
├── docs/               # System architecture and team documentation
│   ├── TEAM_CONTRIBUTIONS.md
│   ├── SYSTEM_ARCHITECTURE.md
│   └── GIT_BRANCHING_STRATEGY.md
├── .github/            # CI/CD, issue templates, PR template, CODEOWNERS
├── .env.example        # Environment variable template
├── .gitignore          # Universal ignore configuration
├── CONTRIBUTING.md     # Development workflow and contribution rules
└── README.md           # Project overview
```

---

## 👥 Core Engineering Team

Each team member owns a dedicated core domain with an equal 25% workload share:

| Team Member | GitHub Username | Core Responsibility | Workload |
| :--- | :--- | :--- | :---: |
| **Sangram Mane** (Lead) | [@sangramm229](https://github.com/sangramm229) | Kabadi AI & Generative AI Architecture | 25% |
| **Pratik Nidhalkar** | [@pratiknidhalkar2045](https://github.com/pratiknidhalkar2045) | Flutter Mobile Client & UI/UX | 25% |
| **Neel Marathe** | [@NeelMarathe35](https://github.com/NeelMarathe35) | AI Computer Vision & YOLOv8 Detection | 25% |
| **Arya Nivangune** | [@Aryanivangune3334](https://github.com/Aryanivangune3334) | FastAPI Backend & PostgreSQL Database | 25% |

For detailed breakdown of responsibilities and task ownership, see [docs/TEAM_CONTRIBUTIONS.md](docs/TEAM_CONTRIBUTIONS.md).

---

## 🌿 Git Branching Strategy

To maintain code hygiene and avoid conflicts, all work is developed on dedicated module branches:

* `main` — Production-ready, stable codebase.
* `feature/flutter-frontend` — Owned by Pratik Nidhalkar (@pratiknidhalkar2045)
* `feature/waste-detection` — Owned by Neel Marathe (@NeelMarathe35)
* `feature/backend-database` — Owned by Arya Nivangune (@Aryanivangune3334)
* `feature/kabadi-ai` — Owned by Sangram Mane (@sangramm229)

See [docs/GIT_BRANCHING_STRATEGY.md](docs/GIT_BRANCHING_STRATEGY.md) and [CONTRIBUTING.md](CONTRIBUTING.md) for pull request and review guidelines.

---

## 🚀 Quickstart Guide (Phase 1)

### 1. Prerequisites
- **Python**: 3.10+ (Python 3.10 to 3.14 recommended)
- **Git**: Installed and configured
- **PostgreSQL**: 14+ (optional for Phase 1 skeleton; required in Phase 2)
- **Flutter SDK**: 3.19+ (install guide in [mobile_app/README.md](mobile_app/README.md))

### 2. Backend Setup & Local Run

```bash
# Clone the repository (once uploaded to GitHub)
# git clone https://github.com/sangramm229/KabadiSetu.git
cd KabadiSetu

# Create and activate Python virtual environment
python -m venv venv

# Windows PowerShell:
.\venv\Scripts\Activate.ps1
# Windows Command Prompt:
# .\venv\Scripts\activate.bat
# Linux / macOS:
# source venv/bin/activate

# Install backend dependencies
cd backend
pip install -r requirements.txt

# Create .env from template
copy .env.example .env   # Windows
# cp .env.example .env   # Linux/macOS

# Run the FastAPI server (local default port 8001 to avoid Windows port 8000 conflicts)
..\venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8001 --reload
```

The interactive API documentation is accessible at:
- Swagger UI: [http://127.0.0.1:8001/docs](http://127.0.0.1:8001/docs)
- Health Check: [http://127.0.0.1:8001/health](http://127.0.0.1:8001/health)

### 3. Flutter Web & Mobile Run (`API_BASE_URL`)

All Flutter services (`AuthService`, `ListingService`, `EcosystemService`, `ValuationService`, `WasteDetectionService`, and `KabadiAIScreen`) share `AppConstants.apiBaseUrl`, which defaults to `http://127.0.0.1:8001` and can be overridden at build/run time for custom ports or production domains:

```powershell
cd mobile_app
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8001
# Production example:
# flutter build web --dart-define=API_BASE_URL=https://api.kabadisetu.in
```

---

## 📄 License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

