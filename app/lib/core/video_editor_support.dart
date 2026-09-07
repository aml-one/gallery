import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'device_channel.dart';

const int kVideoEditorMinAndroidSdk = 31;

bool? _cache;

bool get isVideoEditorSupported {
  if (kIsWeb) return false;
  if (Platform.isIOS || Platform.isMacOS) return true;
  if (!Platform.isAndroid) return false;
  return _cache ?? false;
}

Future<bool> resolveVideoEditorSupported() async {
  if (kIsWeb) return false;
  if (Platform.isIOS || Platform.isMacOS) return true;
  if (!Platform.isAndroid) return false;
  if (_cache != null) return _cache!;
  try {
    final sdk = await DeviceChannel.sdkInt();
    _cache = sdk >= kVideoEditorMinAndroidSdk;
  } on MissingPluginException {
    _cache = false;
  } catch (_) {
    _cache = false;
  }
  return _cache!;
}
