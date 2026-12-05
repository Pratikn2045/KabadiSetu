# Team Contributions & Workload Distribution

## Project Overview
**KabadiSetu** – AI-Powered Smart Waste Identification and Recycling Management System.  
**Repository Owner / Lead:** Sangram Mane ([@sangramm229](https://github.com/sangramm229))

To ensure high code quality, accountability, and seamless team collaboration, the project workload is distributed equally among all four engineering members (**25% each**).

---

## Team Roster & Module Ownership

| Member Name | GitHub Handle | Primary Module | Planned Workload Share |
|:---|:---|:---|:---:|
| **Sangram Mane** | [@sangramm229](https://github.com/sangramm229) | **Kabadi AI & Generative AI** | **25%** |
| **Pratik Nidhalkar** | [@pratiknidhalkar2045](https://github.com/pratiknidhalkar2045) | **Flutter Mobile Frontend** | **25%** |
| **Neel Marathe** | [@NeelMarathe35](https://github.com/NeelMarathe35) | **AI Computer Vision (YOLOv8)** | **25%** |
| **Arya Nivangune** | [@Aryanivangune3334](https://github.com/Aryanivangune3334) | **Backend, API & Database** | **25%** |

---

## Detailed Module Responsibilities

### 1. Sangram Mane ([@sangramm229](https://github.com/sangramm229))
**Domain:** Kabadi AI & Generative AI Architecture  
**Dedicated Branch:** `feature/kabadi-ai`  
**Workload:** 25%

#### Key Responsibilities:
- Design and implement the **Kabadi AI advisory engine** utilizing LLMs (e.g., OpenAI GPT-4o-mini).
- Build the **Scrap Market Valuation Algorithm**: Estimate fair market scrap prices based on detected material category, weight, and regional scrap price index.
- Formulate prompt templates for structured JSON outputs, safety guardrails, and multilingual recycling recommendations (English, Hindi, Marathi).
- Expose the Kabadi AI service interfaces to the FastAPI backend.
- Write unit and integration tests for generative AI responses, fallback handlers, and rate-limiting safeguards.

---

### 2. Pratik Nidhalkar ([@pratiknidhalkar2045](https://github.com/pratiknidhalkar2045))
**Domain:** Flutter Mobile Frontend  
**Dedicated Branch:** `feature/flutter-frontend`  
**Workload:** 25%

#### Key Responsibilities:
- Build and maintain the cross-platform **Flutter mobile application** (Android and iOS).
- Implement camera integration for live waste capture and gallery uploads.
- Design responsive UI screens:
  - Onboarding & Authentication
  - Waste Scanner & Real-Time Classification Result View
  - Kabadi AI Chat Interface
  - Scrap Vendor Locator & Pickup Request Management
  - User Dashboard (Eco-points, recycling history, savings tracker)
- Implement state management (Provider / BLoC) and HTTP service layer communicating with the FastAPI backend.
- Ensure smooth accessibility, error handling, and offline fallback screens.

---

### 3. Neel Marathe ([@NeelMarathe35](https://github.com/NeelMarathe35))
**Domain:** AI & Computer Vision  
**Dedicated Branch:** `feature/waste-detection`  
**Workload:** 25%

#### Key Responsibilities:
- Curate, clean, and annotate multi-class waste image datasets (Plastics, Paper, Cardboard, Glass, Metal, E-Waste, Organic).
- Train and fine-tune **YOLOv8 object detection and classification models**.
- Build image pre-processing and augmentation pipelines using **OpenCV**.
- Optimize inference speed, confidence scoring, and bounding box localization.
- Package the model for deployment (PyTorch `.pt`, ONNX, or TFLite) and provide clean Python inference wrappers for backend consumption.
- Benchmark precision, recall, and mAP@0.5 metrics across diverse lighting and cluttered waste conditions.

---

### 4. Arya Nivangune ([@Aryanivangune3334](https://github.com/Aryanivangune3334))
**Domain:** Backend & Database  
**Dedicated Branch:** `feature/backend-database`  
**Workload:** 25%

#### Key Responsibilities:
- Architect and develop the **FastAPI REST API** following modular asynchronous patterns.
- Design and manage the relational schema on **PostgreSQL** using **SQLAlchemy 2.0** and **Alembic** migrations.
- Implement secure authentication and authorization (JWT tokens, password hashing, user roles: Citizen, Kabadiwala, Admin).
- Build core database tables: Users, WasteDetections, PickupRequests, ScrapCategories, MarketRates, and RecyclingCenters.
- Integrate the AI inference services (`ai_vision` and `kabadi_ai`) into unified, validated API endpoints.
- Manage environment configurations, API documentation (Swagger/OpenAPI), database connection pooling, and error handling.

---

## Responsibility & Accountability Matrix (RACI)

| Milestone / Deliverable | Sangram | Pratik | Neel | Arya |
|:---|:---:|:---:|:---:|:---:|
| Project Setup & Git Workflow | **Accountable** | Consulted | Consulted | Responsible |
| Flutter App Architecture & UI | Consulted | **Accountable** | Informed | Consulted |
| YOLOv8 Model Training & Pipeline | Consulted | Informed | **Accountable** | Consulted |
| Database Schema & Migrations | Consulted | Informed | Informed | **Accountable** |
| FastAPI Backend Endpoints | Consulted | Consulted | Consulted | **Accountable** |
| Kabadi AI Advisory & Pricing | **Accountable** | Consulted | Consulted | Consulted |
| End-to-End System Integration | **Accountable** | Responsible | Responsible | Responsible |
| Testing & Documentation | Responsible | Responsible | Responsible | Responsible |

---

## Code Review & Collaboration Standards
- **Pull Request Reviews**: All PRs must have at least one approval from another team member before merging into `main`.
- **Cross-Domain Sync**: Any API contract change between Mobile and Backend requires approval from Pratik and Arya. Any model output schema change requires approval from Neel, Sangram, and Arya.

