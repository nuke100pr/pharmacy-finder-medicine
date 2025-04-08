import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:workmanager/workmanager.dart';
import 'sync.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    await Workmanager().initialize(dispatcher);
    await Workmanager().registerPeriodicTask(
      'shelf-queue',
      'sync',
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }
  runApp(
    MaterialApp(
      theme: ThemeData(
        colorSchemeSeed: const Color(0xff006557),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: const StockApp(),
    ),
  );
}

class StockApp extends StatefulWidget {
  const StockApp({super.key});
  @override
  State<StockApp> createState() => _StockState();
}

class _StockState extends State<StockApp> with WidgetsBindingObserver {
  final login = TextEditingController(),
      password = TextEditingController(),
      search = TextEditingController();
  String token = '', scope = '', message = 'Sign in with a staff account';
  bool busy = false;
  List batches = [], items = [], alerts = [], pending = [];
  Timer? timer;
  Queue get queue => Queue(scope, token);
  String get sessionKey => 'session:$base';
  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    run(restore);
    timer = Timer.periodic(const Duration(seconds: 40), (_) => sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    for (final c in [login, password, search]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) sync();
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    busy = true;
    refresh();
    try {
      await action();
    } on Failure catch (e) {
      message = e.message;
      if (e.code == 401 || e.code == 403) {
        await clearSession();
        message = 'Access expired. Sign in to recover pending changes.';
      }
    } catch (_) {
      message =
          'Connection unavailable. Showing saved counts. Queued changes are retained.';
    } finally {
      busy = false;
      refresh();
    }
  }

  Future<void> restore() async {
    final value = await vault.read(key: sessionKey);
    if (value == null) return;
    final saved = jsonDecode(value);
    if (saved['until'] < DateTime.now().millisecondsSinceEpoch) {
      await clearSession();
      return;
    }
    token = saved['token'];
    scope = saved['scope'];
    final cached = await vault.read(key: 'cache:$scope');
    if (cached != null) {
      final data = jsonDecode(cached);
      batches = data['batches'];
      items = data['items'];
      alerts = data['alerts'];
    }
    pending = await queue.pending();
    refresh();
    await upload();
  }

