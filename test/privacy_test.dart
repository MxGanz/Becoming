import 'dart:convert';
import 'dart:io';

import 'package:becoming/imports.dart';
import 'package:becoming/main.dart';
import 'package:becoming/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:shared_preferences/shared_preferences.dart';

const vaultPassword = 'test vault password';

Future<void> untilVisible(WidgetTester tester, Finder finder) async {
  final deadline = DateTime.now().add(const Duration(seconds: 50));
  do {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  } while (DateTime.now().isBefore(deadline));
  expect(finder, findsOneWidget);
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await untilVisible(tester, target);
  await tester.ensureVisible(target.first);
  await tester.tap(target.first);
  await tester.pump();
}

void backgroundAndResume(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a new vault encrypts on disk and backgrounding closes the editor',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'becoming-encrypted-test-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        Becoming(supportDirectory: () async => directory),
      );
      await tapText(tester, 'Open Becoming');
      await untilVisible(tester, find.text('Set your vault password'));
      final vault = File('${directory.path}/vault');
      expect(vault.existsSync(), isFalse);
      await tester.enterText(find.byType(TextField).at(0), vaultPassword);
      await tester.enterText(find.byType(TextField).at(1), vaultPassword);
      await tapText(tester, 'Continue');
      await untilVisible(tester, find.text('Quick log'));
      expect(vault.readAsStringSync(), startsWith('P1.'));

      await tapText(tester, 'Journal');
      await untilVisible(tester, find.text('Save'));
      await tester.enterText(find.byType(TextFormField), 'private draft');
      backgroundAndResume(tester);
      await untilVisible(tester, find.text('Open Becoming'));
      expect(find.text('private draft'), findsNothing);
      expect(find.text('Quick log'), findsNothing);
      await tapText(tester, 'Open Becoming');
      await untilVisible(tester, find.text('Unlock Becoming'));
      expect(find.text('Quick log'), findsNothing);
      await tester.enterText(find.byType(TextField), vaultPassword);
      await tapText(tester, 'Continue');
      await untilVisible(tester, find.text('Quick log'));
    },
  );

  testWidgets(
    'legacy plaintext warning can be turned off without altering records',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync(
        'becoming-plaintext-test-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final original = jsonEncode(fresh());
      final vault = File('${directory.path}/vault')
        ..writeAsStringSync(original);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        Becoming(supportDirectory: () async => directory),
      );
      await tapText(tester, 'Open Becoming');
      await untilVisible(tester, find.text('Vault encryption is off'));
      expect(find.text('Quick log'), findsNothing);
      await tapText(tester, 'Don’t show again');
      await tapText(tester, 'Continue unencrypted');
      await untilVisible(tester, find.text('Quick log'));
      backgroundAndResume(tester);
      await tapText(tester, 'Open Becoming');
      await untilVisible(tester, find.text('Quick log'));
      expect(find.text('Vault encryption is off'), findsNothing);
      expect(vault.readAsStringSync(), original);
      expect(
        (await SharedPreferences.getInstance()).getBool('warnAboutPlaintext'),
        isFalse,
      );
    },
  );

  testWidgets('a resized camera capture is saved after reopening the vault', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'becoming-camera-test-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final vault = File('${directory.path}/vault')
      ..writeAsStringSync(jsonEncode(fresh()));
    SharedPreferences.setMockInitialValues({'warnAboutPlaintext': false});
    final cameraBytes = im.encodeJpg(im.Image(width: 1900, height: 1400));
    await tester.pumpWidget(
      Becoming(
        supportDirectory: () async => directory,
        takePhoto: () async {
          backgroundAndResume(tester);
          return resizePhoto(cameraBytes, camera: true);
        },
      ),
    );
    await tapText(tester, 'Open Becoming');
    final addPhotos = find.widgetWithText(FilledButton, 'Photos');
    await untilVisible(tester, addPhotos);
    await tester.ensureVisible(addPhotos);
    await tester.tap(addPhotos);
    await tester.pump();
    await untilVisible(tester, find.text('Take photo'));
    await tester.enterText(find.byType(TextFormField), 'Camera caption');
    await tapText(tester, 'Take photo');
    await untilVisible(
      tester,
      find.text('Open your vault to continue the import.'),
    );
    expect((jsonDecode(vault.readAsStringSync())['rows'] as List), isEmpty);
    await tapText(tester, 'Open Becoming');
    await untilVisible(tester, find.text('Camera caption'));
    final row = (jsonDecode(vault.readAsStringSync())['rows'] as List).single;
    final photo = im.decodeJpg(base64Decode(row['photo'] as String))!;
    expect(photo.width, photoEdge);
    expect(photo.height, lessThan(photoEdge));
  });

  test(
    'imports reject the byte limit without applying it to captures',
    () async {
      final jpeg = im.encodeJpg(im.Image(width: 20, height: 10));
      final oversized = Uint8List(photoImportLimit + 1)..setAll(0, jpeg);
      await expectLater(resizePhoto(oversized), throwsA(isA<ImportLimit>()));
      expect(
        im
            .decodeJpg(base64Decode(await resizePhoto(oversized, camera: true)))
            ?.width,
        20,
      );

      final platform =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      platform.setMockMethodCallHandler(importChannel, (call) async {
        expect(call.arguments, {'photo': false, 'limit': backupImportLimit});
        throw PlatformException(code: 'too_large');
      });
      addTearDown(() => platform.setMockMethodCallHandler(importChannel, null));
      await expectLater(pickImport(photo: false), throwsA(isA<ImportLimit>()));
    },
  );

  test('backup photo dimensions are checked before restore', () async {
    final oversized = im.encodeJpg(im.Image(width: photoEdge + 1, height: 10));
    final data = fresh();
    data['rows'].add({'kind': 'Photos', 'photo': base64Encode(oversized)});
    await expectLater(validateBackupPhotos(data), throwsA(isA<ImportLimit>()));
  });
}
