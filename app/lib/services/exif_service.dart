import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../models/media_item.dart';
import '../models/selection_report.dart';

class ExifInfo {
  const ExifInfo({
    required this.name,
    required this.taken,
    this.dimensions,
    this.megapixels,
    this.fileSize,
    this.duration,
    this.camera,
    this.lens,
    this.iso,
    this.exposure,
    this.aperture,
    this.focalLength,
    this.location,
    this.latitude,
    this.longitude,
    this.width,
    this.height,
  });

  final String name;
  final String taken;
  final String? dimensions;
  final String? megapixels;
  final String? fileSize;
  final String? duration;
  final String? camera;
  final String? lens;
  final String? iso;
  final String? exposure;
  final String? aperture;
  final String? focalLength;
  final String? location;
  final double? latitude;
  final double? longitude;
  final int? width;
  final int? height;

  bool get hasGps => latitude != null && longitude != null;
  bool get hasCapture =>
      camera != null ||
      lens != null ||
      iso != null ||
      exposure != null ||
      aperture != null ||
      focalLength != null;
}

class ExifService {
  ExifService._();

  static Future<ExifInfo> read(GalleryItem item) async {
    _ParsedFile? parsed;
    if (item.isVideo) {
      // Never copy the clip. `asset.file` on Android Q+ dumps the whole
      // HEVC into app cache and fights the viewer decoder on back-swipe.
      parsed = _ParsedFile(bytes: await item.byteLength());
    } else {
      final file = await item.resolveFile();
      if (file != null) {
        parsed = await Isolate.run(() => _parseFile(file.path));
      }
    }

    double? lat = parsed?.latitude;
    double? lng = parsed?.longitude;
    if (!_validGps(lat, lng) && item.asset != null) {
      try {
        final point = await item.asset!.latlngAsync();
        if (point != null) {
          lat = point.latitude;
          lng = point.longitude;
        }
      } catch (_) {}
    }
    if (!_validGps(lat, lng)) {
      lat = null;
      lng = null;
    }

    final width = item.width;
    final height = item.height;
    String? dimensions;
    String? megapixels;
    if (width != null && height != null && width > 0 && height > 0) {
      dimensions = '$width × $height';
      final mp = (width * height) / 1000000;
      megapixels = '${mp.toStringAsFixed(mp >= 10 ? 0 : 1)} MP';
    }

    return ExifInfo(
      name: item.displayName,
      taken: DateFormat.yMMMd().add_jm().format(item.createdAt.toLocal()),
      dimensions: dimensions,
      megapixels: megapixels,
      fileSize: parsed == null ? null : _size(parsed.bytes),
      duration: item.duration != null && item.duration! > Duration.zero
          ? _formatDuration(item.duration!)
          : null,
      camera: parsed?.camera,
      lens: parsed?.lens,
      iso: parsed?.iso,
      exposure: parsed?.exposure,
      aperture: parsed?.aperture,
      focalLength: parsed?.focalLength,
      location: _validGps(lat, lng)
          ? '${lat!.toStringAsFixed(5)}, ${lng!.toStringAsFixed(5)}'
          : null,
      latitude: lat,
      longitude: lng,
      width: width,
      height: height,
    );
  }

  static bool _validGps(double? lat, double? lng) =>
      lat != null && lng != null && (lat.abs() > 0.00001 || lng.abs() > 0.00001);

  static String _formatDuration(Duration duration) {
    final m = duration.inMinutes;
    final s = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  static String formatBytes(int bytes) => SelectionReport.formatBytes(bytes);

  static String _size(int bytes) => formatBytes(bytes);
}

class _ParsedFile {
  const _ParsedFile({
    required this.bytes,
    this.latitude,
    this.longitude,
    this.camera,
    this.lens,
    this.iso,
    this.exposure,
    this.aperture,
    this.focalLength,
  });

