// Za izmenu iz reda važi vreme uređaja, ali nikad posle vremena servera.
// Bez recordedAt (zahtev kao u KT2) važi sat servera.
DateTime actionTime({required DateTime? recordedAt, required DateTime now}) {
  if (recordedAt == null) return now;
  if (recordedAt.isAfter(now)) return now;
  return recordedAt;
}
