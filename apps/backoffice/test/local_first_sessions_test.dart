import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/data/fake_session_repository.dart';
import 'package:backoffice/data/local/local_database.dart';
import 'package:backoffice/data/local_first_sessions.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  late LocalDatabase db;
  late FailSwitch network;
  late FakeSessionRepository server;
  late LocalFirstSessions sessions;

  setUp(() {
    db = LocalDatabase(NativeDatabase.memory());
    network = FailSwitch()..failure = RepositoryFailure.unreachable;
    server = FakeSessionRepository(network, delay: Duration.zero);
    sessions = LocalFirstSessions(db, server);
  });
  tearDown(() => db.close());

  Future<void> logInAs(String login) => sessions.logIn(login: login, password: FakeSessionRepository.password);

  // Sledeći poziv servera ne uspeva, kao da nema mreže.
  void goOffline() => network.failNext = true;

  // Na računaru je jedan preuzet čas i jedna neposlata izmena.
  final refreshedAt = DateTime.utc(2026, 12, 20, 16);
  Future<void> workABit() async {
    await db.update(db.signedInUsers).write(SignedInUsersCompanion(refreshedAt: Value(refreshedAt)));
    await db.into(db.storedLessons).insert(StoredLessonsCompanion.insert(id: 'c-06', contract: '{}'));
    await db
        .into(db.queuedChanges)
        .insert(
          QueuedChangesCompanion.insert(
            idempotencyKey: 'key-1',
            userId: milica.id.value,
            lessonId: 'c-06',
            status: '{}',
          ),
        );
  }

  // Posle odjave na računaru ostaje samo red izmena.
  Future<void> expectOnlyTheQueueIsLeft() async {
    expect(await db.signedInId(), isNull);
    expect(await db.select(db.storedLessons).get(), isEmpty);
    expect(await db.select(db.queuedChanges).get(), hasLength(1));
  }

  test('after a login, the app opens without the server with the same user', () async {
    await logInAs('profesor1');

    goOffline();

    expect(await sessions.current(), milica);
  });

  test('a wrong password is not remembered', () async {
    expect(await sessions.logIn(login: 'profesor1', password: 'pogrešna'), isNull);

    expect(await db.signedInId(), isNull);
  });

  test('without the server and with nobody remembered, the error is passed on', () async {
    goOffline();

    await expectLater(sessions.current(), throwsA(isA<RepositoryException>()));
  });

  test('when the server says the session is over, only the queue stays', () async {
    await logInAs('profesor1');
    await workABit();
    server.signedIn = null;

    expect(await sessions.current(), isNull);

    await expectOnlyTheQueueIsLeft();
  });

  test('logging out without the server still clears the computer, but not the queue', () async {
    await logInAs('profesor1');
    await workABit();
    goOffline();

    await expectLater(sessions.logOut(), throwsA(isA<RepositoryException>()));

    await expectOnlyTheQueueIsLeft();
  });

  test('an expired session is cleared before the app hears about it', () async {
    await logInAs('profesor1');
    await workABit();
    final heard = sessions.expirations.first;

    server.expire();
    await heard;

    await expectOnlyTheQueueIsLeft();
  });

  test('the same user keeps the stored lessons, another user never sees them', () async {
    await logInAs('profesor1');
    await workABit();

    await logInAs('profesor1');
    expect(await db.select(db.storedLessons).get(), hasLength(1));
    expect((await db.select(db.signedInUsers).getSingle()).refreshedAt, refreshedAt);

    await logInAs('admin1');
    expect(await db.signedInId(), admin.id.value);
    expect(await db.select(db.storedLessons).get(), isEmpty);
    expect((await db.select(db.signedInUsers).getSingle()).refreshedAt, isNull);
    expect(await db.select(db.queuedChanges).get(), hasLength(1));
  });
}
