# My MyEdu

Personal MyEdu client for Osh State University (International Medical Faculty).
Log in with your own MyEdu email and password inside the app and see your
marks (Session table) and schedule live from the university MyEdu API
(`https://api3.myedu.oshsu.kg/`).

## What it does

- **Login screen** — email + password with show/hide. Your login is sent
  only to the university MyEdu server, and the session token is stored only
  on your phone in secure storage (`flutter_secure_storage`).
- **Marks tab** — Session table exactly like the portal: Subject, Module 1,
  Module 2, Control, Total. Pull to refresh. Shows the server's Total as-is
  (never recalculated — the portal itself shows totals that don't equal the
  sum of the columns, e.g. Infectious Diseases 0/17/0/18).
- **Schedule tab** — timetable by day with lesson times, teacher and room.
  Pull to refresh.
- **Profile tab** — your name, group, semester, and log out.

## READ-ONLY — by design

This app only DISPLAYS marks, schedule, journal and every university record.
It has no edit, change, update or submit feature for marks or any record.
No write endpoint is wired in — and no endpoint that can change a mark
exists in the official app at all (verified by static analysis, API_MAP.md
§10). The only POST the app makes is login.

## Persistent login — how it really works

- After you log in once, the token stays in secure storage on your phone.
  Closing the app never logs you out. Opening it a week later goes straight
  to your marks.
- The API has **no refresh-token endpoint**. So if the token ever expires
  (a call returns 401), the app silently logs in again with the email +
  password stored on your phone — exactly like the official app does. Only
  if that fails do you see the login screen again.
- Token lifetime is not published by the university. The official app's code
  contains the string "token does not have an expiration set", which suggests
  tokens are long-lived, but that is NOT verified — first login on the phone
  will tell. If you are asked to log in again after a week, say so: it means
  the token expired and the silent re-login did not work for some reason.
- No internet never logs you out: the app stays on your marks and shows a
  retry message instead.

## Known unknowns (need the first login on the phone to confirm)

From API_MAP.md §9 — the static map cannot settle these:

1. Mark mapping: point1/point2/point3/total/finally vs Module 1 / Module 2 /
   Control / Total. Current guess: point1→M1, point2→M2, point3→Control,
   total→Total. If a row looks wrong on the phone, this mapping is the first
   suspect.
2. Schedule `day` numbering (assumed 1 = Monday) and lesson-time format.
3. The concrete semester / speciality / edu-form / edu-year ids — read live
   from `api/studentinfo`, never guessed (semester falls back to 7 only if
   that call fails).
4. Whether any endpoint also needs the session cookie the official app
   injects (its name/value construction is not visible in the code).

## Privacy

- No credentials in chat, files, or code. Ever.
- No analytics, no extra permissions — only INTERNET.
- Original UI built for this app. Not the official app's code, assets,
  logo, or branding. Package `com.vignesh.myedu` (distinct from the official
  `myedu.oshsu.kg` so both can live on one phone).

## API

Endpoints were mapped from the official app by static analysis (no login
needed). See `API_MAP.md`. The university publishes no API docs — if an
endpoint changes, update the paths in `lib/api/myedu_api.dart`.

## Build

Local (this VM): Flutter 3.38.5 + Java 17 + Android SDK, `flutter pub get`,
`flutter analyze`, `flutter test`, `flutter build apk --release`.
Toolchain is installed under `~/sdks/` (flutter, jdk17, android-sdk,
gradle-8.14). `flutter analyze` is clean and `flutter test` passes 11/11.

Known local-build blocker (2026-12-20): the Gradle daemon cannot run on
this VM. The daemon starts and listens on 127.0.0.1, but the client gets
"Could not receive a message from the daemon" — the sandbox intercepts TCP
to the Java daemon process (permission `other_tcp` is Deny; a Java
cross-process loopback test returns the sandbox denial text, while the same
test in Python works, and `gradle help` in an empty directory fails
identically, so it is not the project). Fix: in Muse settings → Permissions
→ Direct network protocols, switch `other_tcp` from Deny to Ask, then retry
the build; or build via the GitHub Actions workflow below, or on a machine
with a normal Gradle setup.

CI (GitHub Actions): `.github/workflows/main.yml` — same steps, publishes the
APK to a GitHub Release. Needs 4 repo secrets for stable signing (see
`myedu-keystore-info.txt` in the private files folder — never in chat or git):
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`. Without them CI falls back to debug signing.

## Repo

Public open-source repo: https://github.com/vignesheswaramoorthy/My-myedu-app

MIT licensed. Issues and pull requests welcome — this is a real project
maintained by a medical student, not a demo.
