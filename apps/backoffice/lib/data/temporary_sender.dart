import 'package:domain/domain.dart';
import 'package:use_cases/use_cases.dart';

// Privremeno, dok HttpLessonRepository ne dobije send. Tada se ovaj fajl briše.
// Ne šalje ključ ni vreme izmene, pa server još ne može da prepozna ponovljen zahtev.
final class TemporarySender implements LessonChangeSender {
  const TemporarySender(this._remote);

  final LessonRepository _remote;

  @override
  Future<Result<Lesson>> send(LessonId id, LessonStatus status, {required String key}) async {
    final lesson = await _remote.find(id);
    if (lesson == null) return const Failure(NotFound());
    // Server već ima baš to što šaljemo, na primer kad se prošli odgovor izgubio.
    if (sameIntent(lesson.status, status)) return Success(lesson);
    return _remote.save(lesson.copyWith(status: status), from: lesson.status);
  }
}
