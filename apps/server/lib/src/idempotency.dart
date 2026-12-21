import 'package:api_contract/api_contract.dart';
import 'package:postgres/postgres.dart' show Sql;
import 'package:relic/relic.dart';
import 'package:use_cases/use_cases.dart' show Clock;

import 'database.dart';
import 'http.dart';
import 'sessions.dart';

/// What the server answered to a request with an `Idempotency-Key`: the request it answered (path and body), and
/// the status and body of the answer.
typedef SavedAnswer = ({String request, int status, String body});

/// Where the answers are kept, per user and key.
abstract interface class AnswerStore {
  Future<SavedAnswer?> find(String user, String key);

  Future<void> save(String user, String key, SavedAnswer answer);
}

/// The same key and the same request get the saved answer, and [handler] does not run again.
Handler once(AnswerStore answers, Handler handler) => (Request request) async {
  final key = request.headers[ApiHeaders.idempotencyKey]?.firstOrNull;
  if (key == null) return handler(request);

  final user = currentUser(request).id.value;
  final body = await request.readAsString(maxLength: maxBodyBytes);
  final sent = '${request.url.path}\n$body';

  final saved = await answers.find(user, key);
  if (saved != null) {
    return saved.request == sent ? savedResponse(saved.status, saved.body) : problemResponse(keyReused);
  }

  // The body was read above, so the handler gets a request with a fresh one. No body stays no body: the
  // web backoffice sends no-show and rejection without one.
  final fresh = body.isEmpty ? Body.empty() : Body.fromString(body, mimeType: request.mimeType);
  final result = await handler(request.copyWith(body: fresh));
  if (result is! Response) return result;
  final text = await result.readAsString();
  if (result.statusCode < 500) await answers.save(user, key, (request: sent, status: result.statusCode, body: text));
  return result.copyWith(body: Body.fromString(text, mimeType: result.mimeType));
};

const keyReused = ProblemDto(
  status: 422,
  code: ErrorCodes.idempotencyKeyReused,
  title: 'Idempotency-Key was used for another request',
);

/// After this, a repeated change is still safe: the lesson already has its outcome, so the same intent is a
/// success without a second write.
const keepAnswersFor = Duration(days: 7);

final class PostgresAnswers implements AnswerStore {
  PostgresAnswers(this._database, this._clock);

  final Database _database;
  final Clock _clock;

  @override
  Future<SavedAnswer?> find(String user, String key) => _database.run((db) async {
    final rows = await db.execute(
      Sql.named('SELECT request, status, body FROM idempotency_keys WHERE user_id = @user AND key = @key'),
      parameters: {'user': user, 'key': key},
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (request: row[0]! as String, status: row[1]! as int, body: row[2]! as String);
  });

  @override
  Future<void> save(String user, String key, SavedAnswer answer) => _database.run((db) async {
    final now = _clock.now();
    await db.execute(
      Sql.named('DELETE FROM idempotency_keys WHERE created_at < @before:timestamptz'),
      parameters: {'before': now.subtract(keepAnswersFor)},
    );
    await db.execute(
      Sql.named('''
        INSERT INTO idempotency_keys (user_id, key, request, status, body, created_at)
        VALUES (@user, @key, @request, @status, @body, @now:timestamptz)
        ON CONFLICT DO NOTHING'''),
      parameters: {
        'user': user,
        'key': key,
        'request': answer.request,
        'status': answer.status,
        'body': answer.body,
        'now': now,
      },
    );
  });
}
