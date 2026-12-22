import 'dart:io';

import 'package:api_client/api_client.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:use_cases/use_cases.dart';

import 'data/local/local_database.dart';
import 'data/local_first_lessons.dart';
import 'data/local_first_sessions.dart';
import 'data/secure_token_store.dart';
import 'dependencies.dart';

// Drugi „računar“ na istoj mašini (CASOVI_RACUNAR=kuca) dobija svoju bazu i svoj token.
final _computer = Platform.environment['CASOVI_RACUNAR'] ?? 'glavni';

// Desktop: ekran „Časovi“ i prijava rade iz lokalne baze, a ostalo ide pravo na server.
BackofficeDependencies serverDependencies(Uri baseUri) {
  final api = ApiClient(baseUri: baseUri, tokens: SecureTokenStore('session-token-$_computer'));
  final database = LocalDatabase(
    driftDatabase(
      name: 'casovi-$_computer',
      native: const DriftNativeOptions(databaseDirectory: getApplicationSupportDirectory),
    ),
  );
  final remote = HttpLessonRepository(api);
  // remote dvaput: odatle se čita lista, i kroz njega red šalje izmene, sa ključem i vremenom izmene.
  final lessons = LocalFirstLessons(database, remote, remote, const SystemClock());
  return BackofficeDependencies(
    // Isti objekat na oba mesta: dugme upiše u bazu, a ekran to odmah pročita iz nje.
    lessons: lessons,
    feed: lessons,
    verifications: HttpVerificationRepository(api),
    sessions: LocalFirstSessions(database, HttpSessionRepository(api)),
  );
}
