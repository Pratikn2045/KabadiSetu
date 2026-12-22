# KabadiSetu Mobile & Web Application (Flutter)

Cross-platform Flutter frontend for **KabadiSetu** supporting Web (Chrome), Android, and iOS.

## Prerequisites
- Flutter SDK `>= 3.x` (verified with Dart `^3.13.4`)
- FastAPI backend running locally on `http://127.0.0.1:8001` (or deployed HTTPS API endpoint)

## Configuration (`API_BASE_URL`)
All services (`AuthService`, `ListingService`, `EcosystemService`, `ValuationService`, `WasteDetectionService`, and `KabadiAIScreen`) resolve from `AppConstants.effectiveApiBaseUrl`:
- Default local dev URL: `http://127.0.0.1:8001`
- Override at run/build time with `--dart-define=API_BASE_URL=...`:

```powershell
cd mobile_app
flutter pub get

# Local Chrome Web
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8001

# Production Web Build
flutter build web --dart-define=API_BASE_URL=https://api.your-domain.com

# Static analysis & automated tests
flutter analyze
flutter test
```
