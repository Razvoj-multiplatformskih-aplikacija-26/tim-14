import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/calendar_api.g.dart',
    kotlinOut: 'android/src/main/kotlin/rs/raf/tim14/lesson_calendar/CalendarApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'rs.raf.tim14.lesson_calendar'),
  ),
)
class CalendarEvent {
  CalendarEvent({required this.title, required this.description, required this.startMillis, required this.endMillis});

  String title;
  String description;
  int startMillis;
  int endMillis;
}

@HostApi()
abstract class CalendarApi {
  // false: the phone has no calendar app.
  bool addEvent(CalendarEvent event);
}
