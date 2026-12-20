import 'package:domain/domain.dart';
import 'package:use_cases/use_cases.dart';

import 'dates.dart';
import 'domain_errors.dart';

// Cela poruka o izmeni koju je server odbio: šta, zašto, i šta je sad na ekranu.
// lesson je null kad tog časa više nema u listi. Tada se ne zna ni ime ni termin.
String refusalText(RefusedChange refusal, {required Lesson? lesson}) {
  final change = _changeName(refusal.intended);
  final which = lesson == null ? '' : ' (${lesson.studentName}, ${formatShortDateTime(lesson.start)})';
  final reason = refusal.reason?.message ?? 'Razlog nije poznat ovoj verziji aplikacije.';
  final note = _noteOf(refusal.intended);

  final text = 'Server nije prihvatio izmenu „$change“$which. $reason Prikazano je stanje sa servera.';
  // Beleška je postojala samo u odbijenoj izmeni. Ovde može da se pročita i prepiše pre nego što nestane.
  return note == null ? text : '$text Tvoja beleška: „${note.text}“';
}

String _changeName(LessonStatus intended) => switch (intended) {
  Held() => 'Održan',
  NoShow() => 'Neodržan',
  Rejected() => 'Odbijen',
  // U red idu samo tri izmene iznad.
  Pending() || Confirmed() || Cancelled() => 'Promena stanja',
};

LessonNote? _noteOf(LessonStatus intended) => intended is Held ? intended.note : null;
