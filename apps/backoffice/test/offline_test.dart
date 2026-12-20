import 'dart:convert';
import 'dart:io';

import 'package:api_mapping/api_mapping.dart';
import 'package:backoffice/data/demo_data.dart';
import 'package:backoffice/data/fail_switch.dart';
import 'package:backoffice/data/fake_lesson_repository.dart';
import 'package:backoffice/data/local/local_database.dart';
import 'package:backoffice/data/local_first_lessons.dart';
import 'package:domain/domain.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  // Jedan test namerno otvara drugu bazu, u svom fajlu, pa upozorenje drifta ovde ne važi.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final now = DateTime.now().toUtc();
  final confirmed = demoLessons(now).firstWhere((lesson) => lesson.id == const LessonId('c-06'));
  final pending = demoLessons(now).firstWhere((lesson) => lesson.id == const LessonId('c-01'));
  final note = LessonNote.parse('Razlomci').valueOrNull!;

  late LocalDatabase db;
  late FakeLessonRepository server;
  late LocalFirstLessons lessons;

  setUp(() {
    db = LocalDatabase(NativeDatabase.memory());
    server = FakeLessonRepository([confirmed, pending], FailSwitch(), delay: Duration.zero);
    lessons = LocalFirstLessons(db, server);
  });
  tearDown(() => db.close());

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

    expect((await server.find(confirmed.id))!.status, isA<Confirmed>());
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
    await RecordHeld(LocalFirstLessons(before, server), const SystemClock(), milica)(confirmed, note: note);
    await before.close();

    final after = LocalDatabase(NativeDatabase(file));
    addTearDown(after.close);
    final snapshot = (await LocalFirstLessons(after, server).watch(milica.id).first)!;

    expect(snapshot.lessons.single.status, isA<Held>());
    expect(snapshot.waiting, {confirmed.id});
  });

  test('when nobody is signed in, nothing is written', () async {
    await expectLater(RecordHeld(lessons, const SystemClock(), milica)(confirmed), throwsA(isA<RepositoryException>()));

    expect(await db.select(db.queuedChanges).get(), isEmpty);
    expect(await db.select(db.storedLessons).get(), isEmpty);
  });
}
