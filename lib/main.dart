import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'store.dart';

void main() => runApp(const Becoming());

class Becoming extends StatefulWidget {
  const Becoming({super.key});
  @override
  State<Becoming> createState() => _Becoming();
}

final nav = GlobalKey<NavigatorState>();
final messenger = GlobalKey<ScaffoldMessengerState>();
void tell(String msg) =>
    messenger.currentState?.showSnackBar(SnackBar(content: Text(msg)));
String date(String iso) => iso.substring(0, 10);
Future<String> encode(RowData data, String key) =>
    Isolate.run(() => pack(data, key));
Future<RowData> decode(String data, String key) =>
    Isolate.run(() => unpack(data, key));

class _Becoming extends State<Becoming> {
  RowData d = fresh();
  String password = '';
  final Set<String> selectedMetrics = {body.first};
  String selectedRange = 'All time';
  DateTimeRange? customRange;
  int tab = 0;
  bool busy = false,
      locked = true,
      fakeLockEnabled = false,
      initialized = false,
      initializationFailed = false;
  bool fakeGameActive = false;
  int fakeGameScore = 0;
  late File file;
  BuildContext get ui => nav.currentContext!;
  List<RowData> get rows => (d['rows'] as List).cast<RowData>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      initialize();
    });
  }

  Future<void> run(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } catch (_) {
      tell('Could not complete. Check the file, password and storage.');
    } finally {
      setState(() => busy = false);
    }
  }

  Future<String?> prompt(String title, {bool confirm = false}) async {
    String first = '', second = '';
    return showDialog<String>(
      context: ui,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (confirm)
                  const Text(
                    'Use 12 or more characters. Lost passwords cannot be recovered.',
                  ),
                TextField(
                  obscureText: true,
                  autofocus: true,
                  onChanged: (s) => refresh(() => first = s),
                ),
                if (confirm)
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Repeat password',
                    ),
                    obscureText: true,
                    onChanged: (s) => refresh(() => second = s),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed:
                  first.isEmpty ||
                      confirm && (first.length < 12 || first != second)
                  ? null
                  : () => Navigator.pop(c, first),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> ask(String title, String detail) async =>
      await showDialog<bool>(
        context: ui,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> initialize() async {
    if (busy || !mounted) return;
    setState(() => busy = true);
    try {
      file = File('${(await getApplicationSupportDirectory()).path}/vault');
      final preferences = await SharedPreferences.getInstance();
      fakeLockEnabled = preferences.getBool('fakeLockScreen') ?? false;
      if (!fakeLockEnabled) await loadVault();
      initialized = true;
      initializationFailed = false;
    } catch (_) {
      initializationFailed = true;
      tell('Could not complete. Check the file, password and storage.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> loadVault() async {
    file = File('${(await getApplicationSupportDirectory()).path}/vault');
    if (await file.exists()) {
      final raw = await file.readAsString();
      final p = raw.startsWith('P1.') ? await prompt('Unlock Becoming') : '';
      if (p == null) return;
      d = await decode(raw, p);
      password = p;
    }
    locked = false;
    fakeGameActive = false;
  }

  Future<void> open() => run(loadVault);
  Future<void> setFakeLock(bool enabled) => run(() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool('fakeLockScreen', enabled)) {
      throw StateError('Could not save fake lock screen preference.');
    }
    fakeLockEnabled = enabled;
    if (enabled) {
      password = '';
      d = fresh();
      locked = true;
      fakeGameActive = false;
      tab = 0;
      imageCache.clear();
    }
  });
  Future<void> save(RowData next, [String? replacement]) async {
    final key = replacement ?? password;
    final tmp = File('${file.path}.new');
    await tmp.writeAsString(await encode(next, key), flush: true);
    await tmp.rename(file.path);
    d = next;
    password = key;
  }

  Future<void> backup(bool secure) => run(() async {
    final key = secure ? await prompt('Backup password', confirm: true) : '';
    if (key == null ||
        !secure &&
            !await ask(
              'Export unencrypted?',
              'Anyone with the file can read your history and photos. Select local storage.',
            ))
      return;
    final raw = await encode(d, key);
    await decode(raw, key);
    final result = await FilePicker.platform.saveFile(
      fileName: 'Becoming-${DateTime.now().millisecondsSinceEpoch}.becoming',
      bytes: utf8.encode(raw),
    );
    if (result != null) tell('Exported ${rows.length} entries.');
  });
  Future<void> restore() => run(() async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    await FilePicker.platform.clearTemporaryFiles();
    if (picked == null) return;
    final raw = utf8.decode(picked.files.single.bytes!);
    final key = raw.startsWith('P1.') ? await prompt('Backup password') : '';
    if (key == null) return;
    final next = await decode(raw, key);
    if (await ask(
      'Replace entire history?',
      'Restore ${next["rows"].length} entries and settings. Current entries will be replaced. Device encryption stays ${password.isEmpty ? "off" : "on"}.',
    ))
      await save(next);
  });
  Future<void> edit(String kind, [RowData? old]) => run(() async {
    final entry = await nav.currentState!.push<RowData>(
      MaterialPageRoute(builder: (_) => Editor(kind, d, old)),
    );
    if (entry == null) return;
    final updated = [...rows]..remove(old);
    if (entry.isNotEmpty) updated.add(entry);
    updated.sort((a, b) => b['date'].compareTo(a['date']));
    await save({...d, 'rows': updated});
  });
  Widget heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
    ),
  );
  Widget history(RowData r) => Card(
    child: ListTile(
      onTap: () => edit(r['kind'], r),
      title: Text('${r["kind"]}   ·   ${date(r["date"])}'),
      subtitle: Text(
        [
          for (final e in (r['values'] as Map).entries)
            '${e.key}  ${showValue(e.value * factor(e.key, d))} ${units(e.key, d)}',
          if (r['note'] != '') r['note'],
        ].join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
  Widget add(String k) => FilledButton.tonalIcon(
    onPressed: () => edit(k),
    icon: const Icon(Icons.add),
    label: Text(k),
  );
  Widget toggle(String key, String label) => SwitchListTile(
    title: Text(label),
    value: d[key],
    onChanged: (v) => run(() => save({...d, key: v})),
  );
  DateTimeRange? get trendBounds {
    final today = DateUtils.dateOnly(DateTime.now());
    final days = switch (selectedRange) {
      'Last 7 days' => 7,
      'Last 30 days' => 30,
      'Last 90 days' => 90,
      'Last year' => 365,
      _ => 0,
    };
    if (days > 0) {
      return DateTimeRange(
        start: today.subtract(Duration(days: days - 1)),
        end: today,
      );
    }
    return selectedRange == 'Custom range' ? customRange : null;
  }

  List<TrendSeries> buildTrendSeries() {
    final bounds = trendBounds;
    return [
      for (final name in selectedMetrics)
        TrendSeries(
          name,
          units(name, d),
          rows
              .where((r) {
                if (r['values'][name] == null) return false;
                final date = DateUtils.dateOnly(DateTime.parse(r['date']));
                return bounds == null ||
                    !date.isBefore(DateUtils.dateOnly(bounds.start)) &&
                        !date.isAfter(DateUtils.dateOnly(bounds.end));
              })
              .map(
                (r) => TrendPoint(
                  DateUtils.dateOnly(DateTime.parse(r['date'])),
                  r['values'][name] * factor(name, d),
                ),
              )
              .toList()
            ..sort((a, b) => a.date.compareTo(b.date)),
        ),
    ].where((series) => series.points.isNotEmpty).toList();
  }

  Future<void> selectTrendRange(String value) async {
    if (value == 'Custom range') {
      final today = DateUtils.dateOnly(DateTime.now());
      final range = await showDateRangePicker(
        context: ui,
        firstDate: DateTime(1900),
        lastDate: DateTime(2100, 12, 31),
        initialDateRange:
            customRange ??
            DateTimeRange(
              start: today.subtract(const Duration(days: 29)),
              end: today,
            ),
      );
      if (range != null && mounted) {
        setState(() {
          customRange = DateTimeRange(
            start: DateUtils.dateOnly(range.start),
            end: DateUtils.dateOnly(range.end),
          );
          selectedRange = value;
        });
      }
      return;
    }
    setState(() => selectedRange = value);
  }

  List<Widget> page(ColorScheme scheme) {
    final photos = rows.where((r) => r['kind'] == 'Photos').toList();
    final series = buildTrendSeries();
    switch (tab) {
      case 0:
        return [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(25),
              gradient: LinearGradient(
                colors: [scheme.primaryContainer, scheme.surfaceContainerHigh],
              ),
            ),
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.nightlight_round),
                    const SizedBox(width: 10),
                    Text(
                      rows.isEmpty
                          ? 'Your first entry'
                          : 'Since ${date(rows.last["date"])}',
                    ),
                    const Spacer(),
                    const Icon(Icons.auto_awesome),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  rows.isEmpty
                      ? 'Start where you are'
                      : '${rows.length} entries',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  rows.isEmpty
                      ? 'Choose what you want to remember.'
                      : '${photos.length} photos  ·  ${rows.where((r) => r["kind"] == "Labs").length} lab visits',
                ),
              ],
            ),
          ),
          heading('Quick log'),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: categories.map(add).toList(),
          ),
          heading('Timeline'),
          if (rows.isEmpty)
            const Text('Your notes, milestones and records will appear here.'),
          ...rows.map(history),
        ];
      case 1:
        return [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final name in [...body, ...labs])
                FilterChip(
                  label: Text('$name · ${units(name, d)}'),
                  selected: selectedMetrics.contains(name),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      selectedMetrics.add(name);
                    } else {
                      selectedMetrics.remove(name);
                    }
                  }),
                ),
            ],
          ),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Date range'),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: selectedRange,
                items: const [
                  DropdownMenuItem(value: 'All time', child: Text('All time')),
                  DropdownMenuItem(
                    value: 'Last 7 days',
                    child: Text('Last 7 days'),
                  ),
                  DropdownMenuItem(
                    value: 'Last 30 days',
                    child: Text('Last 30 days'),
                  ),
                  DropdownMenuItem(
                    value: 'Last 90 days',
                    child: Text('Last 90 days'),
                  ),
                  DropdownMenuItem(
                    value: 'Last year',
                    child: Text('Last year'),
                  ),
                  DropdownMenuItem(
                    value: 'Custom range',
                    child: Text('Custom range'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) selectTrendRange(value);
                },
              ),
            ),
          ),
          if (series.isNotEmpty)
            TrendGraph(series: series, colorScheme: scheme, bounds: trendBounds)
          else
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text('Select metrics with readings in this date range.'),
              ),
            ),
        ];
      case 2:
        return [
          add('Photos'),
          if (photos.length >= 2)
            OutlinedButton.icon(
              onPressed: () => nav.currentState!.push(
                MaterialPageRoute(builder: (_) => Compare(photos)),
              ),
              icon: const Icon(Icons.compare),
              label: const Text('Compare two photos'),
            ),
          const Text(
            'Tap a photo to view or edit. Originals remain in their source location.',
          ),
          Wrap(
            spacing: 8,
            runSpacing: 12,
            children: [
              for (final p in photos)
                InkWell(
                  onTap: () => edit('Photos', p),
                  child: Column(
                    children: [
                      Image.memory(
                        base64Decode(p['photo']),
                        width: 144,
                        height: 175,
                        fit: BoxFit.cover,
                        cacheWidth: 320,
                      ),
                      Text(date(p['date'])),
                      SizedBox(
                        width: 144,
                        child: Text(
                          p['note'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ];
      default:
        return [
          heading('Appearance'),
          toggle('light', 'Light mode'),
          Wrap(
            children: [
              for (int i = 0; i < colors.length; i++)
                IconButton(
                  tooltip: ['Lavender', 'Mint', 'Rose', 'Amber'][i],
                  onPressed: () => run(() => save({...d, 'accent': i})),
                  icon: CircleAvatar(
                    backgroundColor: Color(colors[i]),
                    child: i == d['accent']
                        ? const Icon(Icons.check, color: Colors.black)
                        : null,
                  ),
                ),
            ],
          ),
          heading('Display units'),
          toggle('metric', 'Centimeters and kilograms'),
          toggle('si', 'E2 in pmol/L and T in nmol/L'),
          heading('Device privacy'),
          Text(
            password.isEmpty
                ? 'App files are unencrypted.'
                : 'Password required on launch or after manual lock.',
          ),
          OutlinedButton(
            onPressed: () => run(() async {
              if (password.isEmpty) {
                final p = await prompt('Protect this device', confirm: true);
                if (p != null) await save(d, p);
              } else if (await prompt('Confirm current password') == password) {
                await save(d, '');
              }
            }),
            child: Text(
              password.isEmpty
                  ? 'Enable password encryption'
                  : 'Remove device encryption',
            ),
          ),
          SwitchListTile(
            title: const Text('Use fake lock screen'),
            subtitle: const Text(
              'Show a decoy screen on launch. Long-press its icon to unlock.',
            ),
            value: fakeLockEnabled,
            onChanged: busy ? null : setFakeLock,
          ),
          heading('Offline backups'),
          const Text(
            'Includes photos, entries and preferences. Choose a folder on your device or USB drive. Back up before uninstalling.',
          ),
          FilledButton(
            onPressed: () => backup(true),
            child: const Text('Export with password'),
          ),
          TextButton(
            onPressed: () => backup(false),
            child: const Text('Export without protection'),
          ),
          OutlinedButton(
            onPressed: restore,
            child: const Text('Restore from file'),
          ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(colors[d['accent']]),
      brightness: d['light'] ? Brightness.light : Brightness.dark,
    );
    return MaterialApp(
      navigatorKey: nav,
      scaffoldMessengerKey: messenger,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme),
      home: Scaffold(
        appBar: AppBar(
          title: Text(
            locked && fakeLockEnabled
                ? 'Daily Garden'
                : ['Becoming', 'Trends', 'Photos', 'Settings'][tab],
          ),
          actions: [
            if (!locked && (password.isNotEmpty || fakeLockEnabled))
              IconButton(
                tooltip: 'Lock',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        password = '';
                        d = fresh();
                        locked = true;
                        fakeGameActive = false;
                        tab = 0;
                        imageCache.clear();
                      }),
                icon: const Icon(Icons.lock_outline),
              ),
          ],
        ),
        body: busy
            ? const Center(child: CircularProgressIndicator())
            : !initialized
            ? Center(
                child: initializationFailed
                    ? TextButton(
                        onPressed: initialize,
                        child: const Text('Try again'),
                      )
                    : const CircularProgressIndicator(),
              )
            : locked
            ? fakeLockEnabled
                  ? FakeLockScreen(
                      gameActive: fakeGameActive,
                      score: fakeGameScore,
                      onPlay: () => setState(() => fakeGameActive = true),
                      onBack: () => setState(() => fakeGameActive = false),
                      onScore: () => setState(() => fakeGameScore++),
                      onSecretUnlock: open,
                    )
                  : Center(
                      child: FilledButton(
                        onPressed: open,
                        child: const Text('Open Becoming'),
                      ),
                    )
            : ListView(
                key: ValueKey(tab),
                padding: const EdgeInsets.all(16),
                children: page(scheme),
              ),
        bottomNavigationBar: locked
            ? null
            : NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: busy
                    ? null
                    : (i) => setState(() => tab = i),
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.insights),
                    label: 'Trends',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.photo_outlined),
                    label: 'Photos',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.tune),
                    label: 'Settings',
                  ),
                ],
              ),
      ),
    );
  }
}

