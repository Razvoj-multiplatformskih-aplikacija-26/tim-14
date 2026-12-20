import 'package:backoffice/data/local/local_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late LocalDatabase db;

  // Baza u memoriji, kao H2 u Spring testovima: svaki test kreće od prazne.
  setUp(() => db = LocalDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> signIn({DateTime? refreshedAt}) => db
      .into(db.signedInUsers)
      .insert(SignedInUsersCompanion.insert(id: 'milica', contract: '{}', refreshedAt: Value(refreshedAt)));

  test('knows who is signed in on this computer', () async {
    expect(await db.signedInId(), isNull);

    await signIn();

    expect(await db.signedInId(), 'milica');
  });

  test('clearing the session deletes the user and the lessons, but keeps the queue', () async {
    await signIn();
    await db.into(db.storedLessons).insert(StoredLessonsCompanion.insert(id: 'c-06', contract: '{}'));
    await db
        .into(db.queuedChanges)
        .insert(
          QueuedChangesCompanion.insert(idempotencyKey: 'key-1', userId: 'milica', lessonId: 'c-06', status: '{}'),
        );

    await db.clearSession();

    expect(await db.signedInId(), isNull);
    expect(await db.select(db.storedLessons).get(), isEmpty);
    final change = await db.select(db.queuedChanges).getSingle();
    expect(change.idempotencyKey, 'key-1');
    expect(change.problem, isNull);
  });

  // Ovo važi samo zbog store_date_time_values_as_text u build.yaml.
  test('a stored time comes back in UTC, with milliseconds', () async {
    final time = DateTime.utc(2026, 12, 20, 16, 5, 30, 123);

    await signIn(refreshedAt: time);

    expect((await db.select(db.signedInUsers).getSingle()).refreshedAt, time);
  });
}
