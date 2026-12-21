@Tags(['db'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:api_contract/api_contract.dart';
import 'package:domain/domain.dart';
import 'package:http/http.dart' as http;
import 'package:postgres/postgres.dart' show Sql;
import 'package:relic/relic.dart' show IOAdapter, RelicServer;
import 'package:server/server.dart';
import 'package:test/test.dart';
import 'package:use_cases/use_cases.dart' show Clock;

import 'support/fixture.dart';
import 'support/mail.dart';
import 'support/test_database.dart';
import 'support/unused.dart';

/// A clock the test can move.
final class MovingClock implements Clock {
  MovingClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;
}

const milica = User(id: UserId('milica'), name: 'Milica Petrović', role: Role.professor);

/// Half an hour into slot s-1 of the fixture (2026-12-01 10:00, 60 min): held and no-show are allowed.
final duringS1 = DateTime.utc(2026, 12, 1, 10, 30);

/// The idempotency keys and the conflict rule over a real Postgres.
void main() {
  late Database database;

  setUpAll(() async => database = await createTestDatabase());
  setUp(() async {
    await truncateTables(database);
    await insertFixture(database);
  });
  tearDownAll(() => database.close());

  Future<int> count(String sql) => database.run((db) async => (await db.execute(sql)).single.single! as int);

  group('PostgresAnswers', () {
    final answer = (request: '/lessons/c-1/held\n{"note":"Procenti"}', status: 200, body: '{"id":"c-1"}');

    test('saves an answer and finds it by user and key', () async {
      final answers = PostgresAnswers(database, MovingClock(duringS1));

      await answers.save('milica', 'key-1', answer);

      expect(await answers.find('milica', 'key-1'), answer);
      expect(await answers.find('milica', 'key-2'), isNull);
    });

    test('another user with the same key does not see it', () async {
      final answers = PostgresAnswers(database, MovingClock(duringS1));

      await answers.save('milica', 'key-1', answer);

      expect(await answers.find('jovan', 'key-1'), isNull);
    });

    test('the same key saved twice keeps the first answer', () async {
      final answers = PostgresAnswers(database, MovingClock(duringS1));

      await answers.save('milica', 'key-1', answer);
      await answers.save('milica', 'key-1', (request: 'other', status: 409, body: '{}'));

      expect(await answers.find('milica', 'key-1'), answer);
    });

    test('an answer older than 7 days is deleted on the next save, a younger one stays', () async {
      final clock = MovingClock(duringS1);
      final answers = PostgresAnswers(database, clock);
      await answers.save('milica', 'old', answer);
      clock.current = duringS1.add(const Duration(days: 2));
      await answers.save('milica', 'young', answer);

      clock.current = duringS1.add(const Duration(days: 8));
      await answers.save('milica', 'new', answer);

      expect(await answers.find('milica', 'old'), isNull);
      expect(await answers.find('milica', 'young'), answer);
      expect(await count('SELECT count(*)::int FROM idempotency_keys'), 2);
    });
  });

  group('two computers at the same moment', () {
    late RelicServer server;
    late Uri base;
    final sessions = testSessions();

    setUp(() async {
      await insertLesson(database, 'c-1', status: 'confirmed', statusAt: DateTime.utc(2026, 11, 20));
      server = RelicServer(() => IOAdapter.bind(InternetAddress.loopbackIPv4, port: 0));
      await server.mountAndStart(
        buildHandler(
          corsOrigins: const [],
          lessons: PostgresLessons(database),
          professors: PostgresProfessors(database),
          verifications: PostgresVerifications(database),
          sessions: sessions,
          notifications: testNotifications(),
          answers: PostgresAnswers(database, MovingClock(duringS1)),
          clock: MovingClock(duringS1),
        ),
      );
      base = Uri.parse('http://localhost:${server.port}');
    });
    tearDown(() => server.close());

    Future<http.Response> post(String path, {required String key, Map<String, Object?>? body}) => http.post(
      base.replace(path: path),
      headers: {
        'Authorization': 'Bearer ${sessions.issue(milica)}',
        if (body != null) 'Content-Type': 'application/json',
        ApiHeaders.idempotencyKey: key,
      },
      body: body == null ? null : jsonEncode(body),
    );

    Future<(String, String?)> stored(String lesson) => database.run((db) async {
      final row = (await db.execute(
        Sql.named('SELECT status, note FROM lessons WHERE id = @id'),
        parameters: {'id': lesson},
      )).single;
      return (row[0]! as String, row[1] as String?);
    });

    test('held and held: both get 200, and the database has one outcome', () async {
      final responses = await Future.wait([
        post(ApiPaths.held('c-1'), key: 'computer-1', body: {'note': 'Procenti'}),
        post(ApiPaths.held('c-1'), key: 'computer-2', body: {'note': 'Procenti'}),
      ]);

      expect([for (final response in responses) response.statusCode], [200, 200]);
      expect(await stored('c-1'), ('held', 'Procenti'));
      expect(await count('SELECT count(*)::int FROM idempotency_keys'), 2);
    });

    test('held and no-show: the first to write wins, the other gets 409 with the reason', () async {
      final responses = await Future.wait([
        post(ApiPaths.held('c-1'), key: 'computer-1', body: {}),
        post(ApiPaths.noShow('c-1'), key: 'computer-2'),
      ]);

      final codes = [for (final response in responses) response.statusCode]..sort();
      expect(codes, [200, 409]);
      final refused = responses.firstWhere((response) => response.statusCode == 409);
      expect((jsonDecode(refused.body) as Map<String, Object?>)['code'], ErrorCodes.invalidTransition);
      final winner = responses.firstWhere((response) => response.statusCode == 200);
      expect((await stored('c-1')).$1, winner.request!.url.path.endsWith('held') ? 'held' : 'no_show');
    });
  });
}
