import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'package:workmanager/workmanager.dart';

typedef StockRow = Map<String, dynamic>;
const vault = FlutterSecureStorage();
const base = String.fromEnvironment('SHELF_API');

class Failure implements Exception {
  final int code;
  final String message;
  Failure(this.code, this.message);
  @override
  String toString() => message;
}

Future<dynamic> request(String token, String path, [StockRow? body]) async {
  if (!base.startsWith('https://')) {
    throw Failure(400, 'Set SHELF_API to the HTTPS origin');
  }
  final headers = {
    'X-Shelf': '1',
    'X-Client': 'mobile',
    'Content-Type': 'application/json',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };
  final uri = Uri.parse('$base/api/v1/$path');
  final r =
      await (body == null
              ? http.get(uri, headers: headers)
              : http.post(uri, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 12));
  if (r.statusCode >= 400) {
    String title = 'Server returned ${r.statusCode}';
    try {
      title = jsonDecode(r.body)['title'] ?? title;
    } catch (_) {}
    throw Failure(r.statusCode, title);
  }
  return r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
}

StockRow command(StockRow batch, String reason, int delta) {
  if (reason == 'Verify'
      ? delta != 0
      : reason == 'Receipt'
      ? delta <= 0
      : reason == 'Correction'
      ? delta == 0
      : delta >= 0) {
    throw Failure(
      422,
      'Use positive receipts, negative removals or zero for verification.',
    );
  }
  if (batch['quantity'] + delta < 0) {
    throw Failure(422, 'Insufficient cached stock');
  }
  return {
    'batchId': batch['batchId'],
    'expectedVersion': batch['version'],
    'operationId': const Uuid().v4(),
    'delta': delta,
    'reason': reason,
  };
}

class Queue {
  final String scope;
  final String token;
  Queue(this.scope, this.token);
  String key(StockRow c) => 'op:$scope:${c["operationId"]}';
  Future<List<StockRow>> pending() async {
    final all = await vault.readAll();
    return all.entries
        .where((x) => x.key.startsWith('op:$scope:'))
        .map((x) => jsonDecode(x.value) as StockRow)
        .toList();
  }

  Future<void> add(StockRow c) async {
    if ((await pending()).any((r) => r['batchId'] == c['batchId'])) {
      throw Failure(
        409,
        'Sync or resolve the existing operation for this batch first',
      );
    }
    await vault.write(key: key(c), value: jsonEncode(c));
  }

  Future<void> discard(StockRow c) => vault.delete(key: key(c));
  Future<void> flush({Future<void> Function(StockRow)? send}) async {
    for (final c in await pending()) {
      if (c.containsKey('review')) continue;
      try {
        if (send == null) {
          await request(token, 'sync/stock-movements', c);
        } else {
          await send(c);
        }
        await discard(c);
      } on Failure catch (e) {
        if (![400, 404, 409, 422].contains(e.code)) rethrow;
        await vault.write(
          key: key(c),
          value: jsonEncode({...c, 'review': e.message}),
        );
      }
    }
  }
}

@pragma('vm:entry-point')
void dispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      final saved = await vault.read(key: 'session:$base');
      if (saved == null) return true;
      final s = jsonDecode(saved);
      await Queue(s['scope'], s['token']).flush();
      return true;
    } on Failure catch (e) {
      return e.code == 401 || e.code == 403;
    } catch (_) {
      return false;
    }
  });
}
