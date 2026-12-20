import 'package:test/test.dart';
import 'package:use_cases/use_cases.dart';

void main() {
  test('a change is sent again unless the server refused it', () {
    expect(sendAgain(RepositoryFailure.unreachable), isTrue);
    expect(sendAgain(RepositoryFailure.serverError), isTrue);
    expect(sendAgain(RepositoryFailure.unavailable), isTrue);
    expect(sendAgain(RepositoryFailure.sessionExpired), isTrue);
    expect(sendAgain(RepositoryFailure.refused), isFalse);
  });
}
