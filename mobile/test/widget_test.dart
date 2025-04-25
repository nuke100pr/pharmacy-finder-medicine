import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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

  test(
    'Interrupted upload survives restart and a stale operation needs review',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final first = Queue('tenant1:user1', 'access');
      final c = command(batch, 'Damage', -1);
      await first.add(c);
      await expectLater(
        first.flush(send: (_) async => throw Failure(503, 'offline')),
        throwsA(isA<Failure>()),
      );
      final resumed = Queue('tenant1:user1', 'renewed');
      expect((await resumed.pending()).single['operationId'], c['operationId']);
      expect(await Queue('tenant2:user1', 'access').pending(), isEmpty);
      await expectLater(
        resumed.add(command(batch, 'Receipt', 1)),
        throwsA(isA<Failure>()),
      );
      await resumed.flush(send: (_) async => throw Failure(409, 'stale'));
      expect((await resumed.pending()).single['review'], 'stale');
      await resumed.flush(send: (_) async => fail('review must block upload'));
      await resumed.discard(c);
      final replacement = command(batch, 'Damage', -1);
      await resumed.add(replacement);
      await resumed.flush(
        send: (row) async {
          expect(row['operationId'], replacement['operationId']);
        },
      );
      expect(await resumed.pending(), isEmpty);
    },
  );
}
