# MITHU AI BOT — Android Guest App

The Flutter app starts directly in guest mode. It does not require registration,
login, email verification, Supabase, MySQL, XAMPP, or a database.

## Guest data and privacy

- Conversations and generated-image history are stored in the app's private
  documents directory on the current device. They are not synchronized.
- App-private history is local JSON and image files; it is not encrypted at
  rest by this app. Uninstalling the app removes its private data.
- Voice recognition runs through Android's speech service after the user taps
  the microphone. Only the recognized text is sent to the backend; audio is not
  continuously recorded or uploaded by this app.
- A random `X-Installation-ID` is sent only to help the backend rate-limit
  requests. It is not an authentication credential and grants no data access.
- The backend does not persist guest conversations, uploads, or generated
  images. Generated image files and analysis uploads are temporary server-side
  inputs; generated image bytes are returned to the app and saved locally.

## Backend setup

Use the existing FastAPI application at `backend.api_server:app`. Its guest
runtime does not import Supabase Auth, database, RLS, or Storage code. Existing
Supabase migrations and legacy account modules in the repository are not used
by the guest API and must not be applied for this app.

Create an untracked `.env` from the repository's `.env.example`. Configure
`GOOGLE_API_KEY` in the backend environment only. The guest chat engine uses
Gemini's existing free-text model ladder; availability and quota are controlled
by Google and are not unlimited. Do not pass provider keys to Flutter or embed
them in the APK.

Example backend startup from the repository root:

```powershell
.\.venv\Scripts\python.exe -m uvicorn backend.api_server:app --host 0.0.0.0 --port 8765
```

For a hosting platform, bind to its assigned port and terminate HTTPS at the
platform's ingress or reverse proxy. Keep environment values in its secret
store. `GET /v1/health` is a database-free process health check.

### Public API protections and limits

The guest API validates request schemas, caps JSON and upload sizes, validates
file types and image dimensions, and applies per-IP and per-installation
in-memory rate limits. Image-generation daily quotas are also in memory and
reset when the process restarts. These limits do **not** coordinate across
multiple workers or instances. For a public deployment, use one worker until a
shared rate-limit store or gateway is configured, and add host-level abuse
controls before scaling. The installation ID is user-controlled and must not
be treated as identity or authentication.

Set `CORS_ORIGINS` only to exact HTTPS browser origins when a web client needs
cross-origin access. Native Android requests do not require CORS. The current
guest API does not require database variables or a shared APK secret.

### Image generation

Guest image generation is restricted to the local Automatic1111 provider;
paid Gemini, OpenAI, and Stability image providers are not activated by this
API. Set `JARVIS_IMAGE_PROVIDER=automatic1111` and configure
`AUTOMATIC1111_URL` to a trusted endpoint reachable **from the backend host**.
Leave it empty until that endpoint is known. A backend running in the cloud
cannot reach the developer's `localhost` or a private LAN address unless the
host has an explicitly configured route. Start Automatic1111 with its API
enabled and protect any reachable endpoint; do not expose an unauthenticated
image API directly to the public internet.

If a local image host is unavailable, image generation reports that it is
unavailable; the app does not silently switch to a paid provider.

## Configure and build the Flutter app

Install Flutter and Android build tools, then from `mobile` run:

```powershell
flutter pub get
flutter test
flutter analyze
flutter build apk --release --dart-define=MITHU_API_BASE_URL=https://<your-backend-host>
```

`MITHU_API_BASE_URL` is a public HTTPS URL, not a credential. Do not replace
the placeholder until the backend has actually been deployed and verified.
The Settings screen can also store a backend URL on this device; release builds
accept only HTTPS remote URLs. Local HTTP URLs are allowed only in debug builds
for the explicit development hosts.

The release APK output is:

```text
build/app/outputs/flutter-apk/app-release.apk
```

