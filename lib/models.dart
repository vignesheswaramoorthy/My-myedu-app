// Data models for MyEdu. Field names follow API_MAP.md (static analysis of
// the official app). NameObj fields are matched tolerantly (name_en /
// name_ru / name) because live responses populate only a subset.
//
// MARK MAPPING (best reading of the API, NOT yet confirmed live — see
// API_MAP.md §9.1): the portal shows Module 1 / Module 2 / Control / Total,
// the API's MarkList has point1 / point2 / point3 / total / finally.
// Mapping used here: point1 -> Module 1, point2 -> Module 2,
// point3 -> Control, total -> Total (the server's own total, shown as-is,
// never recalculated). `finally` is kept as finalMark for later checking.

/// One row of the Session (marks) table, like the portal shows.
class SessionRow {
  final String subject;
  final num module1;
  final num module2;
  final num control;
  final num total;
  final num finalMark; // MarkList "finally" — kept, not displayed yet

  const SessionRow({
    required this.subject,
    required this.module1,
    required this.module2,
    required this.control,
    required this.total,
    this.finalMark = 0,
  });

  static num _n(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v;
    return num.tryParse(v.toString()) ?? 0;
  }

  static String _s(dynamic v) => v == null ? '' : v.toString();

  /// Reads a NameObj (subject / teacher / faculty names): prefers English,
  /// falls back to Russian, then the plain `name` field.
  static String nameOf(dynamic v) {
    if (v == null) return '';
    if (v is String) return v;
    if (v is Map<String, dynamic>) {
      return _s(v['name_en'] ?? v['name_ru'] ?? v['name'] ??
          v['short_name_en'] ?? v['short_name']);
    }
    return v.toString();
  }

  factory SessionRow.fromJson(Map<String, dynamic> j) {
    return SessionRow(
      subject: nameOf(j['subject'] ?? j['subjectName'] ?? j['name'] ?? j['title']),
      module1: _n(j['module1'] ?? j['module_1'] ?? j['m1'] ?? j['point1']),
      module2: _n(j['module2'] ?? j['module_2'] ?? j['m2'] ?? j['point2']),
      control: _n(j['control'] ?? j['controlMark'] ?? j['kontrol'] ?? j['point3']),
      total: _n(j['total'] ?? j['sum'] ?? j['summa'] ?? j['totalMark']),
      finalMark: _n(j['finally'] ?? j['finalScore']),
    );
  }

  /// Parses one SessionSubjectWrapper from GET api/studentsession:
  /// { curricula, graphic, marklist { point1, point2, point3, total,
  ///   finally }, subject: NameObj }.
  factory SessionRow.fromSessionSubject(Map<String, dynamic> j) {
    final marklist = j['marklist'];
    final m = marklist is Map<String, dynamic> ? marklist : <String, dynamic>{};
    return SessionRow(
      subject: nameOf(j['subject']),
      module1: _n(m['point1']),
      module2: _n(m['point2']),
      control: _n(m['point3']),
      total: _n(m['total']),
      finalMark: _n(m['finally']),
    );
  }
}

/// One lesson in the timetable.
class Lesson {
  final String subject;
  final String time; // e.g. "08:00-09:30"
  final String teacher;
  final String room;
  final String kind; // lecture / practical / lab
  final int day; // API day number (see dayName)
  final int lessonNo; // id_lesson — used to join lesson times + sort

  const Lesson({
    required this.subject,
    required this.time,
    required this.teacher,
    required this.room,
    required this.kind,
    this.day = 0,
    this.lessonNo = 0,
  });

  static String _s(dynamic v) => v == null ? '' : v.toString();

  static int _i(dynamic v) {
    if (v == null) return 0;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? 0;
  }

  /// Day number -> weekday name. The API's numbering is UNCONFIRMED live
  /// (API_MAP.md §9.2); 1 = Monday is assumed, 0 is also treated as Monday.
  static String dayName(int day) {
    const names = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    if (day >= 1 && day <= 7) return names[day - 1];
    if (day == 0) return names[0];
    return 'Day $day';
  }

  factory Lesson.fromJson(Map<String, dynamic> j) {
    final start = _s(j['startTime'] ?? j['start'] ?? j['timeStart']);
    final end = _s(j['endTime'] ?? j['end'] ?? j['timeEnd']);
    final time = (start.isNotEmpty && end.isNotEmpty)
        ? '$start-$end'
        : _s(j['time'] ?? j['lessonTime']);
    return Lesson(
      subject: SessionRow.nameOf(
          j['subject'] ?? j['subjectName'] ?? j['discipline'] ?? j['name']),
      time: time,
      teacher: _s(j['teacher'] ?? j['teacherName'] ?? j['lecturer']),
      room: _s(j['room'] ?? j['cabinet'] ?? j['audience']),
      kind: _s(j['type'] ?? j['kind'] ?? j['lessonType']),
      day: _i(j['day']),
      lessonNo: _i(j['id_lesson'] ?? j['lessonNo']),
    );
  }

