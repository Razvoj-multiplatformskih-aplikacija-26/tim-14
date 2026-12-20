import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:use_cases/use_cases.dart';

// Server u memoriji za testove rada bez mreže. Kao pravi: isti ključ daje isti odgovor, a važi izmena koja prva stigne.
// Fake: metode koje ovde nisu napisane bacaju grešku ako ih test pozove.
final class FakeServer extends Fake implements LessonRepository, LessonChangeSender {
  FakeServer(List<Lesson> lessons) : _lessons = {for (final lesson in lessons) lesson.id: lesson};

  final Map<LessonId, Lesson> _lessons;
  final _answers = <String, Result<Lesson>>{};

  // null: server radi. Inače svaki poziv baca ovu grešku.
  RepositoryFailure? failure;

  // Isto, ali samo za slanje izmena. Preuzimanje liste radi.
  RepositoryFailure? sendFailure;

  // Server uradi izmenu, ali se odgovor izgubi. Važi za jedno slanje.
  bool loseNextAnswer = false;

  // Desi se posle svakog primljenog slanja, na primer odjava.
  Future<void> Function()? afterSend;

  // Lista stiže tek kad se ovo završi.
  Future<void>? downloadWaitsFor;

  // Ključ svakog zahteva koji je stigao, i ponovljenog.
  final receivedKeys = <String>[];

  // Koliko puta je čas stvarno promenjen.
  int changesMade = 0;

  Lesson lessonWith(LessonId id) => _lessons[id]!;

  @override
  Future<List<Lesson>> lessonsOfProfessor(UserId professor) async {
    _throwIf(failure);
    await downloadWaitsFor;
    return _lessons.values.where((lesson) => lesson.professorId == professor).toList();
  }

  @override
  Future<Result<Lesson>> send(LessonId id, LessonStatus status, {required String key}) async {
    _throwIf(failure);
    _throwIf(sendFailure);
    receivedKeys.add(key);
    final answer = _answers[key] ??= _change(id, status);
    await afterSend?.call();
    if (loseNextAnswer) {
      loseNextAnswer = false;
      _throwIf(RepositoryFailure.unreachable);
    }
    return answer;
  }

  Result<Lesson> _change(LessonId id, LessonStatus status) {
    final lesson = lessonWith(id);
    if (sameIntent(lesson.status, status)) return Success(lesson);
    if (!lesson.status.canTransitionTo(status)) return Failure(InvalidTransition(from: lesson.status, to: status));
    changesMade++;
    final changed = lesson.copyWith(status: status);
    _lessons[id] = changed;
    return Success(changed);
  }

  void _throwIf(RepositoryFailure? failure) {
    if (failure != null) throw RepositoryException('Lažni server', failure: failure);
  }
}
