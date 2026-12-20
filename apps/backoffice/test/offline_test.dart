import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:api_mapping/api_mapping.dart';
import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/local/local_database.dart';
import 'package:backoffice/data/local_first_lessons.dart';
import 'package:blocs/blocs.dart';
import 'package:domain/domain.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

import 'fake_server.dart';

void main() {
  // Jedan test namerno otvara drugu bazu, u svom fajlu, pa upozorenje drifta ovde ne važi.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final now = DateTime.now().toUtc();
  final confirmed = demoLessons(now).firstWhere((lesson) => lesson.id == const LessonId('c-06'));
  final pending = demoLessons(now).firstWhere((lesson) => lesson.id == const LessonId('c-01'));
  final note = LessonNote.parse('Razlomci').valueOrNull!;

  late LocalDatabase db;
  late FakeServer server;
  late LocalFirstLessons lessons;

  setUp(() {
    db = LocalDatabase(NativeDatabase.memory());
    server = FakeServer([confirmed, pending]);
    lessons = LocalFirstLessons(db, server, server, const SystemClock());
  });
  tearDown(() => db.close());

  // Dugmad „Označi kao održan“ i „Nije održan“, kroz iste use case-ove kao u KT2.
  Future<void> pressHeld(LocalFirstLessons lessons) =>
      RecordHeld(lessons, const SystemClock(), milica)(confirmed, note: note);
  Future<void> pressNoShow(LocalFirstLessons lessons) => RecordNoShow(lessons, const SystemClock(), milica)(confirmed);

  // Šta ekran upravo prikazuje.
  Future<LessonSnapshot> screenOf(LocalFirstLessons lessons) async => (await lessons.watch(milica.id).first)!;
  Lesson lessonIn(LessonSnapshot snapshot, LessonId id) => snapshot.lessons.firstWhere((lesson) => lesson.id == id);

  Future<void> signIn(String id) =>
      db.into(db.signedInUsers).insert(SignedInUsersCompanion.insert(id: id, contract: '{}'));

  // Osvežavanje koje ne uspe, jer server ne odgovara.
  Future<void> refreshFails(LocalFirstLessons lessons) =>
      expectLater(lessons.refresh(milica.id), throwsA(isA<RepositoryException>()));

  // Milica je prijavljena, a lista je već jednom preuzeta.
  Future<void> downloaded(LocalDatabase db, List<Lesson> lessons) async {
    await db
        .into(db.signedInUsers)
        .insert(SignedInUsersCompanion.insert(id: milica.id.value, contract: '{}', refreshedAt: Value(now)));
    for (final lesson in lessons) {
      await db
          .into(db.storedLessons)
          .insert(StoredLessonsCompanion.insert(id: lesson.id.value, contract: jsonEncode(lesson.toDto().toJson())));
    }
  }

  test('before the first download there is nothing to show', () async {
    expect(await lessons.watch(milica.id).first, isNull);
  });

  test('the screen gets the stored lessons, sorted by start', () async {
    await downloaded(db, [pending, confirmed]);

    final snapshot = (await lessons.watch(milica.id).first)!;

    expect(snapshot.lessons, [confirmed, pending]);
    expect(snapshot.refreshedAt, now);
    expect(snapshot.waiting, isEmpty);
  });

  test('"held" shows at once and waits in the queue, and the server is not asked', () async {
    await downloaded(db, [confirmed]);
    final afterSave = lessons.watch(milica.id).firstWhere((snapshot) => snapshot!.waiting.isNotEmpty);

    // Isti use case kao u KT2.
    final result = await RecordHeld(lessons, const SystemClock(), milica)(confirmed, note: note);

    expect(result.isSuccess, isTrue);
    final snapshot = (await afterSave)!;
    final held = snapshot.lessons.single.status as Held;
    expect(held.note, note);
    expect(snapshot.waiting, {confirmed.id});

    final change = await db.select(db.queuedChanges).getSingle();
    expect(change.userId, milica.id.value);
    expect(change.lessonId, 'c-06');
    expect(change.status, contains('Razlomci'));
    expect(change.problem, isNull);

    expect(server.receivedKeys, isEmpty);
    expect(server.lessonWith(confirmed.id).status, isA<Confirmed>());
  });

  test('every change gets its own key', () async {
    await downloaded(db, [confirmed, pending]);

    await RecordHeld(lessons, const SystemClock(), milica)(confirmed);
    await RejectLesson(lessons, const SystemClock(), milica)(pending);

    final changes = await db.select(db.queuedChanges).get();
    expect(changes, hasLength(2));
    expect(changes.first.idempotencyKey, hasLength(32));
    expect(changes.first.idempotencyKey, isNot(changes.last.idempotencyKey));
  });

  test('a change survives closing the app', () async {
    final folder = await Directory.systemTemp.createTemp('offline_test');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/casovi.sqlite');

    final before = LocalDatabase(NativeDatabase(file));
    await downloaded(before, [confirmed]);
    await pressHeld(LocalFirstLessons(before, server, server, const SystemClock()));
    await before.close();

    final after = LocalDatabase(NativeDatabase(file));
    addTearDown(after.close);
    final snapshot = await screenOf(LocalFirstLessons(after, server, server, const SystemClock()));

    expect(snapshot.lessons.single.status, isA<Held>());
    expect(snapshot.waiting, {confirmed.id});
  });

  test('when nobody is signed in, nothing is written', () async {
    await expectLater(RecordHeld(lessons, const SystemClock(), milica)(confirmed), throwsA(isA<RepositoryException>()));

    expect(await db.select(db.queuedChanges).get(), isEmpty);
    expect(await db.select(db.storedLessons).get(), isEmpty);
  });

  group('refresh', () {
    test('without the server, the old list and the old time stay', () async {
      await downloaded(db, [confirmed]);
      server.failure = RepositoryFailure.unreachable;

      await refreshFails(lessons);

      final screen = await screenOf(lessons);
      expect(screen.lessons, [confirmed]);
      expect(screen.refreshedAt, now);
    });

    test('the new list replaces the old one', () async {
      final removed = demoLessons(now).firstWhere((lesson) => lesson.id == const LessonId('c-09'));
      await downloaded(db, [removed]);

      await lessons.refresh(milica.id);

      final screen = await screenOf(lessons);
      expect(screen.lessons, [confirmed, pending]);
      expect(screen.refreshedAt.isAfter(now), isTrue);
    });

    test('a change made offline is sent once, when the server is back', () async {
      await downloaded(db, [confirmed]);
      server.failure = RepositoryFailure.unreachable;
      await pressHeld(lessons);
      await refreshFails(lessons);
      expect((await screenOf(lessons)).waiting, {confirmed.id});

      server.failure = null;
      await lessons.refresh(milica.id);
      await lessons.refresh(milica.id);

      expect(server.receivedKeys, hasLength(1));
      expect((server.lessonWith(confirmed.id).status as Held).note, note);
      final screen = await screenOf(lessons);
      expect(screen.waiting, isEmpty);
      expect(lessonIn(screen, confirmed.id).status, isA<Held>());
    });

    test('when the answer is lost, it is sent again with the same key and done only once', () async {
      await downloaded(db, [confirmed]);
      await pressHeld(lessons);

      server.loseNextAnswer = true;
      await lessons.refresh(milica.id);
      expect((await screenOf(lessons)).waiting, {confirmed.id});
      await lessons.refresh(milica.id);

      expect(server.receivedKeys, hasLength(2));
      expect(server.receivedKeys.first, server.receivedKeys.last);
      expect(server.changesMade, 1);
      expect((await screenOf(lessons)).waiting, isEmpty);
    });

    test('a download does not overwrite a lesson whose change still waits', () async {
      await downloaded(db, [confirmed]);
      await pressHeld(lessons);

      server.sendFailure = RepositoryFailure.serverError;
      await lessons.refresh(milica.id);

      expect(server.lessonWith(confirmed.id).status, isA<Confirmed>());
      final screen = await screenOf(lessons);
      expect(lessonIn(screen, confirmed.id).status, isA<Held>());
      expect(screen.lessons, hasLength(2));
    });

    test('two refreshes at the same time send the change once', () async {
      await downloaded(db, [confirmed]);
      await pressHeld(lessons);

      await Future.wait([lessons.refresh(milica.id), lessons.refresh(milica.id)]);

      expect(server.receivedKeys, hasLength(1));
    });
  });

  group('two computers', () {
    late LocalDatabase otherDb;
    late LocalFirstLessons otherComputer;

    setUp(() async {
      otherDb = LocalDatabase(NativeDatabase.memory());
      otherComputer = LocalFirstLessons(otherDb, server, server, const SystemClock());
      await downloaded(db, [confirmed]);
      await downloaded(otherDb, [confirmed]);
    });
    tearDown(() => otherDb.close());

    test('another outcome is refused: the server version comes back, with the reason and the note', () async {
      await pressNoShow(otherComputer);
      await pressHeld(lessons);
      await otherComputer.refresh(milica.id);

      await lessons.refresh(milica.id);
      await lessons.refresh(milica.id);

      final screen = await screenOf(lessons);
      expect(lessonIn(screen, confirmed.id).status, isA<NoShow>());
      expect(screen.waiting, isEmpty);
      final refusal = screen.refusals.single;
      expect(refusal.lessonId, confirmed.id);
      expect((refusal.intended as Held).note, note);
      expect((refusal.reason! as InvalidTransition).from, isA<NoShow>());
      // Jednom sa svakog računara: odbijena izmena se ne šalje ponovo.
      expect(server.receivedKeys, hasLength(2));

      await lessons.dismissRefusal(refusal.key);
      expect((await screenOf(lessons)).refusals, isEmpty);
    });

    test('the same outcome is not a refusal', () async {
      await pressHeld(otherComputer);
      await pressHeld(lessons);

      await otherComputer.refresh(milica.id);
      await lessons.refresh(milica.id);

      expect(server.changesMade, 1);
      final screen = await screenOf(lessons);
      expect(screen.refusals, isEmpty);
      expect(screen.waiting, isEmpty);
    });
  });

  group('signing out', () {
    test("another user never sends Milica's change, and it goes out when she is back", () async {
      await downloaded(db, [confirmed]);
      await pressHeld(lessons);
      await db.clearSession();

      await signIn('jelena');
      await lessons.refresh(const UserId('jelena'));
      expect(server.receivedKeys, isEmpty);

      await db.clearSession();
      await signIn(milica.id.value);
      await lessons.refresh(milica.id);
      expect(server.receivedKeys, hasLength(1));
    });

    test('signing out in the middle of sending stops the rest of the queue', () async {
      await downloaded(db, [confirmed, pending]);
      await pressHeld(lessons);
      await RejectLesson(lessons, const SystemClock(), milica)(pending);
      server.afterSend = db.clearSession;

      await lessons.refresh(milica.id);

      expect(server.receivedKeys, hasLength(1));
      expect((await db.select(db.queuedChanges).getSingle()).lessonId, pending.id.value);
    });

    test('an expired login keeps the change in the queue', () async {
      await downloaded(db, [confirmed]);
      await pressHeld(lessons);
      server.failure = RepositoryFailure.sessionExpired;

      await refreshFails(lessons);

      final change = await db.select(db.queuedChanges).getSingle();
      expect(change.problem, isNull);
    });

    test('a list that arrives after signing out is not stored', () async {
      await downloaded(db, [confirmed]);
      final answer = Completer<void>();
      server.downloadWaitsFor = answer.future;

      final refreshing = lessons.refresh(milica.id);
      await db.clearSession();
      answer.complete();
      await refreshing;

      expect(await db.select(db.storedLessons).get(), isEmpty);
    });
  });

  // Isti Bloc kao na ekranu, nad pravom lokalnom bazom.
  test('the Bloc shows an offline change at once, and keeps the list while the server is off', () async {
    await downloaded(db, [confirmed]);
    server.failure = RepositoryFailure.unreachable;
    final bloc = LessonQueueBloc(
      lessons,
      milica,
      ConfirmLesson(lessons, const SystemClock(), milica),
      RejectLesson(lessons, const SystemClock(), milica),
      RecordHeld(lessons, const SystemClock(), milica),
      RecordNoShow(lessons, const SystemClock(), milica),
    );
    addTearDown(bloc.close);
    Future<LessonQueueLoaded> stateWhere(bool Function(LessonQueueLoaded state) test) async {
      bool matches(LessonQueueState state) => state is LessonQueueLoaded && test(state);
      return (matches(bloc.state) ? bloc.state : await bloc.stream.firstWhere(matches)) as LessonQueueLoaded;
    }

    bloc.add(QueueRequested());
    final opened = await stateWhere((state) => state.refreshFailure != null);
    expect(opened.rows, [QueueRow(confirmed)]);
    expect(opened.refreshFailure, RepositoryFailure.unreachable);

    bloc
      ..add(TabChanged(QueueTab.confirmed))
      ..add(HeldPressed(confirmed.id, note: note));
    final changed = await stateWhere((state) => state.snapshot.waiting.isNotEmpty);
    expect(changed.rows.single.tab, QueueTab.held);

    server.failure = null;
    bloc.add(QueueRefreshed());
    final sent = await stateWhere((state) => state.snapshot.waiting.isEmpty && state.refreshFailure == null);
    expect(sent.rows.map((row) => row.lesson.id), contains(confirmed.id));
    expect((server.lessonWith(confirmed.id).status as Held).note, note);
  });
}
