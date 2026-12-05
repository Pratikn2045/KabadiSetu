# Git Branching Strategy

To enable simultaneous development across four distinct technical domains (Frontend, Vision, Backend, and Generative AI) without code collisions, **KabadiSetu** follows a structured Git branching strategy.

---

## 🌳 Branch Hierarchy

```mermaid
gitGraph
   commit id: "Init project skeleton"
   branch feature/backend-database
   branch feature/waste-detection
   branch feature/kabadi-ai
   branch feature/flutter-frontend
   checkout feature/backend-database
   commit id: "FastAPI health & DB models"
   checkout feature/waste-detection
   commit id: "YOLOv8 pipeline"
   checkout feature/kabadi-ai
   commit id: "Scrap valuation logic"
   checkout feature/flutter-frontend
   commit id: "Flutter UI skeleton"
   checkout main
   merge feature/backend-database id: "PR: Backend base"
   merge feature/waste-detection id: "PR: Vision base"
   merge feature/kabadi-ai id: "PR: Kabadi AI base"
   merge feature/flutter-frontend id: "PR: Mobile base"
```

---

## 📌 Standard Branches

### 1. `main` (Production Branch)
- **Status:** Protected.
- **Rule:** No direct commits. All code enters `main` via reviewed Pull Requests.
- **Content:** Production-stable code, passing all unit tests, integration tests, and static checks.

---

### 2. Primary Domain Feature Branches

Each module lead works within their primary branch or task branches branched from it:

| Branch Name | Owner | Scope & Deliverables |
|:---|:---|:---|
| `feature/flutter-frontend` | Pratik Nidhalkar (@pratiknidhalkar2045) | Mobile UI, state management, camera capture, API client, local caching. |
| `feature/waste-detection` | Neel Marathe (@NeelMarathe35) | YOLOv8 training, dataset pipelines, OpenCV pre-processing, inference optimization. |
| `feature/backend-database` | Arya Nivangune (@Aryanivangune3334) | FastAPI routes, PostgreSQL schema, SQLAlchemy models, authentication, business logic. |
| `feature/kabadi-ai` | Sangram Mane (@sangramm229) | LLM prompts, scrap valuation engine, conversational recycling advisor, guardrails. |

---

## 🌿 Granular Task Branches (Optional & Recommended)

For specific tickets or bug fixes, branch out from the relevant domain branch:
- Format: `feature/<module>-<short-description>`
- Examples:
  - `feature/frontend-camera-preview`
  - `feature/vision-yolov8-quantization`
  - `feature/backend-jwt-auth`
  - `feature/kabadi-ai-market-rate-prompt`
- Bugfix format: `bugfix/<module>-<short-description>`

---

## 🔄 PR & Merge Flow

1. **Keep updated:** Regularly rebase or merge `main` into your feature branch:
   ```bash
   git checkout feature/backend-database
   git fetch origin
   git merge origin/main
   ```
2. **Push feature branch:**
   ```bash
   git push origin feature/backend-database
   ```
3. **Submit PR:** Open PR into `main` with detailed summary, test verification, and screenshots if applicable.
4. **Peer Review:** Minimum 1 code review approval required before merging.

