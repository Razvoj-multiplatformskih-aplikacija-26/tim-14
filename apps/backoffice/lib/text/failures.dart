import 'package:blocs/blocs.dart';
import 'package:use_cases/use_cases.dart';

import 'domain_errors.dart';

// Srpski tekst za svaku vrstu greške veze. Repozitorijum javlja samo vrstu, a tekst pravi aplikacija.
// Switch nema default granu, pa nova vrsta ne prolazi kompajler dok ne dobije tekst ovde.
extension RepositoryFailureText on RepositoryFailure {
  String get message => switch (this) {
    RepositoryFailure.unavailable => 'Podaci trenutno nisu dostupni. Pokušaj ponovo.',
    RepositoryFailure.unreachable => 'Nema veze sa serverom. Proveri da li server radi.',
    RepositoryFailure.serverError => 'Greška na serveru. Pokušaj ponovo za koji minut.',
    RepositoryFailure.refused => 'Server je odbio zahtev.',
    RepositoryFailure.sessionExpired => 'Prijava je istekla. Prijavi se ponovo.',
  };

  // Samo šta se desilo, bez saveta, za liniju pored dugmeta Osveži.
  String get shortMessage => switch (this) {
    RepositoryFailure.unavailable => 'Podaci trenutno nisu dostupni',
    RepositoryFailure.unreachable => 'Nema veze sa serverom',
    RepositoryFailure.serverError => 'Greška na serveru',
    RepositoryFailure.refused => 'Server je odbio zahtev',
    RepositoryFailure.sessionExpired => 'Prijava je istekla',
  };
}

// Tekst za SnackBar posle akcije: ili pravilo koje nije prošlo, ili greška veze.
extension ActionNoticeText on ActionNotice {
  String get message => switch (this) {
    final ActionRejected rejected => rejected.error.message,
    // „Održan“ se i bez veze sačuva na računaru. Ovo se nije sačuvalo nigde, i to je ovde najvažnije.
    ActionFailed(failure: RepositoryFailure.unreachable) => 'Nema veze sa serverom. Izmena nije sačuvana.',
    final ActionFailed failed => failed.failure.message,
  };
}
