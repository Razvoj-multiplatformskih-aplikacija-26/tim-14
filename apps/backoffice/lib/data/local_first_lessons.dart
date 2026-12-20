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
final class LocalFirstLessons implements LessonRepository, LessonFeed {
  LocalFirstLessons(this._db, this._remote, this._sender, this._clock);

  final LocalDatabase _db;

  // Server: preuzimanje liste i ono što bez mreže ne može.
  final LessonRepository _remote;

  // Server: slanje jedne izmene iz reda.
  final LessonChangeSender _sender;
  final Clock _clock;

  // Osvežavanje koje upravo traje. null: nijedno.
  Future<void>? _running;

  // ----- Čitanje: samo iz lokalne baze -----

  // Trenutno stanje, pa novo posle svake promene u bazi. null: lista na ovom računaru još nije preuzeta.
  @override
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

    final refusedChanges = await _refusedOf(professor);
    final refusals = [for (final change in refusedChanges) _refusalOf(change)];

    return LessonSnapshot(lessons, refreshedAt: refreshedAt, waiting: waiting, refusals: refusals);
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

  // ----- Osvežavanje: prvo pošalji red, pa preuzmi listu -----

  // Ako osvežavanje već traje, čekamo njega umesto da pokrenemo drugo.
  @override
  Future<void> refresh(UserId professor) =>
      _running ??= _sendAndDownload(professor).whenComplete(() => _running = null);

  // Slanje ide prvo, pa preuzeta lista već sadrži naše izmene.
  Future<void> _sendAndDownload(UserId professor) async {
    await _sendWaiting(professor);
    await _download(professor);
  }

  Future<void> _sendWaiting(UserId professor) async {
    for (final change in await _waitingOf(professor)) {
      // U međuvremenu se odjavio ili se prijavio neko drugi: tuđa izmena se ne šalje.
      if (await _db.signedInId() != professor.value) return;

      try {
        final result = await _sender.send(LessonId(change.lessonId), _statusOf(change), key: change.idempotencyKey);
        final error = result.errorOrNull;
        if (error == null) {
          await _removeFromQueue(change.idempotencyKey);
        } else {
          await _markRefused(change, error.toProblem());
        }
      } on RepositoryException catch (error) {
        // Nema odgovora: izmena ostaje u redu do sledećeg osvežavanja.
        if (sendAgain(error.failure)) return;
        await _markRefused(change, ProblemDto(status: 400, code: ErrorCodes.badRequest, title: error.message));
      }
    }
  }

  // Bez mreže lessonsOfProfessor baci RepositoryException, pa u bazi ostaje poslednja lista.
  Future<void> _download(UserId professor) async {
    final lessons = await _remote.lessonsOfProfessor(professor);

    await _db.transaction(() async {
      // Odgovor je stigao posle odjave: ništa se ne upisuje.
      if (await _db.signedInId() != professor.value) return;

      // Server za izmenu koja čeka još ne zna, pa bi njegova verzija časa poništila ono što je na ekranu.
      final waitingChanges = await _waitingOf(professor);
      final keep = {for (final change in waitingChanges) change.lessonId};

      await (_db.delete(_db.storedLessons)..where((row) => row.id.isNotIn(keep))).go();
      for (final lesson in lessons) {
        if (!keep.contains(lesson.id.value)) await _store(lesson);
      }
      await _db.update(_db.signedInUsers).write(SignedInUsersCompanion(refreshedAt: Value(_clock.now())));
    });
  }

  // Profesor je pročitao zašto je izmena odbijena.
  @override
  Future<void> dismissRefusal(String key) => _removeFromQueue(key);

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

  // Izmene koje je server odbio, a profesor to još nije potvrdio.
  Future<List<QueuedChange>> _refusedOf(UserId professor) =>
      (_db.select(_db.queuedChanges)
            ..where((row) => row.userId.equals(professor.value) & row.problem.isNotNull())
            ..orderBy([(row) => OrderingTerm.asc(row.id)]))
          .get();

  Future<void> _removeFromQueue(String key) =>
      (_db.delete(_db.queuedChanges)..where((row) => row.idempotencyKey.equals(key))).go();

  // Od sada ima razlog, pa je _waitingOf više ne vraća i ne šalje se ponovo.
  Future<void> _markRefused(QueuedChange change, ProblemDto problem) =>
      (_db.update(_db.queuedChanges)..where((row) => row.id.equals(change.id))).write(
        QueuedChangesCompanion(problem: Value(jsonEncode(problem.toJson()))),
      );

  // Upiše čas, ili zameni onaj sa istim id-jem.
  Future<void> _store(Lesson lesson) => _db
      .into(_db.storedLessons)
      .insertOnConflictUpdate(
        StoredLessonsCompanion.insert(id: lesson.id.value, contract: jsonEncode(lesson.toDto().toJson())),
      );

  static Lesson _lessonOf(StoredLesson row) => LessonDto.fromJson(_json(row.contract)).toDomain();

  static LessonStatus _statusOf(QueuedChange change) => LessonStatusDto.fromJson(_json(change.status)).toDomain();

  static RefusedChange _refusalOf(QueuedChange change) => RefusedChange(
    key: change.idempotencyKey,
    lessonId: LessonId(change.lessonId),
    intended: _statusOf(change),
    reason: ProblemDto.fromJson(_json(change.problem!)).toDomainError(),
  );

  static Map<String, Object?> _json(String text) => jsonDecode(text) as Map<String, Object?>;

  // 32 nasumične heksadecimalne cifre, dovoljno da se dva ključa nikad ne poklope.
  static String _newKey() {
    final random = Random.secure();
    return [for (var i = 0; i < 32; i++) random.nextInt(16).toRadixString(16)].join();
  }
}
