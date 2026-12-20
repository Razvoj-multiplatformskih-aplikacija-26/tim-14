import 'package:domain/domain.dart';

// Odakle ekran „Časovi“ čita podatke. Na desktopu je iza porta lokalna baza, u pregledaču samo memorija.
abstract interface class LessonFeed {
  // Poslednje stanje, pa svaka sledeća promena. null: za ovog profesora još ništa nije učitano.
  Stream<LessonSnapshot?> watch(UserId professor);

  // Pošalje izmene iz reda, pa preuzme listu. Novi podaci stižu kroz watch. Baca RepositoryException.
  Future<void> refresh(UserId professor);

  // Profesor je pročitao da je izmena odbijena.
  Future<void> dismissRefusal(String key);
}

// Sve što ekran prikazuje u jednom trenutku.
final class LessonSnapshot {
  const LessonSnapshot(this.lessons, {required this.refreshedAt, this.waiting = const {}, this.refusals = const []});

  // Poređani po početku časa.
  final List<Lesson> lessons;
  final DateTime refreshedAt;

  // Časovi čija je izmena sačuvana na ovom računaru, a još nije na serveru.
  final Set<LessonId> waiting;
  final List<RefusedChange> refusals;
}

// Izmena koju je server odbio. Ostaje dok je profesor ne pročita, i posle gašenja aplikacije.
final class RefusedChange {
  const RefusedChange({required this.key, required this.lessonId, required this.intended, required this.reason});

  final String key;
  final LessonId lessonId;
  final LessonStatus intended;

  // null: razlog koji ova verzija aplikacije ne poznaje.
  final DomainError? reason;
}
