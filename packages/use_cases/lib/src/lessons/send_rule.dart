import '../repository_exception.dart';

// Koliko često aplikacija šalje red i osvežava listu.
const syncEvery = Duration(seconds: 15);

// Pravilo ponavljanja: true znači da izmena ostaje u redu i šalje se ponovo.
bool sendAgain(RepositoryFailure failure) => switch (failure) {
  RepositoryFailure.unreachable => true,
  RepositoryFailure.serverError => true,
  RepositoryFailure.unavailable => true,
  // Čeka da se isti korisnik ponovo prijavi.
  RepositoryFailure.sessionExpired => true,
  RepositoryFailure.refused => false,
};
