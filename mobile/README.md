# MITHU AI BOT for Android

This Flutter client is separate from the existing Windows PyQt dashboard. It
uses the Python application as its AI backend and does not bundle provider API
keys. The mobile app provides Chat, a full-screen animated robot voice mode,
image creation and vision/OCR, searchable conversation history, and settings.

## Backend setup

Install the repository's Python dependencies from the project root, then create
a long random backend token:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(32))"
$env:JARVIS_BACKEND_TOKEN = "paste-the-generated-token-here"
python -m uvicorn backend.api_server:app --host 0.0.0.0 --port 8765
```

The token must be at least 32 characters and is required for every API except
`/v1/health`; the server refuses protected requests when it is unset or weak.
Keep the token and AI/image-provider keys on the backend. Do not commit the
token or enter provider keys in the mobile app. For a public deployment, bind
Uvicorn to localhost behind an HTTPS reverse
proxy, restrict network access, and rotate the backend token if it is exposed.
The HTTP development exception is limited by the Android app to localhost and
the Android emulator host alias.

In the app, open **Settings → Backend connection**, enter the server URL and
backend token, and choose **Save and test connection**. For the Android
emulator, a local development server is reached at `http://10.0.2.2:8765`.
Physical devices and public servers should use a trusted HTTPS URL.

The API uses the existing `core.ai_engine`, image-generation and vision
providers, `actions.file_processor`, and `memory/conversation_history.json`.
Conversation and image history are protected by cross-process file locks so a
desktop app and backend on the same machine can safely use the shared stores.
A separately hosted backend has its own data directory unless the desktop and
server are deliberately configured to share persistent storage.

## Voice, image generation, and cost

Voice mode uses the Android speech-recognition service for microphone input and
Android text-to-speech for playback. The transcript is sent to the configured
backend over the authenticated voice-turn API. Android's selected speech
recognizer may process audio through its own service; review the device/provider
privacy settings. No audio WebSocket or server-side speech model is claimed.

Text chat, file/image analysis, and image generation use the providers
configured on the Python server. Provider billing, quotas, and network usage
apply; image generation and model analysis may incur charges. Android's native
speech and TTS availability varies by device and installed language packs.

## Build

Install Flutter 3.27 or later (Dart 3.6 or later), Android Studio/Android SDK, and a JDK 17
compatible with the installed Flutter Gradle tooling. The build environment
used to prepare this client did not have Flutter, Dart, or Android SDK tools, so
APK/AAB builds and device tests have not yet been run.

From `mobile/`:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
flutter build appbundle --release
```

The APK and AAB are written under `build/app/outputs/flutter-apk/` and
`build/app/outputs/bundle/release/`. If Flutter reports missing Gradle wrapper
files on a fresh checkout, create a scaffold in a separate directory:

```powershell
flutter create --platforms=android --org com.mithu --project-name mithu_ai_bot ..\mithu_ai_scaffold
```

Copy `android/gradlew`, `android/gradlew.bat`,
`android/gradle/wrapper/`, and `android/local.properties` from that scaffold
into this project's `android/` folder, then remove the temporary scaffold.
Retain this project's custom `MainActivity.kt`, manifest, network security
configuration, and app Gradle files. `local.properties` is machine-specific
and must not be committed.

## Codemagic

The repository-root `codemagic.yaml` runs Flutter analysis and tests, then
builds a debug APK plus release APK/AAB artifacts on pushes to `main`. It
creates the missing Gradle wrapper files in the build workspace, so no
machine-specific `local.properties` or generated wrapper files need to be
committed. The CI build uses Gradle 9.5.0, Android Gradle Plugin 9.1.1,
and explicitly selects JDK 17 for Flutter. AGP 9.1.1 supplies built-in Kotlin,
so the Android app does not apply a separate Kotlin Gradle plugin.

The debug APK is debug-signed for installation testing. Release APK/AAB
artifacts are not configured for store distribution until an Android keystore
is added to Codemagic and Gradle release signing is configured. Never commit a
keystore or its passwords to this public repository.
