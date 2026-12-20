# MyEdu API Map — static analysis of the official app APK (Phase 1)

- **Source APK:** `~/workspace/user/files/DOC-20260416-WA0005_0_evc9.` — package `myedu.oshsu.kg`
- **Method:** static analysis ONLY. Dex files (`classes.dex`, `classes2.dex`, `classes3.dex`),
  `AndroidManifest.xml` and `resources.arsc` were inspected with `strings`, regex and a
  custom Python DEX parser (classes, fields, Retrofit annotations, Kotlin `@Metadata`,
  `Signature` annotations, and a bytecode scan for const-string / invoke references).
  No credentials were used, the app was never run, no dex code was executed, and no
  request was sent to any API. **All app code lives in `classes3.dex`** (924 classes in
  `myedu/oshsu/kg`); `classes.dex` / `classes2.dex` hold only libraries.
- **Date mapped:** 2026-12-20. App build: `app_release`, Kotlin metadata v1.9.0, Gson 2.8.9.
- **Scope note:** the rebuild is **READ-ONLY** for marks and all university records.
  Consistent with that, **no mark-writing endpoint exists anywhere in this APK** —
  every session/journal/schedule endpoint is a GET. The only POSTs are login, 2FA check,
  document links and document uploads (see below).

## 1. Base URLs

| Purpose | Base / host |
|---|---|
| MyEdu API (Retrofit, primary) | `https://api3.myedu.oshsu.kg/` |
| MyEdu API (failover host) | `api.myedu.oshsu.kg` (same paths, `https://`) |
| Student portal (WebView only, NOT Retrofit) | `https://myedu.oshsu.kg`, `#/Transcript`, `#/studentCertificate` |
| Self-update check (GitHub, unrelated to MyEdu) | `https://api.github.com/` |

> `api3.myedu.oshsu.kg` is NOT reachable from this VM (curl times out). That is a VM
> network limit, not a finding about the API. Reachability must be confirmed from the phone.

## 2. Auth flow

1. **Login** — `POST api/login`, JSON body `{"email": ..., "password": ...}` (Gson).
   Response: `LoginResponse { status: String, authorisation: AuthData { is_student: Boolean, token: String } }`.
   The app reads `authorisation.token` only; it does **not** branch on the `status` field
   in the login call sites. On failure the UI shows `Incorrect credentials` / `Login Failed: …`.
2. **Token is applied two ways on every request:**
   - `WindowsInterceptor` (OkHttp application interceptor, holds a mutable `authToken`)
     adds the header `Authorization: Bearer <token>` — confirmed by const-string refs
     `Authorization` + `Bearer ` inside `WindowsInterceptor.intercept`.
   - `UniversalCookieJar.injectSessionCookies(token)` injects session cookie(s) scoped to
     `myedu.oshsu.kg` (literal suffix seen: `; Domain=myedu.oshsu.kg; Path=/`).
     Cookie **name/value construction is UNKNOWN** (built in code, not a literal).
3. **Token storage (official app):** `PrefsManager.saveToken(token)`,
   `AccountManager.saveOrUpdateAccount(SavedAccount { id, email, password, token, name, lastName, avatarUrl, cachedAvatarPath })`.
   Accounts live in EncryptedSharedPreferences (`AccountManager$Companion.createEncryptedPrefs`,
   keys `KEY_ACCOUNTS`, `KEY_ACTIVE_ID`). Pref keys also seen: `pref_saved_email`,
   `pref_saved_pass`, `pref_remember_me`. Offline-cache keys: `user_data`, `profile_data`,
   `pay_status`, `verify_2fa_status`, `news_list`, `schedule_list`, `session_list`,
   `transcript_list`, `time_map`.
   > Rebuild note: do NOT copy the plaintext-password-in-prefs pattern; use
   > EncryptedSharedPreferences / Android Keystore and never log the token.
4. **Silent re-login (no refresh endpoint exists):** on app start and in
   `BackgroundSyncWorker`, `performSilentLogin` / `attemptLoginWithCredentials` re-run
   `POST api/login` with the saved email/password, then re-apply token via
   `setAuthToken` + `injectSessionCookies` + `saveToken`. `getFreshPersonalInfo` treats
   HTTP **401 `Unauthenticated`** as the trigger to re-authenticate.
