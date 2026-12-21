import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lesson_calendar/lesson_calendar.dart';
import 'package:lesson_calendar/src/calendar_api.g.dart';

const channel = 'dev.flutter.pigeon.lesson_calendar.CalendarApi.addEvent';

/// Answers the channel the way the Kotlin side would, and keeps every event that crossed it.
List<CalendarEvent> answerOnChannel(bool opened) {
  final events = <CalendarEvent>[];
  const codec = CalendarApi.pigeonChannelCodec;
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(channel, (message) async {
    final arguments = codec.decodeMessage(message)! as List<Object?>;
    events.add(arguments.single! as CalendarEvent);
    return codec.encodeMessage([opened]);
  });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(channel, null),
  );
  return events;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final event = CalendarEvent(
    title: 'Čas: Milica Jovanović',
    description: 'Spremam pismeni iz analize.',
    startMillis: DateTime.utc(2026, 12, 23, 16).millisecondsSinceEpoch,
    endMillis: DateTime.utc(2026, 12, 23, 17).millisecondsSinceEpoch,
  );

  test('on Android the event crosses the channel with every field, and the answer comes back', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final events = answerOnChannel(true);

    expect(await addToCalendar(event), isTrue);
    final sent = events.single;
    expect(
      (sent.title, sent.description, sent.startMillis, sent.endMillis),
      (event.title, event.description, event.startMillis, event.endMillis),
    );
  });

  test('a phone without a calendar app answers false', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    answerOnChannel(false);

    expect(await addToCalendar(event), isFalse);
  });

  test('a platform without the Kotlin side answers false without calling the channel', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final events = answerOnChannel(true);

    expect(await addToCalendar(event), isFalse);
    expect(events, isEmpty);
  });
}
