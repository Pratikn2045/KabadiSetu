# SYSTEM ARCHITECTURE: KabadiSetu

**KabadiSetu** – AI-Powered Smart Waste Identification and Recycling Management System.

---

## 1. High-Level Architecture Overview

KabadiSetu integrates a cross-platform mobile frontend, a high-performance asynchronous REST backend, an AI computer vision inference engine, a Generative AI scrap valuation advisor, and a relational database.

```mermaid
flowchart TD
    subgraph Client["Mobile Client Layer (Flutter & Dart)"]
        UI["Flutter UI (Android / iOS)"]
        Camera["Camera / Gallery Capture"]
        State["State Management (BLoC / Provider)"]
        HTTP["HTTP Client Service (Dio / http)"]
        UI --> Camera
        Camera --> State
        State --> HTTP
    end

    subgraph Gateway["API Gateway / Backend Layer (FastAPI)"]
        API["FastAPI Application (app.main)"]
        Router["API Router (v1)"]
        Auth["Auth & Security (JWT)"]
        WasteEndpoint["/api/v1/waste"]
        KabadiAIEndpoint["/api/v1/kabadi-ai"]
        HealthEndpoint["/health"]
        
        API --> HealthEndpoint
        API --> Router
        Router --> Auth
        Router --> WasteEndpoint
        Router --> KabadiAIEndpoint
    end

    subgraph AI["Artificial Intelligence & ML Services"]
        Vision["Computer Vision Service (YOLOv8 & OpenCV)"]
        KabadiAI["Kabadi AI Engine (OpenAI API / LLM)"]
        Valuation["Scrap Market Valuation Logic"]
        
        WasteEndpoint --> Vision
        KabadiAIEndpoint --> KabadiAI
        KabadiAI --> Valuation
    end

    subgraph Data["Persistence Layer"]
        DB[(PostgreSQL Database)]
        ORM["SQLAlchemy 2.0 ORM"]
        Alembic["Alembic Migrations"]
        
        Router --> ORM
        ORM --> DB
        Alembic --> DB
    end

    HTTP -- "HTTPS / JSON & Multipart" --> API
```

---

## 2. Core Architectural Components

### A. Mobile Application (Flutter & Dart)
- **Role:** Primary touchpoint for citizens, scrap sellers, and field collectors.
- **Key Modules:**
  - **Camera & Media Picker:** Captures waste images with metadata (timestamp, GPS coordinates).
  - **Inference Results Display:** Displays detected waste material types, confidence scores, and bounding boxes.
  - **Kabadi AI Chat View:** Conversational interface for recycling recommendations and dynamic scrap valuation.
  - **Vendor Locator & Booking:** Shows nearby verified *kabadiwalas* and allows scheduling on-demand pickups.

### B. Backend Services (FastAPI & Python)
- **Role:** Central orchestrator for API requests, business workflows, authentication, and service integration.
- **Key Features:**
  - Asynchronous, non-blocking route handlers (`async def`).
  - Strict input validation and serialization via Pydantic v2.
  - Role-Based Access Control (RBAC): Citizen, Kabadiwala, Administrator.
  - Integrated health monitoring and OpenAPI documentation.

### C. AI Computer Vision Module (YOLOv8 & OpenCV)
- **Role:** Real-time object detection and classification of recyclables.
- **Detection Classes:**
  1. `Plastic` (bottles, containers, bags, polymers)
  2. `Paper & Cardboard` (cartons, newspapers, books)
  3. `Glass` (bottles, jars)
  4. `Metal` (aluminum cans, scrap iron, copper)
  5. `E-Waste` (cables, circuit boards, batteries, appliances)
  6. `Organic / Biodegradable` (food scraps, yard waste)
- **Pipeline:**
  1. Image normalization & resizing via OpenCV.
  2. YOLOv8 forward pass (`best.pt`).
  3. Non-Maximum Suppression (NMS) filtering.
  4. Output generation: class labels, confidence scores, bounding boxes, segregation category.

### D. Kabadi AI (Generative AI & Scrap Valuation)
- **Role:** Intelligent conversational assistant and economic valuation engine.
- **Key Capabilities:**
  - Translates computer vision output into plain-language segregation advice.
  - Computes dynamic scrap valuation based on:
    $$\text{Estimated Value} = \text{Estimated Weight (kg)} \times \text{Current Regional Scrap Rate (₹/kg)}$$
  - Generates actionable safety tips (e.g., how to handle broken glass, hazardous batteries).
  - Multi-language support (English, Hindi, Marathi).

### E. Database Layer (PostgreSQL & SQLAlchemy)
- **Role:** Structured, relational storage for transactions, users, and audit logs.
- **Key Relational Entities:**
  - `users`: Authentication credentials, contact details, user roles, rewards balance.
  - `waste_detections`: Image references, detected material classes, confidence scores, timestamps.
  - `scrap_categories`: Baseline material definitions, recyclability index, handling instructions.
  - `market_rates`: Real-time / daily scrap price benchmarks per material category.
  - `pickup_requests`: Status tracking (`pending`, `assigned`, `completed`, `cancelled`), pickup addresses, estimated vs finalized scrap weights.

---

## 3. End-to-End Data Flow

```text
[User Mobile] --(Captures Photo)--> [Flutter Client]
                                           |
                               (POST /api/v1/waste/detect)
                                           v
                                   [FastAPI Backend]
                                           |
                      +--------------------+--------------------+
                      |                                         |
                      v                                         v
            [YOLOv8 Vision Service]                  [PostgreSQL DB]
                      |                                (Save Detection)
         (Classes, Confidence, Box)                             |
                      |                                         |
                      +--------------------+--------------------+
                                           |
                              (Enrich with Kabadi AI)
                                           v
                              [Kabadi AI (OpenAI LLM)]
                                           |
                               (Valuation + Segregation)
                                           v
                                   [FastAPI Backend]
                                           |
                                   (Unified Response)
                                           v
                                    [Flutter Client]
```

---

## 4. Security & Scalability Considerations
1. **Zero Secret Leakage:** All secrets, keys, and credentials stored exclusively in environment files (`.env`).
2. **Stateless Backend:** FastAPI application is completely stateless to allow horizontal scaling with Uvicorn workers or containerized orchestrators (Docker / Kubernetes).
3. **Decoupled AI Pipeline:** Computer vision and LLM modules are decoupled via clean service interfaces, allowing future migration to dedicated GPU microservices if needed.

