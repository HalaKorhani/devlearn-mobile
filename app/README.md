# DevLearn app (Flutter)

Built with Flutter 3.41.9. Riverpod, Dio, go_router, flutter_secure_storage.

## Run on the Android emulator

Start the API first (see `../api/README.md`). The default address, `http://10.0.2.2:4000/api/v1`, reaches your computer
from the emulator.

```powershell
cd H:\flutter_projects\devlearn_mobile\app
```

```powershell
flutter run
```

On a real phone, use your computer's network address:

```powershell
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:4000/api/v1
```

Plain `http` works in Android debug builds and on the iOS local network only. Release builds need `https`.

## Notifications

Put your Firebase project's `google-services.json` (app id `com.devlearn.devlearn`, same project as the website) in
`android/app/`. It is not committed. Without it the Android build fails; without Google Play services the app runs
without notifications. iOS notifications are not set up.

## Test

```powershell
flutter analyze
```

```powershell
flutter test
```

## Build

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://your-api.example.com/api/v1
```

```powershell
flutter build appbundle --release --dart-define=API_BASE_URL=https://your-api.example.com/api/v1
```

Before publishing: set up Android release signing (the template signs release builds with the debug key) and replace the
default launcher icon.

iOS needs a Mac: `flutter build ipa --dart-define=API_BASE_URL=https://...`

## Layout

```
lib/
  core/        config, theme, network (ApiClient), storage, routing, shared widgets
  features/    auth, profile, onboarding, home, tracks, lesson, quiz, tutor, cv, interview, learning (shared data and models)
```
