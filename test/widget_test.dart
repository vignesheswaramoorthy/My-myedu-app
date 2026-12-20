// Unit tests for MyEdu model parsing — no network, no credentials.
// Shapes follow API_MAP.md (static analysis of the official app).
// Run: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:my_myedu/models.dart';

void main() {
  test('SessionRow parses portal-style JSON', () {
    final row = SessionRow.fromJson({
      'subject': 'Faculty Therapy 2',
      'module1': 0,
      'module2': 0,
      'control': 0,
      'total': 0,
    });
    expect(row.subject, 'Faculty Therapy 2');
    expect(row.total, 0);
  });

  test('SessionRow parses string numbers', () {
    final row = SessionRow.fromJson({
      'subject': 'Clinical pharmacology',
      'module1': '10',
      'module2': '0',
      'control': '0',
      'total': '10',
    });
    expect(row.module1, 10);
    expect(row.total, 10);
  });

  test('SessionRow tolerates missing fields', () {
    final row = SessionRow.fromJson({'subject': 'Surgical diseases'});
    expect(row.subject, 'Surgical diseases');
    expect(row.module1, 0);
    expect(row.total, 0);
  });

  test('SessionRow parses a real SessionSubjectWrapper', () {
    // Shape from API_MAP.md §3.2: subjects[] of GET api/studentsession.
    final row = SessionRow.fromSessionSubject({
      'curricula': {'id': 123},
      'graphic': {'begin': '2026-09-01', 'end': '2026-12-31'},
      'marklist': {
        'id': 1,
        'point1': 15,
        'point2': 0,
        'point3': 0,
        'total': 15,
        'finally': 0,
      },
      'subject': {'id': 5, 'name_en': 'Faculty Therapy 2'},
    });
    expect(row.subject, 'Faculty Therapy 2');
    expect(row.module1, 15);
    expect(row.module2, 0);
    expect(row.control, 0);
    expect(row.total, 15);
  });

  test('SessionRow shows the server total as-is (never recalculated)', () {
    // Portal quirk, 2026-12-20: Infectious Diseases shows 0/17/0/18 —
    // the Total (18) is one more than the components. The app shows the
    // server's total, it does not add the columns up itself.
    final row = SessionRow.fromSessionSubject({
      'marklist': {
        'point1': 0,
        'point2': 17,
        'point3': 0,
        'total': 18,
        'finally': 1,
      },
      'subject': {'name_en': 'Infectious Diseases'},
    });
    expect(row.total, 18);
    expect(row.finalMark, 1);
  });

  test('Lesson parses time range', () {
    final lesson = Lesson.fromJson({
      'subject': 'Faculty Therapy 2',
      'startTime': '08:00',
      'endTime': '09:30',
      'teacher': 'Mamatova S.M.',
      'room': '101',
      'type': 'Lecture',
    });
    expect(lesson.time, '08:00-09:30');
    expect(lesson.teacher, 'Mamatova S.M.');
    expect(lesson.kind, 'Lecture');
  });

  test('Lesson parses a real ScheduleItem + joined lesson time', () {
    // Shape from API_MAP.md §3.3: GET api/studentscheduleitem.
    final lesson = Lesson.fromScheduleItem({
      'day': 1,
      'id_lesson': 2,
      'classroom': {
        'building': {'name_en': 'Main building'}
      },
      'room': {'name_en': '204'},
      'stream': {'id': 1, 'numeric': 1},
      'subject': {'id': 5, 'name_en': 'Faculty Therapy 2'},
      'subject_type': {'name_en': 'Practical'},
      'teacher': {'last_name': 'Mamatova', 'name': 'Sabira'},
    }, {
      2: '08:00-09:30',
    });
    expect(lesson.subject, 'Faculty Therapy 2');
    expect(lesson.day, 1);
    expect(Lesson.dayName(lesson.day), 'Monday');
    expect(lesson.time, '08:00-09:30');
    expect(lesson.teacher, 'Mamatova Sabira');
    expect(lesson.room, '204');
    expect(lesson.kind, 'Practical');
  });

  test('Lesson without a joined time shows its lesson number', () {
    final lesson = Lesson.fromScheduleItem({
      'day': 3,
      'id_lesson': 4,
      'subject': {'name_en': 'Ophthalmology'},
      'subject_type': {'name_en': 'Lecture'},
      'teacher': {'last_name': 'Ivanov', 'name': 'P.'},
      'room': {'name_en': '12'},
    }, {});
    expect(lesson.time, 'Lesson 4');
    expect(Lesson.dayName(3), 'Wednesday');
  });

  test('StudentProfile parses common fields', () {
    final p = StudentProfile.fromJson({
      'fullName': 'Eswaramoorthy Vignesh',
      'group': 'ИНл-3-23(В)',
      'faculty': 'International Medical Faculty',
      'course': '7 semester',
    });
    expect(p.fullName, 'Eswaramoorthy Vignesh');
    expect(p.group, 'ИНл-3-23(В)');
  });

  test('StudentProfile parses real api/user + api/studentinfo', () {
    final p = StudentProfile.fromUserAndInfo(
      {
        'id': 1,
        'name': 'Eswaramoorthy',
        'last_name': 'Vignesh',
        'email': 'eswaramoorthy211886@oshsu.kg',
      },
      {
        'active_semester': 7,
        'studentMovement': {
          'avn_group_name': 'ИНл-3-23(В)',
          'faculty': {'name_en': 'International Medical Faculty'},
        },
      },
    );
    expect(p.fullName, 'Eswaramoorthy Vignesh');
    expect(p.group, 'ИНл-3-23(В)');
    expect(p.faculty, 'International Medical Faculty');
    expect(p.course, 'Semester 7');
  });

  test('JournalEntry parses a real JournalItem', () {
    final e = JournalEntry.fromJson({
      'date': '2026-12-17',
      'mark': 'present',
      'teacher_name': 'Abylov K.T.',
      'theme': 'Anemia',
    });
    expect(e.date, '2026-12-17');
    expect(e.status, 'present');
    expect(e.teacher, 'Abylov K.T.');
    expect(e.theme, 'Anemia');
  });
}
