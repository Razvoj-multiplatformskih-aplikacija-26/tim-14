import 'dart:convert';
import 'dart:io';

import 'package:api_contract/api_contract.dart';
import 'package:domain/domain.dart';
import 'package:http/http.dart' as http;
import 'package:relic/relic.dart' show IOAdapter, RelicServer;
import 'package:server/server.dart';
import 'package:test/test.dart';
import 'package:use_cases/use_cases.dart';

import 'support/mail.dart';
import 'support/memory.dart';
import 'support/unused.dart';

final fixedNow = DateTime.utc(2026, 12, 21, 18);

final class FixedClock implements Clock {
  @override
  DateTime now() => fixedNow;
}

const milica = User(id: UserId('milica'), name: 'Milica Jovanović', role: Role.professor);
const ana = User(id: UserId('ana'), name: 'Ana Marković', role: Role.student);

/// The changes the backoffice queues offline, sent the way the queue sends them: with an `Idempotency-Key`.
void main() {
  Lesson lesson(String id, LessonStatus status) => Lesson(
    id: LessonId(id),
    slotId: SlotId('s-$id'),
    listingId: const ListingId('l-math'),
    professorId: milica.id,
    professorName: milica.name,
    studentId: ana.id,
    studentName: ana.name,
    // Started half an hour ago, so held and no-show are allowed now.
    start: fixedNow.subtract(const Duration(minutes: 30)),
    duration: LessonDuration.minutes60,
    message: RequestMessage.parse('Zdravo').valueOrNull!,
    createdAt: fixedNow.subtract(const Duration(days: 3)),
    status: status,
  );

  late MemoryLessons lessons;
  late RecordingMailer mailer;
  late RelicServer server;
  late Uri base;
  final sessions = testSessions();

  setUp(() async {
    lessons = MemoryLessons([
      lesson('c-confirmed', Confirmed(at: fixedNow.subtract(const Duration(days: 2)))),
      lesson('c-pending', const Pending()),
    ]);
    mailer = RecordingMailer();
    server = RelicServer(() => IOAdapter.bind(InternetAddress.loopbackIPv4, port: 0));
    await server.mountAndStart(
      buildHandler(
        corsOrigins: const [],
        lessons: lessons,
        professors: MemoryProfessors(const []),
        verifications: UnusedVerifications(),
        sessions: sessions,
        notifications: testNotifications(mailer),
        answers: MemoryAnswers(),
        clock: FixedClock(),
      ),
    );
    base = Uri.parse('http://localhost:${server.port}');
  });
  tearDown(() => server.close());

  /// A POST as Milica. [key] goes in the `Idempotency-Key` header, as the queue sends it.
  Future<http.Response> post(String path, {Map<String, Object?>? body, String? key}) => http.post(
    base.replace(path: path),
    headers: {
      'Authorization': 'Bearer ${sessions.issue(milica)}',
      if (body != null) 'Content-Type': 'application/json',
      ApiHeaders.idempotencyKey: ?key,
    },
    body: body == null ? null : jsonEncode(body),
  );

  String? replayed(http.Response response) => response.headers[ApiHeaders.idempotentReplayed.toLowerCase()];

  String? codeOf(http.Response response) => (jsonDecode(response.body) as Map<String, Object?>)['code'] as String?;

  test('the same key and the same body get the saved answer, and the lesson is written once', () async {
    final first = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'key-1');
    final second = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'key-1');

    expect(first.statusCode, 200);
    expect(replayed(first), isNull);
    expect(second.statusCode, 200);
    expect(second.body, first.body);
    expect(replayed(second), 'true');
    expect(lessons.writes, 1);
  });

  test('the same key with another body is refused with 422, and the first change stays', () async {
    await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'key-1');
    final other = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Razlomci'}, key: 'key-1');

    expect(other.statusCode, 422);
    expect(codeOf(other), ErrorCodes.idempotencyKeyReused);
    expect(lessons.writes, 1);
    expect((lessons.stored(const LessonId('c-confirmed'))!.status as Held).note?.text, 'Procenti');
  });

  test('the same key on another action is another request, so it is refused too', () async {
    await post(ApiPaths.held('c-confirmed'), key: 'key-1', body: {});
    final other = await post(ApiPaths.noShow('c-confirmed'), key: 'key-1');

    expect(other.statusCode, 422);
    expect(codeOf(other), ErrorCodes.idempotencyKeyReused);
  });

  test('a refusal is saved too: the repeat gets the same 409 without running again', () async {
    // A pending lesson cannot be held: the use case refuses.
    final first = await post(ApiPaths.held('c-pending'), body: {}, key: 'key-1');
    final second = await post(ApiPaths.held('c-pending'), body: {}, key: 'key-1');

    expect(first.statusCode, 409);
    expect(codeOf(first), ErrorCodes.invalidTransition);
    expect(second.statusCode, 409);
    expect(second.body, first.body);
    expect(replayed(second), 'true');
  });

  test('a repeated rejection sends no second email', () async {
    final first = await post(ApiPaths.rejection('c-pending'), key: 'key-1');
    final second = await post(ApiPaths.rejection('c-pending'), key: 'key-1');

    expect(first.statusCode, 200);
    expect(replayed(second), 'true');
    expect(lessons.writes, 1);
    expect(mailer.sent, hasLength(1));
  });

  test('without a key and without a body it works as in KT2, and nothing is replayed', () async {
    final response = await post(ApiPaths.noShow('c-confirmed'));

    expect(response.statusCode, 200);
    expect(replayed(response), isNull);
    expect(lessons.stored(const LessonId('c-confirmed'))!.status, isA<NoShow>());
  });

  // Two computers recorded the same lesson offline, each with its own key. The first to reach the server wins.
  group('the conflict rule', () {
    test('the same intent: held, then held again, is 200 with one write', () async {
      final first = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'computer-1');
      final second = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'computer-2');

      expect(first.statusCode, 200);
      expect(second.statusCode, 200);
      expect(second.body, first.body);
      expect(lessons.writes, 1);
    });

    test('the same intent: held without a note after held with one keeps the note', () async {
      await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'computer-1');
      final second = await post(ApiPaths.held('c-confirmed'), body: {}, key: 'computer-2');

      expect(second.statusCode, 200);
      expect(lessons.writes, 1);
      expect((lessons.stored(const LessonId('c-confirmed'))!.status as Held).note?.text, 'Procenti');
    });

    test('the same intent: a second rejection is 200 with one write and one email', () async {
      await post(ApiPaths.rejection('c-pending'), key: 'computer-1');
      final second = await post(ApiPaths.rejection('c-pending'), key: 'computer-2');

      expect(second.statusCode, 200);
      expect(lessons.writes, 1);
      expect(mailer.sent, hasLength(1));
    });

    test('a conflict: held, then no-show, is 409 invalid-transition with the status that stays', () async {
      await post(ApiPaths.held('c-confirmed'), body: {}, key: 'computer-1');
      final second = await post(ApiPaths.noShow('c-confirmed'), key: 'computer-2');

      expect(second.statusCode, 409);
      expect(codeOf(second), ErrorCodes.invalidTransition);
      final from = (jsonDecode(second.body) as Map<String, Object?>)['from']! as Map<String, Object?>;
      expect(from['type'], 'held');
      expect(lessons.stored(const LessonId('c-confirmed'))!.status, isA<Held>());
    });

    test('a conflict: another note is refused, so neither note is lost without a trace', () async {
      await post(ApiPaths.held('c-confirmed'), body: {'note': 'Procenti'}, key: 'computer-1');
      final second = await post(ApiPaths.held('c-confirmed'), body: {'note': 'Razlomci'}, key: 'computer-2');

      expect(second.statusCode, 409);
      expect(codeOf(second), ErrorCodes.invalidTransition);
      expect((lessons.stored(const LessonId('c-confirmed'))!.status as Held).note?.text, 'Procenti');
    });
  });

  group('the time of the change', () {
    DateTime statusAt(http.Response response) {
      final status = (jsonDecode(response.body) as Map<String, Object?>)['status']! as Map<String, Object?>;
      return DateTime.parse(status['at']! as String);
    }

    test('a time from the past is kept: the lesson was held when the button was pressed', () async {
      final pressed = fixedNow.subtract(const Duration(minutes: 10));

      final response = await post(
        ApiPaths.held('c-confirmed'),
        body: HeldDto(recordedAt: pressed).toJson(),
        key: 'key-1',
      );

      expect(response.statusCode, 200);
      expect(statusAt(response), pressed);
    });

    test('a time from the future is replaced by the server\'s time', () async {
      final response = await post(
        ApiPaths.noShow('c-confirmed'),
        body: RecordedDto(recordedAt: fixedNow.add(const Duration(hours: 5))).toJson(),
        key: 'key-1',
      );

      expect(response.statusCode, 200);
      expect(statusAt(response), fixedNow);
    });

    test('the lesson must have started at the time of the change, not when it arrives', () async {
      // Pressed before the lesson began (it started 30 minutes before the server's now).
      final tooEarly = fixedNow.subtract(const Duration(hours: 1));

      final response = await post(
        ApiPaths.held('c-confirmed'),
        body: HeldDto(recordedAt: tooEarly).toJson(),
        key: 'key-1',
      );

      expect(response.statusCode, 409);
      expect(codeOf(response), ErrorCodes.lessonNotStarted);
    });
  });
}
