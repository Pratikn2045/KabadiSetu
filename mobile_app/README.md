# KabadiSetu Mobile Application (Flutter)

Cross-platform mobile application for **KabadiSetu** built with **Flutter** and **Dart**.  
**Module Owner:** Pratik Nidhalkar ([@pratiknidhalkar2045](https://github.com/pratiknidhalkar2045))  
**Branch:** `feature/flutter-frontend`

---

## ⚠️ Flutter SDK Notice

> **Flutter SDK is currently not installed in the local environment.**  
> In accordance with project engineering rules, auto-generated project files (such as `android/`, `ios/`, or `.dart_tool/`) are **not fabricated**. Once Flutter SDK is installed, the project skeleton will be generated using the official Flutter CLI.

---

## 🛠️ How to Install Flutter SDK

### On Windows:
1. **Download Flutter SDK**:
   - Visit the official download page: [https://docs.flutter.dev/get-started/install/windows](https://docs.flutter.dev/get-started/install/windows)
   - Download the latest stable release `.zip` bundle (e.g., `flutter_windows_3.x.x-stable.zip`).
2. **Extract**:
   - Extract the zip file to `C:\src\flutter` (avoid paths with spaces or special characters, such as `C:\Program Files\`).
3. **Add to System PATH**:
   - Press `Win + S` and search for **Environment Variables**.
   - Under **User variables**, edit `Path` and append: `C:\src\flutter\bin`.
4. **Verify Installation**:
   Open a new PowerShell terminal and run:
   ```powershell
   flutter doctor
   ```
5. **Install Android Toolchain & VS Code / Android Studio extensions**:
   - Install Android Studio with Command-line Tools and Android SDK.
   - Accept Android licenses: `flutter doctor --android-licenses`.

---

## 📱 Initializing the Flutter Project (Phase 2 Milestone)

Once `flutter doctor` reports no blocking issues, navigate to this directory and initialize the project:

```bash
cd mobile_app
flutter create . --org com.kabadisetu --project-name mobile_app
```

### Planned Folder Architecture inside `mobile_app/lib`:
```text
lib/
├── main.dart
├── core/
│   ├── constants/       # API endpoints, colors, asset paths
│   ├── theme/           # App themes (light/dark green eco-palette)
│   └── utils/           # Formatters, dialogs, image compression
├── data/
│   ├── models/          # WasteDetectionModel, UserProfile, ScrapVendor
│   ├── providers/       # State management (BLoC or Provider)
│   └── services/        # HTTP API client communicating with FastAPI
└── presentation/
    ├── screens/
    │   ├── splash/      # Splash / Onboarding
    │   ├── home/        # Dashboard with eco-points & stats
    │   ├── scanner/     # Camera preview & live YOLOv8 result display
    │   ├── chat/        # Kabadi AI chatbot advisory screen
    │   └── vendors/     # Scrap collector directory & booking
    └── widgets/         # Reusable UI widgets (cards, buttons, chips)
```

