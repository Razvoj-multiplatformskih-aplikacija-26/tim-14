import 'dart:async';
import 'dart:io';

import 'package:relic/relic.dart' show IOAdapter, RelicServer;
import 'package:server/server.dart';
import 'package:use_cases/use_cases.dart' show SystemClock;

Future<void> main() async {
  final config = ServerConfig.fromEnvironment(serverEnvironment());
  final database = await Database.open(config.databaseUrl);
  final seed = await seedIfEmpty(database, demoPassword: config.demoPassword, now: DateTime.now());
  stdout.writeln(switch (seed) {
    SeedOutcome.seeded => 'Seed: demo data written',
    SeedOutcome.notEmpty => 'Seed: skipped, the database already has users',
    SeedOutcome.noDemoPassword => 'Seed: skipped, DEMO_PASSWORD is not set',
  });
  final resend = switch (config.resendApiKey) {
    final key? => ResendMailer(key, from: config.mailFrom),
    null => null,
  };
  stdout.writeln(resend == null ? 'Mail: log only (RESEND_API_KEY is not set)' : 'Mail: Resend → ${config.mailTo}');
  final server = RelicServer(() => IOAdapter.bind(InternetAddress(config.host), port: config.port));
  await server.mountAndStart(
    buildHandler(
      corsOrigins: config.corsOrigins,
      lessons: PostgresLessons(database),
      professors: PostgresProfessors(database),
      verifications: PostgresVerifications(database),
      sessions: SessionHandlers(
        accounts: PostgresAccountStore(database),
        secret: config.jwtSecret,
        ttl: config.sessionTtl,
        secureCookie: config.secureCookie,
      ),
      notifications: LessonNotifications(resend ?? LogMailer(stdout.writeln), inbox: config.mailTo ?? 'log'),
      answers: PostgresAnswers(database, const SystemClock()),
    ),
  );
  stdout.writeln('Server on http://${config.host}:${config.port}');
  await _stopSignal();
  // The server first, so requests still running can finish their queries. Then the connections.
  await server.close();
  await database.close();
  resend?.close();
  stdout.writeln('Server stopped');
}

/// Ctrl-C locally, SIGTERM from `docker compose stop`. In the container this process is PID 1, and Linux
/// gives PID 1 no default signal handlers, so without this the container ignores SIGTERM until Docker kills it.
Future<void> _stopSignal() async {
  final stop = Completer<void>();
  final subscriptions = [
    for (final signal in [ProcessSignal.sigint, if (!Platform.isWindows) ProcessSignal.sigterm])
      signal.watch().listen((_) => stop.isCompleted ? null : stop.complete()),
  ];
  await stop.future;
  for (final subscription in subscriptions) {
    await subscription.cancel();
  }
}
