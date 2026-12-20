import 'package:domain/domain.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  test('without a recorded time the server clock counts', () {
    expect(actionTime(recordedAt: null, now: now), now);
  });

  test('a change recorded earlier keeps its own time', () {
    final earlier = now.subtract(const Duration(hours: 5));
    expect(actionTime(recordedAt: earlier, now: now), earlier);
  });

  test('a device clock that runs ahead cannot write a time in the future', () {
    final ahead = now.add(const Duration(hours: 5));
    expect(actionTime(recordedAt: ahead, now: now), now);
  });
}