class FakeLockScreen extends StatelessWidget {
  final bool gameActive;
  final int score;
  final VoidCallback onPlay;
  final VoidCallback onBack;
  final VoidCallback onScore;
  final VoidCallback onSecretUnlock;

  const FakeLockScreen({
    required this.gameActive,
    required this.score,
    required this.onPlay,
    required this.onBack,
    required this.onScore,
    required this.onSecretUnlock,
    super.key,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (gameActive) ...[
                const Icon(Icons.local_florist, size: 48),
                const SizedBox(height: 12),
                Text(
                  'Flowers: $score',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('garden-game-button'),
                  onPressed: onScore,
                  icon: const Icon(Icons.spa),
                  label: const Text('Grow a flower'),
                ),
                TextButton(onPressed: onBack, child: const Text('Back')),
              ] else ...[
                GestureDetector(
                  key: const ValueKey('fake-app-icon'),
                  onTap: onPlay,
                  onLongPress: onSecretUnlock,
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 42,
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.primaryContainer,
                        child: const Icon(Icons.yard, size: 42),
                      ),
                      const SizedBox(height: 10),
                      const Text('Garden'),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'A little space to grow something.',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play'),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class Editor extends StatefulWidget {
  final String kind;
  final RowData data;
  final RowData? old;
  const Editor(this.kind, this.data, this.old, {super.key});
  @override
  State<Editor> createState() => _Editor();
}

class _Editor extends State<Editor> {
  late final String kind = widget.kind;
  late DateTime when = widget.old == null
      ? DateTime.now()
      : DateTime.parse(widget.old!['date']);
  late String note = widget.old?['note'] ?? '';
  late String? photo = widget.old?['photo'];
  final fields = <String, String>{};
  bool processing = false;
  String error = '';
  @override
  void initState() {
    super.initState();
    for (final k
        in kind == 'Body'
            ? body
            : kind == 'Labs'
            ? labs
            : <String>[]) {
      final original = widget.old?['values'][k];
      fields[k] = original == null
          ? ''
          : showValue(original * factor(k, widget.data));
    }
  }

  Future<void> pick(ImageSource source) async {
    setState(() => processing = true);
    try {
      final Uint8List? bytes;
      if (source == ImageSource.camera) {
        final captured = await ImagePicker().pickImage(source: source);
        bytes = await captured?.readAsBytes();
      } else {
        final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png'],
          withData: true,
        );
        await FilePicker.platform.clearTemporaryFiles();
        bytes = picked?.files.single.bytes;
      }
      if (bytes != null) {
        final imageBytes = bytes;
        final result = await Isolate.run(
          () => base64Encode(shrink(imageBytes)),
        );
        photo = result;
        error = '';
      }
    } catch (_) {
      error = 'Choose a smaller JPEG or PNG.';
    } finally {
      if (mounted) setState(() => processing = false);
    }
  }

  void submit() {
    final values = <String, num>{};
    for (final e in fields.entries) {
      if (e.value.trim().isEmpty) continue;
      final x = double.tryParse(e.value.replaceAll(',', '.'));
      if (x == null || !x.isFinite || x < 0 || x > 10000000) {
        setState(() => error = 'Check ${e.key}. Enter a nonnegative number.');
        return;
      }
      final f = factor(e.key, widget.data);
      final old = widget.old?['values'][e.key];
      values[e.key] = old != null && showValue(old * f) == e.value
          ? old
          : x / f;
    }
    if (fields.isNotEmpty
        ? values.isEmpty
        : kind == 'Photos'
        ? photo == null
        : note.trim().isEmpty) {
      setState(() => error = 'Add a reading, photo or note before saving.');
      return;
    }
    Navigator.pop(context, <String, dynamic>{
      'kind': kind,
      'date': when.toIso8601String(),
      'note': note.trim(),
      'values': values,
      if (photo != null) 'photo': photo,
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(kind),
      actions: [
        TextButton(
          onPressed: processing ? null : submit,
          child: const Text('Save'),
        ),
      ],
    ),
    body: Column(
      children: [
        if (error.isNotEmpty)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Wrap(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.calendar_today),
                    label: Text(date(when.toIso8601String())),
                    onPressed: () async {
                      final t = await showDatePicker(
                        context: context,
                        initialDate: when,
                        firstDate: DateTime(1900),
                        lastDate: DateTime(2100, 12, 31),
                      );
                      if (t != null && mounted)
                        setState(
                          () => when = DateTime(
                            t.year,
                            t.month,
                            t.day,
                            when.hour,
                            when.minute,
                          ),
                        );
                    },
                  ),
                  TextButton(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.fromDateTime(when),
                      );
                      if (t != null && mounted)
                        setState(
                          () => when = DateTime(
                            when.year,
                            when.month,
                            when.day,
                            t.hour,
                            t.minute,
                          ),
                        );
                    },
                    child: Text(TimeOfDay.fromDateTime(when).format(context)),
                  ),
                ],
              ),
              if (kind == 'Photos') ...[
                if (photo != null)
                  SizedBox(
                    height: 340,
                    child: InteractiveViewer(
                      child: Image.memory(base64Decode(photo!)),
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: processing
                          ? null
                          : () => pick(ImageSource.camera),
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(processing ? 'Preparing…' : 'Take photo'),
                    ),
                    OutlinedButton.icon(
                      onPressed: processing
                          ? null
                          : () => pick(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose from device'),
                    ),
                  ],
                ),
              ],
              TextFormField(
                initialValue: note,
                onChanged: (s) => note = s,
                maxLines: null,
                decoration: InputDecoration(
                  labelText: switch (kind) {
                    'Medication' => 'Name, dose and method',
                    'Photos' => 'Pose or caption',
                    'Labs' => 'Draw notes or time since dose',
                    _ => 'Notes',
                  },
                ),
              ),
              for (final k in fields.keys)
                TextFormField(
                  key: ValueKey(k),
                  initialValue: fields[k],
                  onChanged: (s) => fields[k] = s,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: k,
                    suffixText: units(k, widget.data),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: processing ? null : submit,
                child: const Text('Save entry'),
              ),
              if (widget.old != null)
                TextButton(
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Delete this entry?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (yes == true && context.mounted)
                      Navigator.pop(context, <String, dynamic>{});
                  },
                  child: const Text('Delete entry'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class Compare extends StatefulWidget {
  final List<RowData> photos;
  const Compare(this.photos, {super.key});
  @override
  State<Compare> createState() => _Compare();
}

class _Compare extends State<Compare> {
  late final indices = [widget.photos.length - 1, 0];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Compare')),
    body: SafeArea(
      child: Row(
        children: [
          for (int side = 0; side < 2; side++)
            Expanded(
              child: Column(
                children: [
                  DropdownButton<int>(
                    isExpanded: true,
                    value: indices[side],
                    items: [
                      for (int i = 0; i < widget.photos.length; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            ' ${date(widget.photos[i]["date"])} · ${i + 1}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => indices[side] = v!),
                  ),
                  Expanded(
                    child: InteractiveViewer(
                      child: Image.memory(
                        base64Decode(widget.photos[indices[side]]['photo']),
                      ),
                    ),
                  ),
                  Text(
                    widget.photos[indices[side]]['note'],
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class TrendGraph extends StatelessWidget {
  final List<TrendSeries> series;
  final ColorScheme colorScheme;
  final DateTimeRange? bounds;

  const TrendGraph({
    required this.series,
    required this.colorScheme,
    required this.bounds,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final description = series
        .map(
          (item) =>
              '${item.name} in ${item.unit}, ${item.points.length} readings from '
              '${date(item.points.first.date.toIso8601String())} to '
              '${date(item.points.last.date.toIso8601String())}',
        )
        .join('. ');
    return Semantics(
      label: 'Trend graph. $description',
      child: SizedBox(
        width: double.infinity,
        height: 180.0 * series.length,
        child: CustomPaint(painter: Trend(series, colorScheme, bounds)),
      ),
    );
  }
}

class Trend extends CustomPainter {
  final List<TrendSeries> series;
  final ColorScheme colorScheme;
  final DateTimeRange? bounds;
  Trend(this.series, this.colorScheme, this.bounds);

  @override
  void paint(Canvas c, Size size) {
    final palette = [
      colorScheme.primary,
      colorScheme.tertiary,
      colorScheme.secondary,
      colorScheme.error,
    ];
    final points = series.expand((item) => item.points).toList();
    if (points.isEmpty) return;
    final start =
        bounds?.start ??
        points
            .map((point) => point.date)
            .reduce((a, b) => a.isBefore(b) ? a : b);
    final end =
        bounds?.end ??
        points
            .map((point) => point.date)
            .reduce((a, b) => a.isAfter(b) ? a : b);
    final startMs = start.millisecondsSinceEpoch;
    final spanMs = end.millisecondsSinceEpoch - startMs;
    final panelHeight = size.height / series.length;
    final left = 72.0;
    final right = size.width - 10;

    void drawText(
      String text,
      Offset position, {
      Color? color,
      bool alignRight = false,
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(fontSize: 11, color: color ?? colorScheme.onSurface),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        c,
        Offset(
          alignRight ? position.dx - painter.width : position.dx,
          position.dy,
        ),
      );
    }

    for (var index = 0; index < series.length; index++) {
      final item = series[index];
      final color = palette[index % palette.length];
      final panelTop = index * panelHeight;
      final plotTop = panelTop + 28;
      final plotBottom = panelTop + panelHeight - 24;
      final plotHeight = plotBottom - plotTop;
      final values = item.points.map((point) => point.value).toList();
      final minimum = values.reduce((a, b) => a < b ? a : b);
      final maximum = values.reduce((a, b) => a > b ? a : b);
      final padding = maximum == minimum
          ? (maximum.abs() * 0.05 < 0.01 ? 0.01 : maximum.abs() * 0.05)
          : 0.0;
      final low = minimum - padding;
      final high = maximum + padding;
      final valueRange = high - low;

      drawText(
        '${item.name} (${item.unit})',
        Offset(left, panelTop + 2),
        color: color,
      );
      for (var tick = 0; tick <= 2; tick++) {
        final fraction = tick / 2;
        final y = plotTop + plotHeight * fraction;
        final value = high - valueRange * fraction;
        c.drawLine(
          Offset(left, y),
          Offset(right, y),
          Paint()
            ..color = colorScheme.outlineVariant
            ..strokeWidth = 1,
        );
        drawText(showValue(value), Offset(2, y - 7));
      }

      Offset location(TrendPoint point) {
        final x = spanMs == 0
            ? (left + right) / 2
            : left +
                  (right - left) *
                      (point.date.millisecondsSinceEpoch - startMs) /
                      spanMs;
        final y = plotBottom - (point.value - low) / valueRange * plotHeight;
        return Offset(x, y);
      }

      final line = Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      Offset? previous;
      for (final point in item.points) {
        final current = location(point);
        if (previous != null) c.drawLine(previous, current, line);
        c.drawCircle(current, 3.5, Paint()..color = color);
        previous = current;
      }

      final leftDate = date(start.toIso8601String());
      final rightDate = date(end.toIso8601String());
      drawText(leftDate, Offset(left, plotBottom + 5));
      drawText(rightDate, Offset(right, plotBottom + 5), alignRight: true);
    }
  }

  @override
  bool shouldRepaint(Trend old) =>
      old.series != series ||
      old.colorScheme != colorScheme ||
      old.bounds != bounds;
}

class TrendPoint {
  final DateTime date;
  final double value;
  const TrendPoint(this.date, this.value);
}

class TrendSeries {
  final String name;
  final String unit;
  final List<TrendPoint> points;
  const TrendSeries(this.name, this.unit, this.points);
}
