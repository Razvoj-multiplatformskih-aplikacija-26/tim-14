import 'package:drift/drift.dart';

part 'local_database.g.dart';

// Lokalna baza backoffice-a (SQLite). Svaka klasa ispod je jedna tabela, kao @Entity u Springu.
// Posle svake izmene tabela, iz foldera apps/backoffice: dart run build_runner build

// Ko je prijavljen na ovom računaru. Najviše jedan red.
class SignedInUsers extends Table {
  TextColumn get id => text()();

  // Ceo korisnik kao JSON, u obliku u kom ga šalje server.
  TextColumn get contract => text()();

  // Kada je lista časova poslednji put preuzeta. null: još nijednom.
  DateTimeColumn get refreshedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

// Poslednja lista časova sa servera, red po času.
class StoredLessons extends Table {
  TextColumn get id => text()();

  // Ceo čas kao JSON, u obliku u kom ga šalje server.
  TextColumn get contract => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

// Red izmena: šta je profesor uradio, a server još nije potvrdio.
class QueuedChanges extends Table {
  // Raste sam, pa je to i redosled slanja.
  IntColumn get id => integer().autoIncrement()();
  TextColumn get idempotencyKey => text()();
  TextColumn get userId => text()();
  TextColumn get lessonId => text()();

  // Novi status časa kao JSON, na primer „održan“ sa beleškom.
  TextColumn get status => text()();

  // null dok izmena čeka slanje. Ako je server odbije, ovde je razlog kao JSON.
  TextColumn get problem => text().nullable()();
}

@DriftDatabase(tables: [SignedInUsers, StoredLessons, QueuedChanges])
class LocalDatabase extends _$LocalDatabase {
  // executor kaže gde je baza: fajl na disku, ili memorija u testovima.
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  Future<String?> signedInId() async {
    final row = await select(signedInUsers).getSingleOrNull();
    return row?.id;
  }

  // Odjava i istek prijave. Red izmena namerno ostaje, da se neposlato ne izgubi.
  Future<void> clearSession() => transaction(() async {
    await delete(storedLessons).go();
    await delete(signedInUsers).go();
  });
}
