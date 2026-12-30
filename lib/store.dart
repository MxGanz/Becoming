import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:image/image.dart' as im;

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
      check(im.decodeJpg(base64Decode(r['photo'])) != null);
    }
  }
  return d;
}

Uint8List shrink(Uint8List bytes) {
  var img = im.bakeOrientation(im.decodeImage(bytes)!);
  if (img.width > 1280 || img.height > 1280) {
    img = im.copyResize(
      img,
      width: img.width >= img.height ? 1280 : null,
      height: img.height > img.width ? 1280 : null,
    );
  }
  return im.encodeJpg(
    im.Image.fromBytes(
      width: img.width,
      height: img.height,
      bytes: img.getBytes(order: im.ChannelOrder.rgb).buffer,
      numChannels: 3,
    ),
    quality: 85,
  );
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
    final parts = raw.split('.');
    final box = SecretBox.fromConcatenation(
      base64Decode(parts[2]),
      nonceLength: 12,
      macLength: 16,
    );
    raw = utf8.decode(
      await cipher.decrypt(
        box,
        secretKey: await derive(password, base64Decode(parts[1])),
      ),
    );
  }
  return validate(jsonDecode(raw));
}
