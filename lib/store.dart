import 'dart:convert';
import 'package:cryptography/cryptography.dart';

typedef RowData = Map<String, dynamic>;
const body = [
  'Chest',
  'Underbust',
  'Waist',
  'Navel',
  'High hip',
  'Full hip',
  'Thigh',
  'Shoulders',
  'Upper arm',
  'Calf',
  'Neck',
  'Weight',
];
const labs = ['Estradiol', 'Testosterone'];
const categories = [
  'Body',
  'Labs',
  'Photos',
  'Medication',
  'Journal',
  'Milestone',
];
const colors = [0xffcfafff, 0xff88e4ce, 0xffffabc8, 0xffffcf88];
RowData fresh() => {
  'version': 1,
  'accent': 0,
  'light': false,
  'metric': false,
  'si': false,
  'rows': [],
};
String units(String k, RowData d) => labs.contains(k)
    ? (k == labs.first
          ? (d['si'] ? 'pmol/L' : 'pg/mL')
          : (d['si'] ? 'nmol/L' : 'ng/dL'))
    : (k == 'Weight'
          ? (d['metric'] ? 'kg' : 'lb')
          : (d['metric'] ? 'cm' : 'in'));
double factor(String k, RowData d) => labs.contains(k)
    ? (d['si'] ? (k == labs.first ? 3.671 : 0.03467) : 1.0)
    : (d['metric'] ? (k == 'Weight' ? 0.45359237 : 2.54) : 1.0);
String showValue(num x) =>
    (x.toStringAsFixed(4)).replaceFirst(RegExp(r'\.?0+$'), '');
RowData validate(RowData d) {
  void check(bool ok) {
    if (!ok) throw const FormatException();
  }

  check(
    d['version'] == 1 &&
        d['accent'] is int &&
        d['accent'] >= 0 &&
        d['accent'] < colors.length,
  );
  for (final k in ['light', 'metric', 'si']) {
    check(d[k] is bool);
  }
  for (final r in d['rows'] as List) {
    check(
      categories.contains(r['kind']) &&
          r['note'] is String &&
          DateTime.parse(r['date']).year >= 1900 &&
          DateTime.parse(r['date']).year <= 2100,
    );
    for (final e in (r['values'] as Map).entries) {
      check(
        [...body, ...labs].contains(e.key) &&
            e.value is num &&
            e.value.isFinite &&
            e.value >= 0,
      );
    }
    if (r['kind'] == 'Photos') {
      final photo = r['photo'];
      check(
        photo is String && photo.isNotEmpty && photo.length <= 8 * 1024 * 1024,
      );
    } else {
      check(!r.containsKey('photo'));
    }
  }
  return d;
}

final cipher = AesGcm.with256bits();
Future<SecretKey> derive(String password, List<int> salt) => Pbkdf2(
  macAlgorithm: Hmac.sha256(),
  iterations: 600000,
  bits: 256,
).deriveKeyFromPassword(password: password, nonce: salt);
Future<String> pack(RowData data, String password) async {
  if (password.isEmpty) return jsonEncode(data);
  final salt = [...cipher.newNonce(), ...cipher.newNonce()];
  final box = await cipher.encrypt(
    utf8.encode(jsonEncode(data)),
    secretKey: await derive(password, salt),
  );
  return 'P1.${base64Encode(salt)}.${base64Encode(box.concatenation())}';
}

Future<RowData> unpack(String raw, String password) async {
  if (raw.startsWith('P1.')) {
    // A P1 salt is 24 bytes, encoded as 32 Base64 characters.
    const separator = 35;
    if (raw.length <= separator ||
        raw.indexOf('.', 3) != separator ||
        raw.lastIndexOf('.') != separator) {
      throw const FormatException('Invalid vault header');
    }
    final box = SecretBox.fromConcatenation(
      base64Decode(raw.substring(separator + 1)),
      nonceLength: 12,
      macLength: 16,
    );
    raw = utf8.decode(
      await cipher.decrypt(
        box,
        secretKey: await derive(
          password,
          base64Decode(raw.substring(3, separator)),
        ),
      ),
    );
  }
  return validate(jsonDecode(raw));
}
