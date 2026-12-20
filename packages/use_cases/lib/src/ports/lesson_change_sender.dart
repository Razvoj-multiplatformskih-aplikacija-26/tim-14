import 'package:domain/domain.dart';

// Šalje jednu izmenu iz reda. Vreme izmene je u samom statusu (Held.at, NoShow.at, Rejected.at).
abstract interface class LessonChangeSender {
  // key je isti pri svakom pokušaju, pa server prepozna ponovljen zahtev.
  // Failure: server je odbio izmenu. RepositoryException: nema odgovora.
  Future<Result<Lesson>> send(LessonId id, LessonStatus status, {required String key});
}
