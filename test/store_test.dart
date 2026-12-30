import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:becoming/store.dart';
import 'package:becoming/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;

void main() {
  test('backup with photo, readings, wrong key and invalid version', () async {
    final d = fresh();
    d['rows'].add({
      'kind': 'Photos',
      'note': 'test',
      'values': {'Waist': 38.5},
      'date': '2026-01-01',
      'photo': base64Encode(
        shrink(im.encodePng(im.Image(width: 50, height: 50))),
      ),
    });
    expect(await unpack(await pack(d, ''), ''), d);
    final raw = await pack(d, 'a test password');
    expect(await unpack(raw, 'a test password'), d);
    await expectLater(unpack(raw, 'incorrect'), throwsA(anything));
    expect(() => validate({...d, 'version': 99}), throwsFormatException);
  }, timeout: const Timeout(Duration(minutes: 2)));
  test('units', () {
    expect(factor('Waist', fresh()..['metric'] = true) * 10, 25.4);
    expect(showValue(100.00), '100');
    expect(showValue(0.0), '0');
  });
  testWidgets('enter body values and save', (t) async {
    RowData? result;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Editor('Body', fresh(), null),
                ),
              );
            },
            child: const Text('Add'),
          ),
        ),
      ),
    );
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('Chest')), '40');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(result?['values']['Chest'], 40);
  });
  testWidgets('fake game is separate from the long-press unlock', (t) async {
    var gameActive = false;
    var unlocked = false;
    var score = 0;
    await t.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, refresh) => FakeLockScreen(
            gameActive: gameActive,
            score: score,
            onPlay: () => refresh(() => gameActive = true),
            onBack: () => refresh(() => gameActive = false),
            onScore: () => refresh(() => score++),
            onSecretUnlock: () => unlocked = true,
          ),
        ),
      ),
    );

    await t.tap(find.byKey(const ValueKey('fake-app-icon')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('garden-game-button')));
    await t.pumpAndSettle();
    expect(score, 1);
    expect(unlocked, isFalse);

    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    await t.longPress(find.byKey(const ValueKey('fake-app-icon')));
    expect(unlocked, isTrue);
  });
  testWidgets('photo editor offers camera and gallery sources', (t) async {
    await t.pumpWidget(MaterialApp(home: Editor('Photos', fresh(), null)));

    expect(find.text('Take photo'), findsOneWidget);
    expect(find.text('Choose from device'), findsOneWidget);
  });
  testWidgets('trend graph exposes metric and date labels', (t) async {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.purple);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrendGraph(
            series: [
              TrendSeries('Waist', 'cm', [
                TrendPoint(DateTime(2026, 1, 1), 80),
                TrendPoint(DateTime(2026, 2, 1), 79),
              ]),
            ],
            colorScheme: scheme,
            bounds: null,
          ),
        ),
      ),
    );

    expect(
      find.bySemanticsLabel(
        'Trend graph. Waist in cm, 2 readings from 2026-01-01 to 2026-02-01',
      ),
      findsOneWidget,
    );
  });
}