  Future<void> authenticate() async {
    final auth = await request('', 'auth/login', {
      'login': login.text.trim(),
      'password': password.text,
    });
    password.clear();
    final me = await request(auth['token'], 'auth/me');
    final members = (me['memberships'] as List)
        .where((x) => !['Rejected', 'Suspended'].contains(x['verification']))
        .toList();
    if (members.isEmpty) {
      throw Failure(422, 'Ask the owner to add this login to their team.');
    }
    if (!mounted) return;
    final tenant = members.length == 1
        ? members.first['tenantId']
        : await showDialog<int>(
            context: context,
            builder: (c) => SimpleDialog(
              title: const Text('Select business'),
              children: [
                for (final m in members)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, m['tenantId']),
                    child: Text(m['businessName']),
                  ),
              ],
            ),
          );
    if (tenant == null) return;
    await request(auth['token'], 'auth/switch/$tenant', {});
    final key = '$base:${me['user']['id']}:$tenant';
    await vault.write(
      key: sessionKey,
      value: jsonEncode({
        'token': auth['token'],
        'scope': key,
        'until': DateTime.now()
            .add(const Duration(hours: 12))
            .millisecondsSinceEpoch,
      }),
    );
    await restore();
  }

  Future<void> clearSession() async {
    await vault.delete(key: sessionKey);
    if (scope.isNotEmpty) await vault.delete(key: 'cache:$scope');
    token = '';
    scope = '';
    batches = [];
    items = [];
    alerts = [];
    pending = [];
    search.clear();
  }

  void sync() {
    if (token.isNotEmpty) run(upload);
  }

  Future<void> upload() async {
    await queue.flush();
    pending = await queue.pending();
    final data = await Future.wait(
      [
        'inventory/batches',
        'inventory',
        'inventory/low-stock',
      ].map((p) => request(token, p)),
    );
    batches = data[0];
    items = data[1];
    alerts = data[2];
    await vault.write(
      key: 'cache:$scope',
      value: jsonEncode({'batches': batches, 'items': items, 'alerts': alerts}),
    );
    message =
        'Synced · ${batches.length} batches · ${alerts.length} low or empty';
  }

  Future<void> scan() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const Scanner()),
    );
    if (code == null) return;
    search.text = code;
    if (!batches.any((b) => b['barcode'] == code)) {
      message = 'No cached batch for this code. Search by name or add a batch.';
    }
    refresh();
  }

  Future<void> newBatch() async {
    int? medicine;
    DateTime? expiry;
    String lot = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('New batch · online'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<int>(
                  isExpanded: true,
                  value: medicine,
                  hint: const Text('Medicine'),
                  items: [
                    for (final m in items)
                      DropdownMenuItem<int>(
                        value: m['medicineId'],
                        child: Text('${m['productName']} #${m['medicineId']}'),
                      ),
                  ],
                  onChanged: (v) => update(() => medicine = v),
                ),
                TextField(
                  decoration: const InputDecoration(labelText: 'Batch code'),
                  onChanged: (v) => lot = v,
                ),
                TextButton(
                  onPressed: () async {
                    final v = await showDatePicker(
                      context: c,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                    );
                    if (v != null && c.mounted) update(() => expiry = v);
                  },
                  child: Text(
                    expiry?.toIso8601String().substring(0, 10) ??
                        'Select expiry',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (medicine == null || expiry == null || lot.trim().isEmpty) {
      throw Failure(422, 'Complete all batch fields.');
    }
    await request(token, 'inventory/batches', {
      'medicineId': medicine,
      'expiresOn': expiry!.toIso8601String().substring(0, 10),
      'batchCode': lot,
    });
    search.clear();
    await upload();
  }

  Future<void> adjust(StockRow b) async {
    String reason = 'Receipt';
    int? delta;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text('${b['productName']} · ${b['batchCode']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Last count: ${b['quantity']} packs'),
                DropdownButton<String>(
                  value: reason,
                  items: [
                    for (final x in [
                      'Receipt',
                      'Usage',
                      'Damage',
                      'Disposal',
                      'Correction',
                      'Verify',
                    ])
                      DropdownMenuItem(value: x, child: Text(x)),
                  ],
                  onChanged: (v) => update(() => reason = v!),
                ),
                if (reason == 'Verify')
                  const Text(
                    'Confirm the displayed count after a physical check.',
                  )
                else
                  TextField(
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Signed change, e.g. -2',
                    ),
                    onChanged: (v) => delta = int.tryParse(v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save change'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (reason == 'Verify') delta = 0;
    if (delta == null) throw Failure(422, 'Use a whole number');
    await queue.add(command(b, reason, delta!));
    pending = await queue.pending();
    refresh();
    await upload();
  }

  Widget gap() => const SizedBox(height: 14);
  @override
  Widget build(BuildContext context) {
    final q = search.text.trim().toLowerCase();
    return Scaffold(
      appBar: AppBar(
        title: const Text('ShelfCheck'),
        actions: [
          if (token.isNotEmpty) ...[
            IconButton(
              tooltip: 'Synchronise',
              onPressed: busy ? null : sync,
              icon: const Icon(Icons.sync),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: busy
                  ? null
                  : () => run(() async {
                      try {
                        await request(token, 'auth/logout', {});
                      } finally {
                        await clearSession();
                        message = 'Signed out';
                      }
                    }),
              icon: const Icon(Icons.logout),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            if (busy) const LinearProgressIndicator(),
            Text(message),
            gap(),
            if (token.isEmpty) ...[
              TextField(
                controller: login,
                decoration: const InputDecoration(labelText: 'Login'),
              ),
              gap(),
              TextField(
                controller: password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              gap(),
              FilledButton(
                onPressed: busy ? null : () => run(authenticate),
                child: const Text('Sign in'),
              ),
            ] else ...[
              TextField(
                controller: search,
                onChanged: (_) => refresh(),
                decoration: InputDecoration(
                  labelText: 'Product, barcode or lot',
                  suffixIcon: IconButton(
                    onPressed: scan,
                    icon: const Icon(Icons.qr_code_scanner),
                  ),
                ),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => run(newBatch),
                child: const Text('Add batch'),
              ),
              for (final p in pending)
                Card(
                  child: ListTile(
                    title: Text(
                      "Batch #${p['batchId']} · ${p['reason']} ${p['delta']}",
                    ),
                    subtitle: Text(p['review'] ?? 'Queued · awaiting server'),
                    trailing: p['review'] == null
                        ? null
                        : TextButton(
                            onPressed: busy
                                ? null
                                : () => run(() async {
                                    await queue.discard(p);
                                    pending = await queue.pending();
                                    message =
                                        'Discarded. Recount and enter a new adjustment.';
                                    await upload();
                                  }),
                            child: const Text('Discard'),
                          ),
                  ),
                ),
              if (alerts.isNotEmpty)
                ExpansionTile(
                  title: const Text('Low stock'),
                  children: [
                    for (final a in alerts)
                      ListTile(
                        title: Text(a['productName']),
                        trailing: Text("${a['eligible']} packs"),
                      ),
                  ],
                ),
              for (final b in batches.where(
                (x) => [
                  x['productName'],
                  x['barcode'],
                  x['batchCode'],
                ].join(' ').toLowerCase().contains(q),
              ))
                Card(
                  child: ListTile(
                    onTap: busy ? null : () => run(() => adjust(b)),
                    title: Text("${b['productName']} · ${b['strength']}"),
                    subtitle: Text(
                      "#${b['batchId']} · ${b['batchCode']} · ${b['packSize']}\n${b['expiryState']} · ${b['expiresOn'].substring(0, 10)}",
                    ),
                    trailing: Text("${b['quantity']} packs"),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class Scanner extends StatefulWidget {
  const Scanner({super.key});
  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  bool done = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan pack')),
    body: MobileScanner(
      onDetect: (capture) {
        final value = capture.barcodes.firstOrNull?.rawValue;
        if (!done && value != null) {
          done = true;
          Navigator.pop(context, value);
        }
      },
    ),
  );
}