The repository's existing Android application ID is `com.mithu.aibot` and the
app label is `MITHU AI BOT`. The manifest declares Internet access and optional
microphone hardware/permission. No private provider credential, Supabase key,
database URL, or service-role key belongs in Flutter build arguments.

## Local history and app features

- Chat, voice turns, message editing/regeneration, conversation rename/delete,
  and clear-history operations use local per-device history.
- Image previews, downloads/shares, and generated-image history use local image
  bytes. Deleting or clearing history removes the associated files.
- Tamil and English assistant preferences and device voice/speech-rate settings
  are saved locally. Mixed-language output depends on the Gemini response and
  the installed Android speech recognition/TTS language data.
- The AI Vision and file-analysis screens upload only the selected file for
  that request; temporary server files are removed after processing.

## Android voice device controls

The Voice Companion recognizes a fixed set of device commands in English,
Tamil, and common Tanglish spellings. It can open WhatsApp, YouTube, Chrome,
Camera, Maps, and the dialer when Android reports a compatible app, open
Android Settings shortcuts, and raise or lower media volume by one step.
Settings shortcuts only open the Android settings screen; they do not toggle
Wi-Fi, Bluetooth, location, or other system settings. Volume changes use the
system media-volume controls and remain subject to device policy.

Calling, message composition, and alarm creation require an in-app confirmation
first. Calling only opens the system dialer with the number; it never places a
call. Messaging opens a draft in the user's messaging app; the user must press
Send. Alarm creation opens the installed clock app for review and saving. The
assistant does not read contacts, request SMS/call permissions, execute shell
commands, or launch arbitrary packages. Unsupported or uninstalled apps are
reported through the voice response.

Speech recognition starts only after the user taps the microphone and stops
when the app backgrounds. **“Hey Mithu” background wake-word listening is not
implemented.** On Android 12 and later, apps generally cannot start foreground
services from the background; microphone access has additional while-in-use
restrictions. Android 14+ requires microphone foreground-service declarations
and permissions, and does not make background microphone startup generally
available. A persistent listener also consumes battery, while Doze and
manufacturer-specific power controls can interrupt background work. An
always-available wake word would need a separate privacy/consent design,
visible foreground-service notification, supported-device testing, and
platform-policy review. It must not be assumed to work reliably when the app
is closed or the screen is off.

Android references:

- [Foreground service types: microphone](https://developer.android.com/develop/background-work/services/fgs/service-types#microphone)
- [Foreground-service background-start restrictions](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start)
- [Doze and App Standby](https://developer.android.com/training/monitoring-device-state/doze-standby)

## Verification status and release blockers

Automated backend guest tests and Flutter tests cover guest access, rate-limit
behavior, chat context, local history persistence/isolation, image file
persistence, and guest navigation. They use mocked AI/image responses and do
not verify live Gemini or Automatic1111 access.

No production HTTPS backend URL, configured Gemini credential, or reachable
Automatic1111 host has been verified by this repository setup. The release APK
was installed and launched on the `Pixel_7` Android emulator, and the Wi-Fi
Settings shortcut successfully opened Android's Wi-Fi settings activity. A
connected physical `V2548` device was detected, but ADB installation did not
complete; physical-device voice, app-launch, call, and messaging behavior
remain unverified. Before public distribution:

1. Deploy the guest API behind HTTPS and verify `/v1/health` from a physical
   Android device.
2. Configure and verify the backend's Gemini free-tier access and quotas.
3. Configure a trusted Automatic1111 endpoint or document image generation as
   unavailable.
4. Add shared or gateway-level rate limiting before deploying multiple workers.
5. Test microphone permission, Tamil/English speech recognition and TTS, image
   saving/sharing, logout-free relaunch, and local history on a physical device.
6. Test the Android device-control intents on physical devices with different
   Android versions and installed default apps.

No cloud service is selected by this project, no production endpoint is
invented, and no API is claimed to provide unlimited free usage.