  /// Parses one ScheduleItem from GET api/studentscheduleitem:
  /// { day, id_lesson, classroom { building }, room { name_en },
  ///   stream, subject: NameObj, subject_type: NameObj,
  ///   teacher { last_name, name } }.
  /// Times come from GET api/ep/schedule/schedulelessontime, joined here
  /// by id_lesson (timeByLesson). If no time is known, shows "Lesson N".
  factory Lesson.fromScheduleItem(
      Map<String, dynamic> j, Map<int, String> timeByLesson) {
    final idLesson = _i(j['id_lesson']);
    final teacher = j['teacher'];
    String teacherName = '';
    if (teacher is Map<String, dynamic>) {
      final last = _s(teacher['last_name']);
      final first = _s(teacher['name']);
      teacherName = [last, first].where((s) => s.isNotEmpty).join(' ');
    } else {
      teacherName = _s(teacher);
    }
    final room = j['room'];
    String roomName = '';
    if (room is Map<String, dynamic>) {
      roomName = _s(room['name_en'] ?? room['name']);
    } else {
      roomName = _s(room);
    }
    return Lesson(
      subject: SessionRow.nameOf(j['subject']),
      time: timeByLesson[idLesson] ??
          (idLesson > 0 ? 'Lesson $idLesson' : ''),
      teacher: teacherName,
      room: roomName,
      kind: SessionRow.nameOf(j['subject_type']),
      day: _i(j['day']),
      lessonNo: idLesson,
    );
  }
}

/// One day of the timetable.
class ScheduleDay {
  final String day; // e.g. "Monday"
  final String date; // e.g. "2026-12-21" (may be empty)
  final List<Lesson> lessons;

  const ScheduleDay({required this.day, required this.date, required this.lessons});
}

/// Student profile shown on Home.
class StudentProfile {
  final String fullName;
  final String group;
  final String faculty;
  final String course; // e.g. "Semester 7"

  const StudentProfile({
    required this.fullName,
    required this.group,
    required this.faculty,
    required this.course,
  });

  static String _s(dynamic v) => v == null ? '' : v.toString();

  factory StudentProfile.fromJson(Map<String, dynamic> j) {
    return StudentProfile(
      fullName: _s(j['fullName'] ?? j['fio'] ?? j['name'] ?? j['studentName']),
      group: _s(j['group'] ?? j['groupName'] ?? j['studyGroup']),
      faculty: _s(j['faculty'] ?? j['facultyName'] ?? j['institute']),
      course: _s(j['course'] ?? j['semester'] ?? j['year']),
    );
  }

  /// Builds the profile from GET api/user (UserData) + GET api/studentinfo
  /// (active_semester + studentMovement: avn_group_name, faculty NameObj).
  factory StudentProfile.fromUserAndInfo(
      Map<String, dynamic>? user, Map<String, dynamic>? info) {
    final u = user ?? <String, dynamic>{};
    final movement = info?['studentMovement'];
    final m = movement is Map<String, dynamic> ? movement : <String, dynamic>{};
    final first = _s(u['name']);
    final last = _s(u['last_name']);
    final fullName = [first, last].where((s) => s.isNotEmpty).join(' ');
    final semester = info?['active_semester'];
    return StudentProfile(
      fullName: fullName,
      group: _s(m['avn_group_name']),
      faculty: SessionRow.nameOf(m['faculty']),
      course: semester != null ? 'Semester $semester' : '',
    );
  }
}

/// One journal / attendance entry (GET api/student/journal).
class JournalEntry {
  final String subject;
  final String date;
  final String status; // mark / attendance
  final String teacher;
  final String theme;

  const JournalEntry({
    required this.subject,
    required this.date,
    required this.status,
    this.teacher = '',
    this.theme = '',
  });

  static String _s(dynamic v) => v == null ? '' : v.toString();

  factory JournalEntry.fromJson(Map<String, dynamic> j) {
    return JournalEntry(
      subject: SessionRow.nameOf(j['subject'] ?? j['subjectName'] ?? j['name']),
      date: _s(j['date'] ?? j['lessonDate']),
      status: _s(j['mark'] ?? j['status'] ?? j['attendance']),
      teacher: _s(j['teacher_name'] ?? j['teacher']),
      theme: _s(j['theme']),
    );
  }
}
