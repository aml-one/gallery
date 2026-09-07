import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/album_share_encode.dart';

enum MediaFilter { all, photos, videos }

enum DropAcceptMode { ask, known, everyone }

class GalleryPrefs {
  GalleryPrefs._();

  static const _columnsKey = 'grid_columns';
  static const _dropKey = 'drop_accept';
  static const _filterKey = 'media_filter';
  static const _peerIdKey = 'drop_peer_id';
  static const _knownKey = 'drop_known';
  static const _displayNameKey = 'drop_display_name';
  static const _albumShareQualityKey = 'album_share_quality';
  static const _listenKey = 'drop_listen_background';
  static const _airGrabKey = 'drop_air_grab';

  static SharedPreferences? _prefs;

  static Future<void> ensure() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  static void resetForTest() {
    _prefs = null;
  }

  static int get columns {
    final value = _prefs?.getInt(_columnsKey) ?? 3;
    return value.clamp(2, 6);
  }

  static Future<void> setColumns(int value) async {
    await ensure();
    await _prefs!.setInt(_columnsKey, value.clamp(2, 6));
  }

  /// Pinch-out (scale > 1) enlarges thumbs → fewer columns.
  static int columnsForPinch(double base, double scale) {
    final safe = scale <= 0 ? 1.0 : scale;
    return (base / safe).round().clamp(2, 6);
  }

  static MediaFilter get filter {
    switch (_prefs?.getString(_filterKey)) {
      case 'photos':
        return MediaFilter.photos;
      case 'videos':
        return MediaFilter.videos;
      default:
        return MediaFilter.all;
    }
  }

  static Future<void> setFilter(MediaFilter value) async {
    await ensure();
    await _prefs!.setString(_filterKey, value.name);
  }

  static DropAcceptMode get dropAcceptMode {
    switch (_prefs?.getString(_dropKey)) {
      case 'known':
        return DropAcceptMode.known;
      case 'everyone':
        return DropAcceptMode.everyone;
      default:
        return DropAcceptMode.ask;
    }
  }

  static bool autoAccepts(String peerId) {
    switch (dropAcceptMode) {
      case DropAcceptMode.everyone:
        return true;
      case DropAcceptMode.known:
        return isKnownPeer(peerId);
      case DropAcceptMode.ask:
        return false;
    }
  }

  /// Tap sends still follow Ask / Known / Everyone. Air grab is its own opt-in.
  static bool shouldAutoAccept({
    required String peerId,
    required bool airGrab,
  }) {
    if (airGrab && airGrabEnabled) return true;
    return autoAccepts(peerId);
  }

  static bool get airGrabEnabled => _prefs?.getBool(_airGrabKey) ?? false;

  static bool get airGrabOff => !airGrabEnabled;

  static Future<void> setAirGrabEnabled(bool value) async {
    await ensure();
    await _prefs!.setBool(_airGrabKey, value);
  }

  static Future<void> setAirGrabOff(bool off) => setAirGrabEnabled(!off);

  static Future<void> setDropAcceptMode(DropAcceptMode value) async {
    await ensure();
    await _prefs!.setString(_dropKey, value.name);
  }

  /// Android foreground service so OneDrop still accepts while Gallery is closed.
  static bool get listenInBackground {
    return _prefs?.getBool(_listenKey) ?? true;
  }

  static Future<void> setListenInBackground(bool value) async {
    await ensure();
    await _prefs!.setBool(_listenKey, value);
  }

  static AlbumShareQuality get albumShareQuality {
    return _prefs?.getString(_albumShareQualityKey) == 'sd'
        ? AlbumShareQuality.sd
        : AlbumShareQuality.hq;
  }

  static Future<void> setAlbumShareQuality(AlbumShareQuality value) async {
    await ensure();
    await _prefs!.setString(_albumShareQualityKey, value.name);
  }

  static String get dropPeerId {
    var id = _prefs?.getString(_peerIdKey);
    return id ?? '';
  }

  static Future<String> ensurePeerId() async {
    await ensure();
    var id = _prefs!.getString(_peerIdKey);
    if (id == null || id.isEmpty) {
      id = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
      await _prefs!.setString(_peerIdKey, id);
    }
    return id;
  }

  /// True once the user has named this device for One Drop. The old default
  /// `'Gallery'` was never written to prefs, so existing installs still ask.
  static bool get hasDropDisplayName {
    final raw = _prefs?.getString(_displayNameKey)?.trim();
    return raw != null && raw.isNotEmpty;
  }

  static String get dropDisplayName {
    final raw = _prefs?.getString(_displayNameKey)?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return 'Gallery';
  }

  static Future<void> setDropDisplayName(String name) async {
    await ensure();
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      await _prefs!.remove(_displayNameKey);
      return;
    }
    await _prefs!.setString(_displayNameKey, trimmed);
  }

  static List<DropKnownPeer> get knownPeers {
    final raw = _prefs?.getString(_knownKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map(
            (row) =>
                DropKnownPeer.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static bool isKnownPeer(String peerId) =>
      knownPeers.any((peer) => peer.id == peerId);

  static Future<void> rememberPeer(DropKnownPeer peer) async {
    await ensure();
    final next = [peer, ...knownPeers.where((item) => item.id != peer.id)];
    await _prefs!.setString(
      _knownKey,
      jsonEncode(next.map((item) => item.toJson()).toList()),
    );
  }

  static Future<void> forgetPeer(String peerId) async {
    await ensure();
    final next = knownPeers.where((item) => item.id != peerId).toList();
    await _prefs!.setString(
      _knownKey,
      jsonEncode(next.map((item) => item.toJson()).toList()),
    );
  }
}

class DropKnownPeer {
  const DropKnownPeer({required this.id, required this.name, this.lastAt});

  final String id;
  final String name;
  final DateTime? lastAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lastAt': lastAt?.toIso8601String(),
  };

  static DropKnownPeer fromJson(Map<String, dynamic> json) {
    return DropKnownPeer(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Gallery',
      lastAt: DateTime.tryParse(json['lastAt'] as String? ?? ''),
    );
  }
}