5. **2FA — present in the interface, dead in this build:**
   `POST api/verify2FA` takes **no parameters** and returns
   `Verify2FAResponse { have_2fa, have_bot, have_role }`, but a bytecode scan of all
   three dex files finds **zero callers** of `OshSuApi.verify2FA`. The 2FA status the UI
   shows comes from the local pref key `verify_2fa_status` only. How (or whether) 2FA is
   actually completed, what request (if any) carries the code, and what `have_bot` means
   (Telegram bot?) are all **UNKNOWN** — needs live testing. Do not assume a code-entry
   API call exists.

## 3. Endpoint table

All methods are Kotlin `suspend` functions on the `OshSuApi` Retrofit interface and
return the DTO directly (not `Response<T>`), except the ones marked *raw* which return
`okhttp3.ResponseBody`. JSON is parsed with **Gson 2.8.9** (`@SerializedName` where the
JSON key differs from the Kotlin field name). `USED` / `DEAD` = whether any call site
exists in this build (bytecode invoke scan).

### 3.1 Auth

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| POST | `api/login` | JSON body `LoginRequest { email: String, password: String }` | `LoginResponse { status: String, authorisation: AuthData { is_student: Boolean, token: String } }` | USED — `MainViewModel.login`, `performSilentLogin`, `BackgroundSyncWorker.attemptLoginWithCredentials` |
| POST | `api/verify2FA` | *(none — no parameters on the interface method)* | `Verify2FAResponse { have_2fa: Boolean, have_bot: Boolean, have_role: Boolean }` | **DEAD — zero callers in this build** |

### 3.2 Session / marks (the grades screen)

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/studentsession?id_semester={id}` | Query `id_semester: Int` (from `StudentInfoResponse.active_semester`) | `List<SessionResponse>` | USED — `MainViewModel.fetchSession`, `BackgroundSyncWorker` sync |
| GET | `api/student/journal?id_curricula={}&id_semester={}&id_subject_type={}&id_edu_year={}` | 4× `Int` queries (`id_curricula` from `SessionSubjectWrapper.curricula.id`) | `List<JournalItem>` | USED — `MainViewModel.fetchJournal` |

**`SessionResponse`**
- `semester: SemesterObj { id: Int, name_en: String }`
- `subjects: List<SessionSubjectWrapper>`
  - `curricula: CurriculaObj { id: Int? }`
  - `graphic: GraphicInfo { begin: String, end: String }` (date strings; format UNKNOWN)
  - `marklist: MarkList { id: Long, point1: Double?, point2: Double?, point3: Double?, total: Double?, finalScore: Double? (JSON key `"finally"`), updated_at: String? }`
  - `subject: NameObj` (see §4)

**`JournalItem`** — `date: String, id_stream: Long? (JSON "id_stream"), label: Boolean?, mark: String?, teacher_name: String?, theme: String?`

> **Expected shape (from the portal, 2026-12-19 22:50 — shape reference only, NOT
> hardcoded values):** Faculty Therapy 2 all 0; Clinical pharmacology 10; Surgical
> diseases 20; Ophthalmology 16/17. The portal shows 4 columns (Module 1, Module 2,
> Control, Total) while `MarkList` has 5 numbers (`point1`, `point2`, `point3`, `total`,
> `finally`). The likely mapping is point1→Module 1, point2→Module 2,
> point3→Control, total/finally→Total — **UNKNOWN, must be confirmed with live data**.

### 3.3 Schedule + lesson times

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/studentscheduleitem?id_speciality={}&id_edu_form={}&id_edu_year={}&id_semester={}` | 4× `Int` queries (speciality / edu form / edu year from `MovementInfo`; semester = active semester) | `List<ScheduleWrapper>` | USED — `MainViewModel.loadScheduleNetwork`, `BackgroundSyncWorker.syncSchedule` |
| GET | `api/ep/schedule/schedulelessontime?id_speciality={}&id_edu_form={}&id_edu_year={}` | 3× `Int` queries | `List<LessonTimeResponse>` | USED — same two call sites as above |

