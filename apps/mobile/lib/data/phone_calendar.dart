import 'package:domain/domain.dart';
import 'package:lesson_calendar/lesson_calendar.dart';
import 'package:use_cases/use_cases.dart';

// Adapter: port LessonCalendar preko našeg plugina. Na platformi bez nativnog dela plugin vrati false.
final class PhoneCalendar implements LessonCalendar {
  const PhoneCalendar();

  @override
  Future<bool> add(Lesson lesson) {
    final end = lesson.start.add(Duration(minutes: lesson.duration.minutes));
    return addToCalendar(
      CalendarEvent(
        title: 'Čas: ${lesson.professorName}',
        description: lesson.message.text,
        startMillis: lesson.start.millisecondsSinceEpoch,
        endMillis: end.millisecondsSinceEpoch,
      ),
    );
  }
}
