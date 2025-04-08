import 'package:flutter_test/flutter_test.dart';
import 'package:shelfcheck/sync.dart';

void main() {
  final batch = {'batchId': 1, 'version': 'AAAAAAAAAAE=', 'quantity': 3};
  test('Preserve observed version and unique command identity', () {
    final a = command(batch, 'Usage', -2);
    expect(a['expectedVersion'], batch['version']);
    expect(a['operationId'], isNot(command(batch, 'Usage', -2)['operationId']));
    expect(a.containsKey('quantity'), isFalse);
  });
  test('Reject impossible offline changes', () {
    expect(() => command(batch, 'Usage', -4), throwsA(isA<Failure>()));
    expect(() => command(batch, 'Receipt', -1), throwsA(isA<Failure>()));
    expect(() => command(batch, 'Verify', 1), throwsA(isA<Failure>()));
    expect(command(batch, 'Verify', 0)['delta'], 0);
  });
}
