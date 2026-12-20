import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/data/fake_lesson_repository.dart';
import 'package:backoffice/data/temporary_sender.dart';
import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  final now = DateTime.now().toUtc();
  const confirmed = LessonId('c-06');
  const pending = LessonId('c-01');
  final held = Held(at: now, note: LessonNote.parse('Razlomci').valueOrNull);
  final noShow = NoShow(at: now);

  late FailSwitch network;
  late FakeLessonRepository server;
  late TemporarySender sender;

  setUp(() {
    network = FailSwitch()..failure = RepositoryFailure.unreachable;
    server = FakeLessonRepository(demoLessons(now), network, delay: Duration.zero);
    sender = TemporarySender(server);
  });

  Future<LessonStatus> statusOnServer(LessonId id) async => (await server.find(id))!.status;

  test('held is saved on the server, with the note', () async {
    expect(await sender.send(confirmed, held, key: 'key-1'), isA<Success<Lesson>>());

    expect(await statusOnServer(confirmed), held);
  });

  test('a no-show is saved on the server', () async {
    expect(await sender.send(confirmed, noShow, key: 'key-1'), isA<Success<Lesson>>());

    expect(await statusOnServer(confirmed), noShow);
  });

  test('a rejection is saved on the server', () async {
    final rejected = Rejected(cause: RejectionCause.byProfessor, at: now);

    expect(await sender.send(pending, rejected, key: 'key-1'), isA<Success<Lesson>>());

    expect(await statusOnServer(pending), rejected);
  });

  test('a lesson the server does not have is refused', () async {
    expect(await sender.send(const LessonId('nema-ga'), held, key: 'key-1'), const Failure<Lesson>(NotFound()));
  });

  test('when the answer was lost and the change is sent again, it is a success and nothing is written', () async {
    final heldBefore = Held(at: now.subtract(const Duration(minutes: 1)), note: held.note);
    await sender.send(confirmed, heldBefore, key: 'key-1');

    expect(await sender.send(confirmed, held, key: 'key-1'), isA<Success<Lesson>>());

    expect(await statusOnServer(confirmed), heldBefore);
  });

  test('when the server refuses another outcome, the reason is passed on', () async {
    final lesson = (await server.find(confirmed))!.copyWith(status: noShow);
    final refusal = InvalidTransition(from: noShow, to: held);

    final result = await TemporarySender(_RefusingServer(lesson, refusal)).send(confirmed, held, key: 'key-1');

    expect(result, Failure<Lesson>(refusal));
  });

  test('without the server the error is passed on, so the change stays in the queue', () async {
    network.failNext = true;

    await expectLater(
      sender.send(confirmed, held, key: 'key-1'),
      throwsA(isA<RepositoryException>().having((e) => sendAgain(e.failure), 'sendAgain', isTrue)),
    );
  });
}

// FakeLessonRepository ne proverava da li je prelaz dozvoljen, a pravi server proverava. Ovaj uvek odbije upis.
final class _RefusingServer extends Fake implements LessonRepository {
  _RefusingServer(this._lesson, this._error);

  final Lesson _lesson;
  final DomainError _error;

  @override
  Future<Lesson?> find(LessonId id) async => _lesson;

  @override
  Future<Result<Lesson>> save(Lesson lesson, {required LessonStatus from}) async => Failure(_error);
}
