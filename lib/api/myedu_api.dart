// MyEdu API client. Endpoints from API_MAP.md (static analysis of the
// official app — see ~/workspace/myedu-app/API_MAP.md).
//
// Base: https://api3.myedu.oshsu.kg/ with failover to
// https://api.myedu.oshsu.kg/ (the official app retries on the backup host).
//
// READ-ONLY: the only POST is login. Every other call is a GET. No endpoint
// that can create, edit or delete marks (or any university record) exists in
// the official app, and none is wired in here. The app displays the
// university's numbers exactly as the API returns them.
//
// Auth: POST api/login {"email","password"} -> LoginResponse.authorisation.token.
// The token is sent as `Authorization: Bearer <token>`.
// There is NO refresh-token endpoint. Like the official app, this client
// silently re-logs in with the credentials stored on-device
// (flutter_secure_storage, Android Keystore-backed) when a call returns 401.
// The token's lifetime is not published; the official app's dex contains the
// string "token does not have an expiration set", which suggests tokens are
// long-lived, but that is NOT verified — live testing on the phone will tell.
//
// No credentials are ever logged. Only this file talks to the network.
import 'dart:typed_data';

import 'package:cronet_http/cronet_http.dart';
import 'package:dio/dio.dart';
import 'package:http/http.dart' as http;
import '../models.dart';
import '../storage.dart';

/// Dio transport backed by a package:http [http.Client] — here, Cronet
/// (Chromium's network stack). Dio's own adapter only knows Dart's
/// HttpClient, which could not reach the university server at all.
class _CronetAdapter implements HttpClientAdapter {
  final http.Client _client;
  _CronetAdapter(this._client);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final req = http.Request(options.method, options.uri);
    for (final entry in options.headers.entries) {
      final key = entry.key.toLowerCase();
      if (key == 'content-length' || key == 'host') continue;
      final value = entry.value;
      req.headers[entry.key] =
          value is List ? value.join(', ') : value.toString();
    }
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      req.bodyBytes = bytes;
    }
    final sendFuture = _client.send(req);
    final streamed = cancelFuture == null
        ? await sendFuture
        : await Future.any([
            sendFuture,
            cancelFuture.then(
              (_) => throw DioException(
                requestOptions: options,
                type: DioExceptionType.cancel,
              ),
            ),
          ]);
    return ResponseBody(
      streamed.stream.map((chunk) => Uint8List.fromList(chunk)),
      streamed.statusCode,
      headers: streamed.headers.map((k, v) => MapEntry(k, [v])),
      statusMessage: streamed.reasonPhrase,
      isRedirect: streamed.isRedirect,
    );
  }

  @override
  void close({bool force = false}) => _client.close();
}

class MyEduApiException implements Exception {
  final String message;
  const MyEduApiException(this.message);
  @override
  String toString() => message;
}

class _Endpoints {
  static const String login = 'api/login';
  static const String user = 'api/user';
  static const String studentInfo = 'api/studentinfo';
  static const String session = 'api/studentsession';
  static const String scheduleItems = 'api/studentscheduleitem';
  static const String lessonTimes = 'api/ep/schedule/schedulelessontime';
  static const String journal = 'api/student/journal';
}

/// Student context the API needs as query parameters: the active semester id
/// and the movement record ids. Read live from GET api/studentinfo — never
/// guessed (the values are per-student).
class _StudentContext {
  final int? activeSemester;
  final int? speciality;
  final int? eduForm;
  final int? eduYear;

  const _StudentContext({
    this.activeSemester,
    this.speciality,
    this.eduForm,
    this.eduYear,
  });

  bool get hasMovementIds =>
      speciality != null && eduForm != null && eduYear != null;
}

class MyEduApi {
  static const String baseUrl = 'https://api3.myedu.oshsu.kg';
  static const String backupBaseUrl = 'https://api.myedu.oshsu.kg';

  final Dio _dio;
  _StudentContext? _context;