  final int bytes;
  final double? latitude;
  final double? longitude;
  final String? camera;
  final String? lens;
  final String? iso;
  final String? exposure;
  final String? aperture;
  final String? focalLength;
}

_ParsedFile _parseFile(String path) {
  try {
    return _parseFileInner(path);
  } catch (_) {
    return const _ParsedFile(bytes: 0);
  }
}

_ParsedFile _parseFileInner(String path) {
  final file = File(path);
  if (!file.existsSync()) return const _ParsedFile(bytes: 0);
  final length = file.lengthSync();
  final lower = path.toLowerCase();
  if (lower.endsWith('.mp4') ||
      lower.endsWith('.mov') ||
      lower.endsWith('.mkv') ||
      lower.endsWith('.webm') ||
      lower.endsWith('.3gp')) {
    return _ParsedFile(bytes: length);
  }

  final header = _readPrefix(file, length);
  img.ExifData? exif;
  try {
    if (header.length >= 2 && header[0] == 0xff && header[1] == 0xd8) {
      exif = img.decodeJpgExif(header);
    }
  } catch (_) {}

  if (exif == null || exif.isEmpty) return _ParsedFile(bytes: length);

  final make = _first(exif, ['Make']);
  final model = _first(exif, ['Model']);
  String? camera;
  if (make != null && model != null) {
    camera = model.toLowerCase().startsWith(make.toLowerCase())
        ? model
        : '$make $model';
  } else {
    camera = model ?? make;
  }

  final isoRaw = _first(exif, ['ISOSpeedRatings', 'PhotographicSensitivity']);
  final isoNum = isoRaw == null ? null : _rational(isoRaw)?.round();

  return _ParsedFile(
    bytes: length,
    latitude: _gps(exif, 'GPSLatitude', 'GPSLatitudeRef'),
    longitude: _gps(exif, 'GPSLongitude', 'GPSLongitudeRef'),
    camera: camera,
    lens: _first(exif, ['LensModel']),
    iso: isoNum == null ? null : 'ISO $isoNum',
    exposure: _exposure(_first(exif, ['ExposureTime'])),
    aperture: _aperture(_first(exif, ['FNumber'])),
    focalLength: _focal(
      _first(exif, ['FocalLength']),
      _first(exif, ['FocalLengthIn35mmFilm']),
    ),
  );
}

Uint8List _readPrefix(File file, int length) {
  const cap = 512 * 1024;
  final take = length < cap ? length : cap;
  final raf = file.openSync();
  try {
    return raf.readSync(take);
  } finally {
    raf.closeSync();
  }
}

String? _first(img.ExifData exif, List<String> keys) {
  final dirs = [exif.imageIfd, exif.exifIfd, exif.gpsIfd];
  for (final key in keys) {
    for (final dir in dirs) {
      final value = dir[key];
      if (value != null && '$value'.trim().isNotEmpty) return '$value';
    }
  }
  return null;
}

double? _rational(String raw) {
  final cleaned = raw.trim().replaceAll(' ', '');
  final parts = cleaned.split('/');
  if (parts.length == 2) {
    final n = double.tryParse(parts[0]);
    final d = double.tryParse(parts[1]);
    if (n != null && d != null && d != 0) return n / d;
  }
  return double.tryParse(cleaned);
}

String? _exposure(String? raw) {
  if (raw == null) return null;
  final value = _rational(raw);
  if (value == null || value <= 0) return raw.trim();
  if (value >= 1) {
    final whole = value == value.roundToDouble();
    return '${whole ? value.toStringAsFixed(0) : value.toStringAsFixed(1)}s';
  }
  final denom = math.max(1, (1 / value).round());
  return '1/${denom}s';
}

String? _aperture(String? raw) {
  if (raw == null) return null;
  final value = _rational(raw);
  if (value == null || value <= 0) return raw.trim();
  final digits = value < 10 ? 1 : 0;
  return 'f/${value.toStringAsFixed(digits)}';
}

String? _focal(String? raw, String? film) {
  final mm = raw == null ? null : _rational(raw);
  final eq = film == null ? null : _rational(film)?.round();
  if (mm == null || mm <= 0) {
    return eq == null ? null : '$eq mm (35mm eq.)';
  }
  final digits = mm < 10 ? 1 : 0;
  final body = '${mm.toStringAsFixed(digits)} mm';
  if (eq == null || eq == mm.round()) return body;
  return '$body · ${eq}mm eq.';
}

double? _gps(img.ExifData exif, String tag, String refTag) {
  final raw = exif.gpsIfd[tag] ?? exif.imageIfd[tag];
  if (raw == null) return null;
  final parsed = _dms('$raw');
  if (parsed == null) return null;
  final ref = '${exif.gpsIfd[refTag] ?? exif.imageIfd[refTag] ?? ''}'.toUpperCase();
  if (ref == 'S' || ref == 'W') return -parsed;
  return parsed;
}

double? _dms(String raw) {
  final numbers = RegExp(r'(\d+(?:\.\d+)?)')
      .allMatches(raw)
      .map((match) => double.tryParse(match.group(1)!))
      .whereType<double>()
      .toList();
  if (numbers.isEmpty) return null;
  if (numbers.length == 1) return numbers[0];
  final deg = numbers[0];
  final min = numbers.length > 1 ? numbers[1] : 0;
  final sec = numbers.length > 2 ? numbers[2] : 0;
  return deg + min / 60 + sec / 3600;
}
