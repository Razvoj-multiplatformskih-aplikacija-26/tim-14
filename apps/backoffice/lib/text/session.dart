import 'package:blocs/blocs.dart';

const wrongCredentialsText = 'Pogrešno korisničko ime ili lozinka.';

// Zašto je korisnik na ekranu za prijavu. Bloc javlja samo razlog, a tekst pravi aplikacija,
// jer mobilna za istog učenika kaže nešto drugo.
extension SignOutReasonText on SignOutReason {
  // null: nema šta da se objasni, korisnik se sam odjavio.
  String? get notice => switch (this) {
    SignOutReason.loggedOut => null,
    SignOutReason.expired => 'Prijava je istekla. Prijavi se ponovo.',
    SignOutReason.unreachable => 'Nema veze sa serverom.',
    SignOutReason.roleNotAllowed => 'Backoffice je za profesore i administratore. Učenici koriste mobilnu aplikaciju.',
  };
}

// Šta profesor treba da zna pre odjave. null: ništa, pa dijalog nije potreban.
String? logOutWarning(LessonQueueState state) {
  final waiting = state is LessonQueueLoaded ? state.snapshot.waiting.length : 0;
  final sentences = [
    if (waiting > 0)
      'Neposlate izmene: $waiting. Ostaju na ovom računaru i šalju se kad se ponovo prijaviš. '
          'Ne šalju se u ime drugog korisnika.',
    if (state.refreshFailed) 'Bez veze sa serverom niko ne može da se prijavi.',
  ];
  return sentences.isEmpty ? null : sentences.join(' ');
}
