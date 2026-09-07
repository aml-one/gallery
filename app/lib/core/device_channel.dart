import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('one.aml.gallery/device');

class DeviceChannel {
  DeviceChannel._();

  static Future<dynamic> Function(MethodCall)? _appHandler;
  static final _mediaWrites = StreamController<bool>.broadcast();
  static bool _wired = false;

  static Stream<bool> get mediaStoreWrites => _mediaWrites.stream;

  static void listen(Future<dynamic> Function(MethodCall call) handler) {
    _appHandler = handler;
    _wire();
  }

  static void _wire() {
    if (_wired) return;
    _wired = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'mediaStoreWriteFinished') {
        _mediaWrites.add(call.arguments == true);
        return true;
      }
      return _appHandler?.call(call);
    });
  }

  static Map<String, dynamic> _uriArgs(List<String> uris, List<bool> videos) {
    return {'uris': uris, 'videos': videos};
  }

  static Future<void> startOneDropListen() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('startOneDropListen');
    } catch (_) {}
  }

  static Future<void> stopOneDropListen() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopOneDropListen');
    } catch (_) {}
  }

  static Future<void> notifyIncomingDrop({
    required String offerId,
    required String peerName,
    required String summary,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notifyIncomingDrop', {
        'offerId': offerId,
        'peerName': peerName,
        'summary': summary,
      });
    } catch (_) {}
  }

  static Future<void> cancelIncomingDrop(String offerId) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('cancelIncomingDrop', {
        'offerId': offerId,
      });
    } catch (_) {}
  }

  static Future<void> notifyDropReceived(String message) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notifyDropReceived', {
        'message': message,
      });
    } catch (_) {}
  }

  static Future<void> notifyAirGrabCatch(
    String message, {
    bool locked = false,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('notifyAirGrabCatch', {
        'message': message,
        'locked': locked,
      });
    } catch (_) {}
  }

  static Future<void> setAirGrabCatchLocked(bool locked) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setAirGrabCatchLocked', {
        'locked': locked,
      });
    } catch (_) {}
  }

  static Future<void> hideAirGrabCatch() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('hideAirGrabCatch');
    } catch (_) {}
  }

  static Future<void> requestAirGrabOverlay({bool force = false}) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestAirGrabOverlay', {
        'force': force,
      });
    } catch (_) {}
  }

  /// Camera, nearby Bluetooth, photos, notifications, then overlay settings.
  static Future<void> ensureFirstRunPermissions() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('ensureFirstRunPermissions');
    } catch (_) {}
  }

  /// Bluetooth / Android device name, then the phone model. Empty off-device.
  static Future<String> deviceLabel() async {
    try {
      final raw = await _channel.invokeMethod<String>('getDeviceName');
      return raw?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<int> sdkInt() async {
    try {
      return await _channel.invokeMethod<int>('getSdkInt') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Android `Build.MANUFACTURER`. Empty off-device.
  static Future<String> manufacturer() async {
    try {
      final raw = await _channel.invokeMethod<String>('getManufacturer');
      return raw?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<bool> isOneDropInstalled() async {
    try {
      return await _channel.invokeMethod<bool>('isOneDropInstalled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<({String id, String name, String host, int port})>>
      listOneDropPeers() async {
    if (!Platform.isAndroid) return const [];
    try {
      final raw =
          await _channel.invokeMethod<List<dynamic>>('listOneDropPeers');
      if (raw == null) return const [];
      return [
        for (final row in raw)
          if (row is Map)
            (
              id: row['id'] as String? ?? '',
              name: row['name'] as String? ?? '',
              host: row['host'] as String? ?? '',
              port: (row['port'] as num?)?.toInt() ?? 0,
            ),
      ].where((row) => row.id.isNotEmpty && row.host.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<List<({String path, String kind})>> takePendingDropImports() async {
    try {
      final raw =
          await _channel.invokeMethod<List<dynamic>>('takePendingDropImports');
      if (raw == null) return const [];
      return [
        for (final row in raw)
          if (row is Map)
            (
              path: row['path'] as String? ?? '',
              kind: row['kind'] as String? ?? 'image',
            ),
      ].where((row) => row.path.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> isMessageMeInstalled() async {
    try {
      return await _channel.invokeMethod<bool>('isMessageMeInstalled') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> shareToMessageMe(List<String> paths) async {
    try {
      await _channel.invokeMethod<void>('shareToMessageMe', {'paths': paths});
    } on PlatformException catch (error) {
      throw StateError(error.message ?? 'Could not open MessageMe');
    }
  }

  static Future<void> shareTextToMessageMe(String text) async {
    try {
      await _channel.invokeMethod<void>('shareTextToMessageMe', {'text': text});
    } on PlatformException catch (error) {
      throw StateError(error.message ?? 'Could not open MessageMe');
    }
  }

  static Future<void> trashUris(List<String> uris, {List<bool>? videos}) {
    _wire();
    return _channel.invokeMethod<void>(
      'trashUris',
      _uriArgs(uris, videos ?? List<bool>.filled(uris.length, false)),
    );
  }

  static Future<void> restoreUris(List<String> uris, {List<bool>? videos}) {
    _wire();
    return _channel.invokeMethod<void>(
      'restoreUris',
      _uriArgs(uris, videos ?? List<bool>.filled(uris.length, false)),
    );
  }

  static Future<void> deleteUris(List<String> uris, {List<bool>? videos}) {
    _wire();
    return _channel.invokeMethod<void>(
      'deleteUris',
      _uriArgs(uris, videos ?? List<bool>.filled(uris.length, false)),
    );
  }

  static Future<void> setFavoriteUris(
    List<String> uris, {
    List<bool>? videos,
    required bool favorite,
  }) async {
    if (!Platform.isAndroid || uris.isEmpty) return;
    _wire();
    try {
      await _channel.invokeMethod<void>('setFavoriteUris', {
        ..._uriArgs(uris, videos ?? List<bool>.filled(uris.length, false)),
        'favorite': favorite,
      });
    } catch (_) {}
  }

  /// Images + Video MediaStore rows. Skips Honor's empty Files table.
  static Future<List<Map<String, dynamic>>> listRecentsMedia() async {
    if (!Platform.isAndroid) return const [];
    _wire();
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listRecentsMedia');
      if (raw == null) return const [];
      return [
        for (final row in raw)
          if (row is Map)
            Map<String, dynamic>.from(row),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<Map<String, dynamic>>> listTrashedMedia() async {
    if (!Platform.isAndroid) return const [];
    _wire();
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listTrashedMedia');
      if (raw == null) return const [];
      return [
        for (final row in raw)
          if (row is Map)
            Map<String, dynamic>.from(row),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// OEM MediaStore thumbnail (same cache the stock gallery uses).
  /// Avoids Glide decoding 4K HEVC frames for every Recents cell.
  static Future<Uint8List?> loadThumbnail({
    required String id,
    required bool video,
    required int size,
  }) async {
    if (!Platform.isAndroid || id.isEmpty) return null;
    try {
      final raw = await _channel.invokeMethod<Uint8List>('loadThumbnail', {
        'id': id,
        'video': video,
        'size': size,
      });
      if (raw == null || raw.isEmpty) return null;
      return raw;
    } catch (_) {
      return null;
    }
  }

  /// MediaStore / OpenableColumns SIZE for a `content://` URI. No file copy.
  static Future<int> mediaStoreSize(String uri) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('mediaStoreSize', {
        'uri': uri,
      });
      if (raw is int) return raw;
      if (raw is num) return raw.toInt();
      return 0;
    } catch (_) {
      return 0;
    }
  }

  /// Stream a `content://` URI into app cache and return the file. Used when
  /// photo_manager cannot yield an absolute path (common for MIUI videos).
  static Future<File?> copyContentUri(String uri, String fileName) async {
    if (!Platform.isAndroid || uri.isEmpty) return null;
    try {
      final path = await _channel.invokeMethod<String>('copyContentUri', {
        'uri': uri,
        'name': fileName,
      });
      if (path == null || path.isEmpty) return null;
      final file = File(path);
      return file.existsSync() ? file : null;
    } catch (_) {
      return null;
    }
  }
}
