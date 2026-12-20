import 'dart:convert';
import 'dart:math';

import 'package:api_contract/api_contract.dart';
import 'package:api_mapping/api_mapping.dart';
import 'package:domain/domain.dart';
import 'package:drift/drift.dart';
import 'package:use_cases/use_cases.dart';

import 'local/local_database.dart';

// Časovi prvo iz lokalne baze: ekran čita samo odavde, i dugme upisuje samo ovde.
// Use case-ovi vide običan LessonRepository, pa se zbog rada bez mreže ne menjaju.
final class LocalFirstLessons implements LessonRepository {
  LocalFirstLessons(this._db, this._remote);

  final LocalDatabase _db;

  // Server. Treba samo za ono što bez mreže ne može.
  final LessonRepository _remote;

  // ----- Čitanje: samo iz lokalne baze -----

  // Trenutno stanje, pa novo posle svake promene u bazi. null: lista na ovom računaru još nije preuzeta.
  Stream<LessonSnapshot?> watch(UserId professor) {
    // Rezultat ovog upita ne koristimo. On služi da nam drift javi kad se neka od tri tabele promeni.
    final changes = _db.customSelect('SELECT 1', readsFrom: {_db.signedInUsers, _db.storedLessons, _db.queuedChanges});
    return changes.watch().asyncMap((_) => _read(professor));
  }

  Future<LessonSnapshot?> _read(UserId professor) async {
    final user = await (_db.select(
      _db.signedInUsers,
    )..where((row) => row.id.equals(professor.value))).getSingleOrNull();
    final refreshedAt = user?.refreshedAt;
    if (refreshedAt == null) return null;

    final storedLessons = await _db.select(_db.storedLessons).get();
    final lessons = [for (final row in storedLessons) _lessonOf(row)];
    lessons.sort((a, b) => a.start.compareTo(b.start));

    final waitingChanges = await _waitingOf(professor);
    final waiting = {for (final change in waitingChanges) LessonId(change.lessonId)};

    return LessonSnapshot(lessons, refreshedAt: refreshedAt, waiting: waiting);
  }

  // ----- Upis: samo u lokalnu bazu -----

  // Server se ovde ne zove. from nam ne treba: da li je čas u međuvremenu promenjen, odlučiće server kad izmena stigne.
  @override
  Future<Result<Lesson>> save(Lesson lesson, {required LessonStatus from}) async {
    final user = await _db.signedInId();
    if (user == null) {
      throw const RepositoryException('Signed out', failure: RepositoryFailure.sessionExpired);
    }

    // Čas i red izmena zajedno: ili se upiše oboje, ili ništa.
    await _db.transaction(() async {
      await _store(lesson);
      await _db
          .into(_db.queuedChanges)
          .insert(
            QueuedChangesCompanion.insert(
              // Ključ nastaje jednom, ovde. Svako slanje iste izmene nosi isti ključ.
              idempotencyKey: _newKey(),
              userId: user,
              lessonId: lesson.id.value,
              status: jsonEncode(lesson.status.toDto().toJson()),
            ),
          );
    });
    return Success(lesson);
  }

  // ----- Samo uz mrežu: pravo na server -----

  @override
  Future<Result<Confirmation>> saveConfirmation(Confirmation confirmation) => _remote.saveConfirmation(confirmation);

  @override
  Future<List<Lesson>> lessonsForSlot(SlotId slot) => _remote.lessonsForSlot(slot);

  @override
  Future<List<Lesson>> lessonsOfProfessor(UserId professor) => _remote.lessonsOfProfessor(professor);

  @override
  Future<List<Lesson>> lessonsOf(UserId student) => _remote.lessonsOf(student);

  @override
  Future<Set<SlotId>> takenSlotsOf(UserId professor) => _remote.takenSlotsOf(professor);

  @override
  Future<Lesson?> find(LessonId id) => _remote.find(id);

  @override
  Future<LessonId> nextId() => _remote.nextId();

  @override
  Future<Result<Lesson>> create(Lesson lesson) => _remote.create(lesson);

  // ----- Pomoćno -----

  // Izmene ovog profesora koje još čekaju slanje, redom kojim su nastale.
  Future<List<QueuedChange>> _waitingOf(UserId professor) =>
      (_db.select(_db.queuedChanges)
            ..where((row) => row.userId.equals(professor.value) & row.problem.isNull())
            ..orderBy([(row) => OrderingTerm.asc(row.id)]))
          .get();

  // Upiše čas, ili zameni onaj sa istim id-jem.
  Future<void> _store(Lesson lesson) => _db
      .into(_db.storedLessons)
      .insertOnConflictUpdate(
        StoredLessonsCompanion.insert(id: lesson.id.value, contract: jsonEncode(lesson.toDto().toJson())),
      );

  static Lesson _lessonOf(StoredLesson row) {
    final json = jsonDecode(row.contract) as Map<String, Object?>;
    return LessonDto.fromJson(json).toDomain();
  }

  // 32 nasumične heksadecimalne cifre, dovoljno da se dva ključa nikad ne poklope.
  static String _newKey() {
    final random = Random.secure();
    return [for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16)].join();
  }
}