**`ScheduleWrapper`** — `schedule_items: List<ScheduleItem>`
**`ScheduleItem`** — `day: Int`, `id_lesson: Int`,
`classroom: ClassroomObj { building: BuildingObj { info_en/kg/ru, name_en/kg/ru } }`,
`room: RoomObj { name_en: String }`, `stream: StreamObj { id: Int, numeric: Int? }`,
`subject: NameObj`, `subject_type: NameObj`, `teacher: TeacherObj { last_name: String, name: String }`
**`LessonTimeResponse`** — `begin_time: String, end_time: String, id_lesson: Int, lesson: LessonNum { num: Int }`

> UNKNOWN: `day` numbering (1 = Monday? 0 = Monday?) and the `begin_time`/`end_time`
> format (presumably `"HH:mm"`). Confirm live.

### 3.4 Profile / student info

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/user` | — | `UserResponse { user: UserData }` | USED — background sync + `getFreshPersonalInfo` |
| GET | `api/studentinfo` | — | `StudentInfoResponse` | USED — background sync + `getFreshPersonalInfo` |
| GET | `api/student/studentinfo?id_student={}&id_movement={}` | `id_student: Long, id_movement: Long` | *raw* `ResponseBody` | USED — transcript/reference PDF generation |
| GET | `api/student/image?id_student={}` | `id_student: Long` | `List<StudentImageItem { document_type: DocumentTypeInfo, id_document_type: Int?, url: String }` | **DEAD** |

**`UserData`** — `id: Long, name, last_name, father_name, email, email2, phone, birthday,
created_at, updated_at: String; id_aryz, id_avn, id_avn_student, id_university, id_user: Long?;
is_pds_approval, is_student: Boolean?; roles: List<?>` (element type UNKNOWN from the DTO)
**`StudentInfoResponse`** — `access_debt_credit_count: Int?, active_semester: Int?,
active_semesters: List<NameObj>, avatar: String?, is_have_image: Boolean?,
is_library_debt: Boolean?, pdsstudentinfo: PdsInfo, pdsstudentmilitary: MilitaryInfo,
studentMovement: MovementInfo, student_debt_transcript: List<?>, studentlibrary: List<?>,
total_price: List<?>` (the three `List<?>` element types are UNKNOWN — erased to `Object` in the dex)
**`PdsInfo`** — passport/personal record: `id, id_student, id_user: Long; address,
birth_address, birthday, created_at, updated_at, father_full_name, father_info, father_phone,
info, mother_full_name, mother_info, mother_phone, passport_number, phone, pin,
release_date, release_organ, residence_address, residence_phone, serial: String;
id_birth_country, id_birth_oblast, id_birth_region, id_citizenship, id_country,
id_exam_type, id_male, id_nationality, id_oblast, id_region, id_residence_country,
id_residence_oblast, id_residence_region, id_round, marital_status: Int?; is_ethnic,
is_have_document: Boolean?`
**`MovementInfo`** — enrolment/movement record: `id: Long, id_movement: Long,
id_avn_group, id_edu_form, id_edu_year, id_oo1, id_payment_form, id_period,
id_speciality, id_state_language_level, id_tariff_type, id_zo1: Int?; id_university: Long;
id_import_archive_user: Int?; avn_group_name, created_at, date_movement, info,
info_description, updated_at: String; citizenship: Int?; edu_form, faculty, language,
payment_form, speciality: NameObj; movement_info: MovementType; period: PeriodItem;
itngyrg: Object` (field name/type as in dex — purpose UNKNOWN)
**`MilitaryInfo`** — `id: Int?, id_student, id_user: Long?, created_at, date, name,
name_military, serial_number, updated_at: String`

### 3.5 Transcript

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/student/studenttranscript?id_student={}&id_movement={}` | `id_student: Long, id_movement: Long` | `List<TranscriptYear>` | USED — `MainViewModel.fetchTranscript` |
| GET | `api/student/studenttranscript?id_student={}&id_movement={}` | same (raw variant `getTranscriptDataRaw`) | *raw* `ResponseBody` | USED — transcript PDF generation |
| POST | `api/student/doc/form13link` | JSON body `DocIdRequest { id: Long }` | *raw* `ResponseBody` | USED — transcript PDF generation |
| POST | `api/student/doc/form13` | Multipart: `id` (`text/plain`), `id_student` (`text/plain`), `pdf` part (`application/pdf`) | *raw* `ResponseBody` | USED — `MainViewModel.uploadPdfOnly` |
| POST | `api/student/doc/form8link` | JSON body `DocIdRequest { id: Long }` | *raw* `ResponseBody` | USED — reference PDF generation |
| POST | `api/student/doc/form8` | Multipart: same three parts as form13 | *raw* `ResponseBody` | USED — `MainViewModel.uploadPdfOnly` |
| POST | `api/open/doc/showlink` | JSON body `DocKeyRequest { key: String }` | *raw* `ResponseBody` | **DEAD** |

