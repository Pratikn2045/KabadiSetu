# Contributing to KabadiSetu

Thank you for contributing to **KabadiSetu**! To maintain clean code, dependable collaboration, and continuous integration, please adhere to this development guide.

---

## 1. Team Branches and Workflow

All team members must work on their assigned feature branches. Direct commits to `main` are strictly prohibited.

### Branch Mapping:
- `main` — Production release branch. Protected.
- `feature/flutter-frontend` — Owned by **Pratik Nidhalkar** (@pratiknidhalkar2045)
- `feature/waste-detection` — Owned by **Neel Marathe** (@NeelMarathe35)
- `feature/backend-database` — Owned by **Arya Nivangune** (@Aryanivangune3334)
- `feature/kabadi-ai` — Owned by **Sangram Mane** (@sangramm229)

For granular tasks or hotfixes, create sub-branches prefixed appropriately:
`feature/waste-detection-dataset-preprocessing` or `bugfix/api-health-cors`.

---

## 2. Development Workflow Step-by-Step

### Step 1: Sync with Main
Before starting any new task, ensure your local workspace is up-to-date:
```bash
git checkout main
git pull origin main
```

### Step 2: Switch to or Create Your Feature Branch
```bash
# Checkout your existing team feature branch
git checkout feature/<your-module>

# Or create a sub-task branch
git checkout -b feature/<your-module>-<task-name>
```

### Step 3: Local Development & Verification
- Ensure code runs cleanly without breaking tests.
- Backend: Run `pytest` and verify endpoints with `uvicorn app.main:app --reload`.
- Mobile: Verify static analysis using `flutter analyze` and run unit tests with `flutter test`.
- Vision: Ensure inference scripts run with documented model outputs.

### Step 4: Commit Guidelines
Use semantic, readable commit messages following the Conventional Commits format:
- `feat(backend): add postgresql connection pool and alembic setup`
- `feat(vision): train initial yolov8 model on plastic and paper classes`
- `feat(frontend): create waste scanner camera preview screen`
- `feat(kabadi-ai): implement scrap valuation prompt pipeline`
- `fix(api): correct cors headers on health check endpoint`
- `docs: update system architecture diagram`

Never include secrets, `.env` files, or binary datasets in commits.

### Step 5: Push and Open a Pull Request
```bash
git push -u origin <branch-name>
```
1. Open a Pull Request against `main`.
2. Use the provided [PR Template](.github/pull_request_template.md).
3. Request a review from the relevant module owner or repository lead (@sangramm229).
4. Resolve all reviewer comments and verify CI passes before merging.

---

## 3. Code Standards & Tooling

### Python (Backend, AI Vision, Kabadi AI)
- Follow **PEP 8** style guidelines.
- Use explicit type hints for function arguments and return types.
- Use Pydantic models for API request/response validation.
- Keep secrets in `.env` and load them via `pydantic-settings` or `python-dotenv`.

### Flutter & Dart (Frontend)
- Follow the official [Effective Dart](https://dart.dev/effective-dart) guidelines.
- Run `flutter analyze` to prevent linter warnings.
- Keep UI widgets modular and separated from business logic.

---

## 4. Need Help?
- Check [docs/SYSTEM_ARCHITECTURE.md](docs/SYSTEM_ARCHITECTURE.md) for architectural guidance.
- Check [docs/TEAM_CONTRIBUTIONS.md](docs/TEAM_CONTRIBUTIONS.md) to locate module owners.
- Open an Issue using GitHub Issue Templates for bug reports or feature proposals.

