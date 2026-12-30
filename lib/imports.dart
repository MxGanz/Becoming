import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;
import 'package:image_picker/image_picker.dart';

import 'store.dart';

const photoImportLimit = 16 * 1024 * 1024;
const backupImportLimit = 32 * 1024 * 1024;
const photoPixelLimit = 24 * 1000 * 1000;
const photoEdge = 1280;
const importChannel = MethodChannel('becoming/import');

class ImportLimit implements Exception {
  const ImportLimit(this.message);
  final String message;
}

Future<Uint8List?> pickImport({required bool photo}) async {
  final limit = photo ? photoImportLimit : backupImportLimit;
  final tooLarge = ImportLimit(
    photo ? 'Choose a photo up to 16 MiB.' : 'Choose a backup up to 32 MiB.',
  );
  try {
    final bytes = await importChannel.invokeMethod<Uint8List>('pick', {
      'photo': photo,
      'limit': limit,
    });
    if (bytes != null && bytes.length > limit) throw tooLarge;
    return bytes;
  } on PlatformException catch (error) {
    if (error.code != 'too_large') rethrow;
    throw tooLarge;
  }
}

Future<String?> capturePhoto() async {
  final capture = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: photoEdge.toDouble(),
    maxHeight: photoEdge.toDouble(),
    imageQuality: 90,
    requestFullMetadata: false,
  );
  if (capture == null) return null;
  return prepareCapture(capture);
}

Future<String> prepareCapture(XFile capture) async {
  try {
    return await resizePhoto(await capture.readAsBytes(), camera: true);
  } finally {
    // The camera picker returns an app-owned temporary file.
    try {
      await File(capture.path).delete();
    } on FileSystemException {
      // The platform may already have removed the temporary file.
    }
  }
}

bool _isJpeg(Uint8List bytes) =>
    bytes.length >= 3 &&
    bytes[0] == 0xff &&
    bytes[1] == 0xd8 &&
    bytes[2] == 0xff;

bool _isPng(Uint8List bytes) =>
    bytes.length >= 8 &&
    ByteData.sublistView(bytes).getUint64(0) == 0x89504e470d0a1a0a;

Future<T> _withImage<T>(
  Uint8List bytes,
  Future<T> Function(ui.ImageDescriptor) action,
) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      return await action(descriptor);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<String> _encodePhoto(ByteData pixels, int width, int height) =>
    Isolate.run(
      () => base64Encode(
        im.encodeJpg(
          im.Image.fromBytes(
            width: width,
            height: height,
            bytes: pixels.buffer,
            bytesOffset: pixels.offsetInBytes,
            numChannels: 4,
          ),
          quality: 85,
        ),
      ),
    );

Future<String> resizePhoto(Uint8List bytes, {bool camera = false}) async {
  if (!_isJpeg(bytes) && !_isPng(bytes))
    throw const FormatException('Invalid photo');
  if (!camera && bytes.length > photoImportLimit) {
    throw const ImportLimit('Choose a photo up to 16 MiB.');
  }
  return _withImage(bytes, (descriptor) async {
    final width = descriptor.width;
    final height = descriptor.height;
    if (!camera && width * height > photoPixelLimit) {
      throw const ImportLimit('Choose a photo up to 24 megapixels.');
    }
    final scale = math.min(1.0, photoEdge / math.max(width, height));
    final codec = await descriptor.instantiateCodec(
      targetWidth: math.max(1, (width * scale).round()),
      targetHeight: math.max(1, (height * scale).round()),
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!;
        return await _encodePhoto(pixels, image.width, image.height);
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  });
}

Future<void> validateBackupPhotos(RowData data) async {
  for (final row in data['rows'] as List) {
    if (row['kind'] != 'Photos') continue;
    final bytes = base64Decode(row['photo'] as String);
    if (!_isJpeg(bytes)) throw const FormatException('Invalid backup photo');
    await _withImage(bytes, (descriptor) async {
      if (descriptor.width > photoEdge || descriptor.height > photoEdge) {
        throw const ImportLimit(
          'Backup photos must be at most 1280 pixels on each side.',
        );
      }
      final codec = await descriptor.instantiateCodec();
      try {
        (await codec.getNextFrame()).image.dispose();
      } finally {
        codec.dispose();
      }
    });
  }
}
