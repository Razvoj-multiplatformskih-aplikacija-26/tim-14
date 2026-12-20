import 'package:blocs/blocs.dart';

import 'dates.dart';
import 'failures.dart';

// Linija pored dugmeta Osveži: koliko je stara lista na ekranu i zašto.
// `now` stiže spolja, da test može da pita i za „osveženo juče“.
String connectionText(LessonQueueState state, {required DateTime now}) {
  switch (state) {
    case LessonQueueInitial() || LessonQueueLoading():
      return 'Povezivanje…';
    case LessonQueueFailure():
      // Još ništa nije preuzeto, pa nema ni vremena poslednjeg osvežavanja.
      return state.failure.shortMessage;
    case LessonQueueLoaded():
      final time = formatTimeToday(state.snapshot.refreshedAt, now: now);
      final failure = state.refreshFailure;
      // Ne piše „Na mreži“: posle pokretanja bez mreže lista je tu odmah, a da servera nema saznamo tek kasnije.
      if (failure == null) return 'Osveženo $time';
      return '${failure.shortMessage} · poslednje osvežavanje $time';
  }
}
