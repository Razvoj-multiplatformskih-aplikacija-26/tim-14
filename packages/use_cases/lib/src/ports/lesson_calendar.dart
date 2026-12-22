import 'package:domain/domain.dart';

// Mogućnost uređaja: upis časa u kalendar telefona. Ekran zna samo za ovaj port, a plugin je adapter.
abstract interface class LessonCalendar {
  // true: otvoren je kalendar sa popunjenim časom. false: uređaj nema tu mogućnost.
  Future<bool> add(Lesson lesson);
}
