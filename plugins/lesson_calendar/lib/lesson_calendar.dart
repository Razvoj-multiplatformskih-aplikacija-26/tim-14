import 'package:flutter/foundation.dart';

import 'src/calendar_api.g.dart';

export 'src/calendar_api.g.dart' show CalendarEvent;

// Nativni deo postoji samo za Android. Na svim drugim platformama odgovor je false, bez poziva kanala.
Future<bool> addToCalendar(CalendarEvent event) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  return CalendarApi().addEvent(event);
}
