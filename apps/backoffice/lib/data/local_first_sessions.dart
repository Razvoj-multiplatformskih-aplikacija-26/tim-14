import 'dart:convert';

import 'package:api_contract/api_contract.dart';
import 'package:api_mapping/api_mapping.dart';
import 'package:domain/domain.dart';
import 'package:use_cases/use_cases.dart';

import 'local/local_database.dart';

// Pamti ko je poslednji bio prijavljen, pa se aplikacija otvara i bez mreže.
// Omotač oko pravog repozitorijuma: prvo pita server, pa rezultat upiše u lokalnu bazu.
final class LocalFirstSessions implements SessionRepository {
  LocalFirstSessions(this._db, this._remote);

  final LocalDatabase _db;
  final SessionRepository _remote;

  // Nova prijava uvek traži mrežu, jer samo server proverava lozinku.
  @override
  Future<User?> logIn({required String login, required String password}) async {
    final user = await _remote.logIn(login: login, password: password);
    if (user != null) await _remember(user);
    return user;
  }

  // Na pokretanju aplikacije: ko je prijavljen.
  @override
  Future<User?> current() async {
    final User? user;
    try {
      user = await _remote.current();
    } on RepositoryException {
      // Server ne odgovara: ostaje onaj ko je poslednji bio prijavljen. Ako nema nikog, greška ide dalje.
      final lastUser = await _lastUser();
      if (lastUser == null) rethrow;
      return lastUser;
    }

    if (user == null) {
      await _db.clearSession();
    } else {
      await _remember(user);
    }
    return user;
  }

  // finally: časovi se brišu sa računara i kad server ne odgovori.
  @override
  Future<void> logOut() async {
    try {
      await _remote.logOut();
    } finally {
      await _db.clearSession();
    }
  }

  // Prijava je istekla: prvo se obrišu časovi, pa tek onda aplikacija sazna i pokaže prijavu.
  @override
  Stream<void> get expirations => _remote.expirations.asyncMap((_) => _db.clearSession());

  // Isti korisnik zadržava svoje časove. Ako je došao neko drugi, časovi prethodnog se brišu.
  Future<void> _remember(User user) async {
    if (await _db.signedInId() == user.id.value) return;
    await _db.clearSession();
    await _db
        .into(_db.signedInUsers)
        .insert(SignedInUsersCompanion.insert(id: user.id.value, contract: jsonEncode(user.toDto().toJson())));
  }

  Future<User?> _lastUser() async {
    final row = await _db.select(_db.signedInUsers).getSingleOrNull();
    if (row == null) return null;
    final json = jsonDecode(row.contract) as Map<String, Object?>;
    return UserDto.fromJson(json).toDomain();
  }
}