  MyEduApi({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(seconds: 60),
              // The university server only answers browser-like requests.
              // The official app's interceptor sets exactly these headers
              // on every call (found in its code: WindowsInterceptor).
              // v1.0.2 sent these headers and STILL failed, so the headers
              // alone are not the cause — see the Cronet note below.
              headers: {
                'Accept': 'application/json, text/plain, */*',
                'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
                'Origin': 'https://myedu.oshsu.kg',
                'Referer': 'https://myedu.oshsu.kg/',
              },
            )) {
    // Network stack: Dart's own HttpClient (v1.0.0–1.0.2) could not reach
    // the server at all from the phone, while the official app (OkHttp)
    // and the phone's browser reach it fine — same host, same headers,
    // same login call. The remaining difference is the TLS/HTTP stack
    // itself (Dart is HTTP/1.1-only with its own TLS fingerprint).
    // So route Dio through Cronet — Chromium's network stack, the same
    // one the phone's browser uses (HTTP/2, modern TLS). If Cronet
    // cannot start on the phone, fall back to Dart's default stack.
    try {
      final engine = CronetEngine.build(
        cacheMode: CacheMode.memory,
        cacheMaxSize: 2 * 1024 * 1024,
        userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
        enableHttp2: true,
        // v1.0.3 failed with net::ERR_NAME_NOT_RESOLVED: Cronet's
        // built-in DNS resolver cannot resolve api3 on this phone's
        // network, while the phone's own (system) resolver can — the
        // official app and the browser use the system resolver. Force it.
        useBuiltInDnsResolver: false,
      );
      final cronet =
          CronetClient.fromCronetEngine(engine, closeEngine: true);
      _dio.httpClientAdapter = _CronetAdapter(cronet);
    } catch (_) {
      // keep Dio's default adapter
    }
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await SecureStore.readToken();
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (e, handler) async {
        final req = e.requestOptions;

        // 1) Session expired: silently re-log in with the credentials stored
        // on-device (the API has no refresh endpoint — this IS the refresh,
        // same as the official app). Only if that fails does the app show
        // the login screen again.
        if (e.response?.statusCode == 401 &&
            req.extra['reloginTried'] != true &&
            !req.path.contains(_Endpoints.login)) {
          final reloggedIn = await _trySilentLogin();
          if (reloggedIn) {
            final token = await SecureStore.readToken();
            req.headers['Authorization'] = 'Bearer $token';
            req.extra['reloginTried'] = true;
            try {
              final res = await _dio.fetch(req);
              return handler.resolve(res);
            } on DioException catch (retryError) {
              return handler.next(retryError);
            }
          }
        }

        // 2) Failover: api3 unreachable / server error -> retry once on the
        // backup host, like the official app's FailoverInterceptor.
        final isNetworkOrServerError = e.type ==
                DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            (e.response?.statusCode != null &&
                e.response!.statusCode! >= 500);
        if (isNetworkOrServerError &&
            req.extra['failoverTried'] != true &&
            req.baseUrl == baseUrl) {
          req.extra['failoverTried'] = true;
          try {
            final res = await _dio.fetch(
              req.copyWith(baseUrl: backupBaseUrl),
            );
            return handler.resolve(res);
          } on DioException catch (retryError) {
            return handler.next(retryError);
          }
        }

        handler.next(e);
      },
    ));
  }

  /// Silent re-login using the email/password stored on-device.
  /// Returns true when a fresh token was stored.
  Future<bool> _trySilentLogin() async {
    final email = await SecureStore.readEmail();
    final password = await SecureStore.readPassword();
    if (email == null || email.isEmpty || password == null || password.isEmpty) {
      return false;
    }
    try {
      final res = await _dio.post(
        _Endpoints.login,
        data: {'email': email, 'password': password},
      );
      final token = _extractToken(res.data);
      if (token == null || token.isEmpty) return false;
      await SecureStore.saveToken(token);
      _context = null; // re-read student context with the new token
      return true;
    } on DioException {
      return false;
    }
  }

  /// Logs in with the user's own MyEdu email/password. On success stores the
  /// token + credentials on-device (Keystore-backed secure storage, used only
  /// for silent re-login) and returns true. Returns false on bad credentials.
  /// Throws [MyEduApiException] on network/server errors.
  Future<bool> login(String email, String password) async {
    try {
      final res = await _dio.post(
        _Endpoints.login,
        data: {'email': email, 'password': password},
      );
      final token = _extractToken(res.data);
      if (token == null || token.isEmpty) return false;
      await SecureStore.saveSession(token, email, password);
      _context = null;
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 400) {
        return false;
      }
      throw MyEduApiException(_friendlyError(e));
    }
  }

  Future<void> logout() async {
    _context = null;
    await SecureStore.clear();
  }

  /// Launch check for persistent login: is the saved token still usable?
  /// Returns true when the server accepts the token (silently re-logging in
  /// first if it expired). Returns false only when the token AND the silent
  /// re-login both failed — then the app shows the login screen.
  /// A network error returns true: no internet must never log him out; the
  /// tabs show their own retry states when offline.
  Future<bool> hasValidSession() async {
    final token = await SecureStore.readToken();
    if (token == null || token.isEmpty) return false;
    try {
      await _dio.get(_Endpoints.user);
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) return false;
      return true; // offline or server hiccup: stay logged in
    }
  }

  /// Loads (and caches) the student context from GET api/studentinfo:
  /// active_semester + the movement ids the schedule calls need.
  Future<_StudentContext> _loadContext() async {
    if (_context != null) return _context!;
    final data = await _getJson(_Endpoints.studentInfo);
    var ctx = const _StudentContext();
    if (data is Map<String, dynamic>) {
      final movement = data['studentMovement'];
      final movementMap =
          movement is Map<String, dynamic> ? movement : null;
      ctx = _StudentContext(
        activeSemester: _asInt(data['active_semester']),
        speciality: _asInt(movementMap?['id_speciality']),
        eduForm: _asInt(movementMap?['id_edu_form']),
        eduYear: _asInt(movementMap?['id_edu_year']),
      );
    }
    _context = ctx;
    return ctx;
  }

  static int? _asInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString());
  }

  /// Session (marks) table — the same numbers as the portal Session tab.
  /// GET api/studentsession with id_semester = the active semester.
  /// If the student record cannot be read, falls back to semester 7
  /// (his current semester) rather than showing nothing.
  Future<List<SessionRow>> getSession() async {
    int semesterId = 7;
    try {
      final ctx = await _loadContext();
      if (ctx.activeSemester != null) semesterId = ctx.activeSemester!;
    } on MyEduApiException {
      // keep the semester-7 fallback
    }
    final data = await _getJson(
      _Endpoints.session,
      queryParameters: {'id_semester': semesterId},
    );
    final rows = <SessionRow>[];
    for (final item in _asList(data)) {
      if (item is! Map<String, dynamic>) continue;
      for (final s in _asList(item['subjects'])) {
        if (s is Map<String, dynamic>) {
          rows.add(SessionRow.fromSessionSubject(s));
        }
      }
    }
    return rows;
  }

  /// Timetable grouped by day, with lesson times joined by id_lesson.
  Future<List<ScheduleDay>> getSchedule() async {
    final ctx = await _loadContext();
    if (!ctx.hasMovementIds || ctx.activeSemester == null) {
      throw const MyEduApiException(
          'Could not load your student record, so the schedule cannot be shown. Try again later.');
    }
    final itemsData = await _getJson(
      _Endpoints.scheduleItems,
      queryParameters: {
        'id_speciality': ctx.speciality,
        'id_edu_form': ctx.eduForm,
        'id_edu_year': ctx.eduYear,
        'id_semester': ctx.activeSemester,
      },
    );

    // Lesson times (begin/end per lesson number) — nice to have; the
    // timetable still shows without them.
    final timeByLesson = <int, String>{};
    try {
      final timesData = await _getJson(
        _Endpoints.lessonTimes,
        queryParameters: {
          'id_speciality': ctx.speciality,
          'id_edu_form': ctx.eduForm,
          'id_edu_year': ctx.eduYear,
        },
      );
      for (final t in _asList(timesData)) {
        if (t is! Map<String, dynamic>) continue;
        final id = _asInt(t['id_lesson']);
        final begin = (t['begin_time'] ?? '').toString();
        final end = (t['end_time'] ?? '').toString();
        if (id != null && begin.isNotEmpty && end.isNotEmpty) {
          timeByLesson[id] = '$begin-$end';
        }
      }
    } on MyEduApiException {
      // times failed: lessons show without a time range
    }

    final byDay = <int, List<Lesson>>{};
    for (final wrapper in _asList(itemsData)) {
      if (wrapper is! Map<String, dynamic>) continue;
      for (final item in _asList(wrapper['schedule_items'])) {
        if (item is! Map<String, dynamic>) continue;
        final lesson = Lesson.fromScheduleItem(item, timeByLesson);
        byDay.putIfAbsent(lesson.day, () => []).add(lesson);
      }
    }
    final days = <ScheduleDay>[];
    final dayKeys = byDay.keys.toList()..sort();
    for (final d in dayKeys) {
      final lessons = byDay[d]!..sort((a, b) => a.lessonNo.compareTo(b.lessonNo));
      days.add(ScheduleDay(
        day: Lesson.dayName(d),
        date: '',
        lessons: lessons,
      ));
    }
    return days;
  }

  /// Student profile for the Home card (GET api/user + api/studentinfo).
  Future<StudentProfile?> getProfile() async {
    try {
      final userData = await _getJson(_Endpoints.user);
      Map<String, dynamic>? user;
      if (userData is Map<String, dynamic>) {
        final u = userData['user'];
        if (u is Map<String, dynamic>) user = u;
      }
      Map<String, dynamic>? info;
      try {
        final infoData = await _getJson(_Endpoints.studentInfo);
        if (infoData is Map<String, dynamic>) info = infoData;
      } on MyEduApiException {
        info = null;
      }
      if (user == null && info == null) return null;
      return StudentProfile.fromUserAndInfo(user, info);
    } on MyEduApiException {
      return null; // profile is nice-to-have; marks/schedule matter most
    }
  }

  /// Journal / attendance for one subject. Needs the subject's curricula id
  /// (from the session response) and subject-type id. Not wired to a tab yet:
  /// the values must be confirmed against live data first.
  Future<List<JournalEntry>> getJournal({
    required int curriculaId,
    required int subjectTypeId,
  }) async {
    try {
      final ctx = await _loadContext();
      final data = await _getJson(
        _Endpoints.journal,
        queryParameters: {
          'id_curricula': curriculaId,
          'id_semester': ctx.activeSemester ?? 7,
          'id_subject_type': subjectTypeId,
          'id_edu_year': ctx.eduYear,
        },
      );
      final list = _asList(data);
      return list
          .whereType<Map<String, dynamic>>()
          .map(JournalEntry.fromJson)
          .toList();
    } on MyEduApiException {
      return [];
    }
  }

  // ---- internals ----

  Future<dynamic> _getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final res = await _dio.get(path, queryParameters: queryParameters);
      return res.data;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        await SecureStore.clear();
        throw const MyEduApiException(
            'Session expired. Please log in again.');
      }
      throw MyEduApiException(_friendlyError(e));
    }
  }

  /// The API wraps lists in different ways; unwrap to a plain list.
  List<dynamic> _asList(dynamic data) {
    if (data is List) return data;
    if (data is Map<String, dynamic>) {
      for (final key in ['data', 'items', 'rows', 'result', 'subjects']) {
        final v = data[key];
        if (v is List) return v;
      }
    }
    return [];
  }

  /// Token lives at LoginResponse.authorisation.token.
  String? _extractToken(dynamic data) {
    if (data is String) return data;
    if (data is Map<String, dynamic>) {
      final auth = data['authorisation'];
      if (auth is Map<String, dynamic>) {
        final t = auth['token'];
        if (t is String && t.isNotEmpty) return t;
      }
      for (final key in ['token', 'accessToken', 'access_token', 'jwt', 'authToken']) {
        final v = data[key];
        if (v is String && v.isNotEmpty) return v;
      }
      final nested = data['data'];
      if (nested is Map<String, dynamic>) return _extractToken(nested);
    }
    return null;
  }

  /// Diagnostic error text: the exact failure kind and the underlying
  /// reason, so a failed login tells us WHAT failed (timeout, TLS
  /// handshake, DNS, refused) instead of the same vague line every time.
  String _friendlyError(DioException e) {
    final code = e.response?.statusCode;
    if (code != null) return 'MyEdu server error ($code). Try again later.';
    final detail = (e.error?.toString() ?? e.message ?? '').trim();
    final type = e.type.name;
    return 'Could not reach MyEdu [$type]${detail.isEmpty ? '' : ': $detail'}';
  }
}