**`TranscriptYear`** — `edu_year: String, semesters: List<TranscriptSemester>`
**`TranscriptSemester`** — `semester: String (JSON "semester"), subjects: List<TranscriptSubject>`
**`TranscriptSubject`** — `code: String?, credit: Double?, exam_rule: ExamRule,
mark_list: MarkList, subject: String? (JSON "subject")`
**`ExamRule`** — `alphabetic: String?, control_form: String?, digital: Double?, word_ru: String?`
(Response bodies of the doc-link/upload calls are raw — their JSON shape is UNKNOWN;
they are used only to obtain/resolve a document link or confirm an upload.)

### 3.6 Payment / tuition

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/studentPayStatus` | — | `PayStatusResponse { access_message: List<String>, need_summa: Double?, paid_summa: Double? }` | USED — background sync |
| GET | `api/studentprice` | — | `List<StudentPriceResponse { id: Int, payment: List<PaymentDetail>, title: String }` | USED — `MainViewModel.fetchTuitionDetails` |
| GET | `api/student/lsDebt` | — | `List<LsDebtItem { id: Long?, id_student: Long?, sum: Double?, description: String?, created_at, updated_at: String? }` | **DEAD** |
| GET | `api/student/paymenttype` | — | `List<PaymentTypeItem { id: Int, title: String?, created_at, updated_at: String? }` | **DEAD** |

**`PaymentDetail`** — `edu_form, edu_year, semester, speciality, tariff: String?,
id_semester: Int?, ls: Long?, paid, total: Double?`

### 3.7 Dictionaries / reference data (`api/open/*` and `api/control/*`)

All return `List<DictionaryItem>` unless noted. `DictionaryItem` =
`{ id: Int, id_integration: Int? (JSON "id_integration"),
id_integration_citizenship: Int? (JSON "id_integration_citizenship"),
name_en, name_kg, name_ru: String? }`.

| Method | Path | Response | Use |
|---|---|---|---|
| GET | `api/open/pdscountry` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/open/pdsmale` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/open/pdsnational` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/open/pdsoblast` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/open/pdsregion` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/open/pdsschool` | `List<DictionaryItem>` | USED — `IdDefinitions.loadAll` |
| GET | `api/control/regulations/eduyear` | `List<EduYear { active: Boolean, id: Int, name_en: String }` | USED — schedule sync |
| GET | `api/control/regulations/period` | `List<PeriodItem { active: Boolean?, end, start: String?, id: Int, name_en/kg/ru: String? }` | USED — `IdDefinitions.loadAll` |
| GET | `api/control/structure/university` | *raw* `ResponseBody` | USED — reference PDF generation |
| GET | `api/control/structure/specialitylicense?id_speciality={}&id_edu_form={}` | *raw* `ResponseBody` | USED — reference PDF generation |

> UNKNOWN: whether the `api/open/*` dictionary endpoints work without auth (the
> `open` prefix suggests yes, but no call site proves an unauthenticated call).

### 3.8 Other

| Method | Path | Request | Response | Use |
|---|---|---|---|---|
| GET | `api/studentscurricula?id_semester={}` | `id_semester: Int` | `List<CurriculaItem>` | **DEAD** |
| GET | `api/studentRegisterCheck?id_semester={}` | `id_semester: Int` | `List<String>` | **DEAD** (contents UNKNOWN) |
| GET | `api/studentAdviser` | — | *raw* `ResponseBody` | **DEAD** |
| GET | `api/appupdate` | — | `List<NewsItem { id: Int, title, message, created_at: String? }` | USED — background sync (method is named `getNews`; this is the news/announcement feed, not a version check) |
| GET | `api/studentnotification/notification` | — | *raw* `ResponseBody` | **DEAD** (notification count; body format UNKNOWN — probably a plain number) |

**`CurriculaItem`** (for the dead curricula call) — `id: Int, approval: Boolean?,
auditorium_load, credit, id_block, id_edu_form, id_edu_year, id_part, id_semester,
id_speciality, id_subject, workload: Int?, is_exam, is_extra_curricula, is_kpv,
required: Boolean?, name_semester, name_subject: String?,
studentIndependentWork: String? (JSON "student_indepent_work" — sic, typo in the API)`.

### 3.9 GitHub (self-update, not MyEdu)

| Method | Path | Request | Response |
|---|---|---|---|
| GET | `@Url` (full URL passed at call time, base `https://api.github.com/`) | `url: String` | `GitHubRelease { tag_name: String?, body: String?, assets: List<GitHubAsset { name, downloadUrl, contentType: String? }> }` |

## 4. Shared DTOs

**`NameObj`** (used for subject, subject_type, faculty, speciality, edu_form, language,
payment_form, and inside `active_semesters`) — `id: Int?, id_direction,
id_faculty_type, id_oo1, id_user: Long?, id_university: Long?, id_zo1: Int?,
code, created_at, info_en/kg/ru, name, name_en/kg/ru, number_name, short_name,
short_name_en/kg/ru: String?, faculty: NameObj?, status: Boolean?`.
Most name fields are nullable in the DTO; live responses populate only a subset
(typically `id` + `name_en`/`name_ru`).

## 5. Auth / token handling (client side)

- **Client singleton:** `NetworkClient` — fields `api: OshSuApi`, `githubApi: GitHubApi`,
  `cookieJar: UniversalCookieJar`, `deepSpy: DeepSpyInterceptor`,
  `failover: FailoverInterceptor`, `interceptor: WindowsInterceptor`.
  Base URLs are set in `NetworkClient.<clinit>`.
- **Header:** `Authorization: Bearer <token>` on every api3 request (via `WindowsInterceptor`).
- **Cookies:** `UniversalCookieJar` — in-memory `ArrayList<Cookie>` only (nothing persisted
  to disk); `loadForRequest(url)`, `saveFromResponse(url, cookies)`, `clear()`,
  `injectSessionCookies(token)` for the WebView/portal session.
- **No refresh-token endpoint.** Re-login with saved credentials is the refresh.
- **No custom `Accept`, `Content-Type` (beyond Gson JSON) or `User-Agent` headers** were
  found in app code — UNKNOWN whether the server requires any.

## 6. Interceptors

| Class | What it does (from class/method names + string literals; no execution) |
|---|---|
| `WindowsInterceptor` | Holds `authToken` (`getAuthToken`/`setAuthToken`); `intercept` adds `Authorization: Bearer <token>`. |
| `FailoverInterceptor` | Fields `primaryHost = "api3.myedu.oshsu.kg"`, `backupHost = "api.myedu.oshsu.kg"`, `isBackup: Boolean`; `rewriteUrl(request, useBackup)` rewrites the request URL to the other host. Log strings: `"FAILOVER"`, `"Failed on … . Switching host."`, `"Server Error … on …"`. Exact trigger (which HTTP codes / exceptions / timeouts) is **UNKNOWN** from static strings. |
| `DeepSpyInterceptor` | Logging/diagnostics interceptor; `isPlaintext(Buffer)` checks whether a body is loggable text. Logs request/response bodies in plaintext (debug aid — do NOT ship an equivalent that logs tokens/bodies). |
| `UniversalCookieJar` | See §5. In-memory only. |

## 7. Offline cache (Room) — for rebuild architecture

`MyEduRepository` syncs API data into Room (`MyEduDatabase`): `user_data`,
`grades` (GradeEntity: `id, idCurricula, semesterJson, subjectJson, graphicJson, marklistJson`),
`schedules` (ScheduleEntity: `id, day, id_lesson, classroomJson, roomJson, streamJson,
subjectJson, subjectTypeJson, teacherJson`), `journal` (JournalEntity: `id, curriculaId,
semesterId, eduYearId, subjectType, date, idStream, label, mark, teacherName, theme`),
`news` (NewsEntity), `pay_status` (PayStatusEntity: `need_summa, paid_summa,
accessMessagesJson`), `time_map` (TimeMapEntity: `lessonId, timeString`).
Sync entry points: `BackgroundSyncWorker` (periodic WorkManager sync: session, schedule,
lesson times, profile, user, pay status, news) and `MainViewModel.refreshAllData`.
The app works offline from this cache; the API is the source of truth on refresh.

## 8. Portal WebView (separate from the api3 API)

- The app also embeds a WebView on `https://myedu.oshsu.kg` with an injected JS
  auto-login: clears `localStorage`/`sessionStorage`, finds `input[type=email]` /
  `input[name=email]` and `input[type=password]`, fills the saved credentials and clicks
  the login/sign-in button (up to 40 attempts over ~20 s).
- Routes used: `#/Transcript`, `#/studentCertificate`.
- Transcript/reference PDFs are generated **in-app** from raw API data
  (`getStudentInfoRaw`, `getTranscriptDataRaw`, `getUniversityInfo`,
  `getSpecialityLicense`, `getReferenceLink`/`getTranscriptLink`) via
  `ReferencePdfGenerator` (JS template with `qrCodeUrl`, `transcriptData`, `linkId`,
  `licenseInfo`, `univInfo`), then optionally uploaded with `uploadPdf` /
  `uploadReferencePdf`. The PDF route is WebView/JS, not a pure API call.

## 9. Unknowns — need live testing with the user's own login on his phone

1. **Mark mapping:** which of `MarkList.point1/point2/point3/total/finally` is Module 1,
   Module 2, Control, Total (portal shows 4 columns; DTO has 5 numbers).
2. **`ScheduleItem.day` numbering** and **`begin_time`/`end_time` format**.
3. **Semester IDs:** the concrete `id_semester` for his current semester and the
   `id_speciality` / `id_edu_form` / `id_edu_year` values (from `StudentInfoResponse`
   / `MovementInfo` — read live, don't guess).
4. **Session cookie:** name/value built by `injectSessionCookies`; whether any endpoint
   needs the cookie in addition to the Bearer token.
5. **Failover trigger:** which failures switch api3 → api host.
6. **2FA:** whether `POST api/verify2FA` is ever required, what (if anything) it expects,
   what `have_bot` means. The method has no parameters and no callers in this build.
7. **Raw bodies:** format of `getNotificationCount`, `getRegisterCheck` (`List<String>`
   contents), `getStudentAdviser`, `getUniversityInfo`, `getSpecialityLicense`,
   `getStudentInfoRaw`, `getTranscriptDataRaw`, doc-link responses.
8. **Login errors:** exact error body / `status` values on wrong credentials (app shows
   `Incorrect credentials`; the JSON shape is UNKNOWN).
9. **Auth on `api/open/*`:** do the dictionary endpoints work without a token?
10. **`StudentInfoResponse` erased lists:** element types of `student_debt_transcript`,
    `studentlibrary`, `total_price`; `UserData.roles` element type.
11. **Required headers / rate limits:** none found in code; confirm live (and confirm
    the API is reachable from the phone at all — the VM cannot reach api3).
12. **`GraphicInfo.begin/end`** format; **`MovementInfo.itngyrg`** purpose.
13. **Notification count semantics:** what `api/studentnotification/notification` returns
    (count? list? — dead endpoint, body format UNKNOWN).

## 10. Method notes (for the next phase)

- DEX quirk encountered while parsing: in this APK, encoded-value *index* payloads
  (string/type/field/method) are stored as `(value_arg + 1)`-byte little-endian integers,
  not standard uleb128 — verified against Kotlin `@Metadata` (e.g. `LoginRequest`
  decodes to `email`, `password`). Any future dex tooling on this APK must use that rule.
- Retrofit interface is complete and self-contained: one interface (`OshSuApi`, 36 methods)
  + one `@Url` GitHub method. Rebuilding the client = Retrofit + Gson + OkHttp with the
  three interceptors above (minus `DeepSpyInterceptor` logging in production) and the
  login → Bearer + cookie flow.
- No endpoint in this APK can create, edit or delete marks, journal entries, schedule
  items or any university record. The rebuild stays read-only by construction.
