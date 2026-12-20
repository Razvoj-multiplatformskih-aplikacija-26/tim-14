// Projekat nema intl, pa su kratki nazivi dana i meseci napisani ovde. DateTime.weekday ide od 1 (ponedeljak).
const _weekdays = ['pon', 'uto', 'sre', 'čet', 'pet', 'sub', 'ned'];
const _months = ['jan', 'feb', 'mar', 'apr', 'maj', 'jun', 'jul', 'avg', 'sep', 'okt', 'nov', 'dec'];

// „čet 5. nov u 17:00“. Domen čuva vreme u UTC-u, pa se pre ispisa prebacuje u lokalno.
String formatDateTime(DateTime at) {
  final local = at.toLocal();
  return '${_weekdays[local.weekday - 1]} ${local.day}. ${_months[local.month - 1]} u ${_time(local)}';
}

// „5. nov 17:00“, za kolone tabele gde nema mesta za dan u nedelji.
String formatShortDateTime(DateTime at) {
  final local = at.toLocal();
  return '${local.day}. ${_months[local.month - 1]} ${_time(local)}';
}

// „14:05“ ako je bilo danas, inače i datum: „19. dec 14:05“.
String formatTimeToday(DateTime at, {required DateTime now}) {
  final local = at.toLocal();
  final today = now.toLocal();
  final isToday = local.year == today.year && local.month == today.month && local.day == today.day;
  return isToday ? _time(local) : formatShortDateTime(at);
}

// „2014 – 2019“ za obrazovanje i iskustvo. Bez godine kraja profesor je i dalje tamo.
String formatYears(int fromYear, int? toYear) => '$fromYear – ${toYear ?? 'danas'}';

String _time(DateTime local) => '${local.hour}:${local.minute.toString().padLeft(2, '0')}';
