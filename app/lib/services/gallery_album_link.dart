import 'dart:convert';
import 'dart:typed_data';

import '../core/gallery_origin.dart';

class GalleryAlbumLink {
  const GalleryAlbumLink({
    required this.albumId,
    required this.token,
    required this.keyB64,
    this.title,
    this.count,
  });

  final String albumId;
  final String token;
  final String keyB64;
  final String? title;
  final int? count;

  String get shareText {
    final n = (count != null && count! > 0) ? '&n=$count' : '';
    final titleQ = _titleQuery;
    final https = '$kGalleryOrigin/a/$albumId?t=$token$n$titleQ#k=$keyB64';
    final deep =
        'messageme://gallery-album?id=$albumId&t=$token&k=$keyB64$n$titleQ';
    return '$https\n$deep';
  }

  String get _titleQuery {
    final name = title?.trim();
    if (name == null || name.isEmpty) return '';
    return '&title=${Uri.encodeQueryComponent(name)}';
  }

  static GalleryAlbumLink? tryParse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final https = _parseHttps(text);
    if (https != null) return https;
    return _parseDeep(text);
  }

  static GalleryAlbumLink? _parseHttps(String text) {
    final match = RegExp(
      r'https?://[^\s]+/a/([A-Za-z0-9]+)(?:\?[^\s#]*)?(?:#k=([A-Za-z0-9_-]+))?',
    ).firstMatch(text);
    if (match == null) return null;
    final uri = Uri.tryParse(match.group(0)!);
    if (uri == null) return null;
    final token = uri.queryParameters['t'] ?? uri.queryParameters['token'];
    var key = uri.fragment.startsWith('k=')
        ? uri.fragment.substring(2)
        : uri.queryParameters['k'];
    key ??= match.group(2);
    if (token == null || token.isEmpty || key == null || key.isEmpty) {
      return null;
    }
    return GalleryAlbumLink(
      albumId: match.group(1)!,
      token: token,
      keyB64: key,
      title: uri.queryParameters['title'],
      count: int.tryParse(uri.queryParameters['n'] ?? ''),
    );
  }

  static GalleryAlbumLink? _parseDeep(String text) {
    final match = RegExp(
      r'messageme://gallery-album\?[^\s]+',
    ).firstMatch(text);
    if (match == null) return null;
    final uri = Uri.tryParse(match.group(0)!);
    if (uri == null) return null;
    final id = uri.queryParameters['id'];
    final token = uri.queryParameters['t'];
    final key = uri.queryParameters['k'];
    if (id == null || token == null || key == null) return null;
    if (id.isEmpty || token.isEmpty || key.isEmpty) return null;
    return GalleryAlbumLink(
      albumId: id,
      token: token,
      keyB64: key,
      title: uri.queryParameters['title'],
      count: int.tryParse(uri.queryParameters['n'] ?? ''),
    );
  }
}

class SharedAlbumMeta {
  const SharedAlbumMeta({
    required this.id,
    required this.title,
    required this.members,
  });

  final String id;
  final String title;
  final List<SharedAlbumMember> members;

  factory SharedAlbumMeta.fromJson(Map<String, dynamic> json) {
    return SharedAlbumMeta(
      id: json['id'] as String,
      title: json['title'] as String? ?? 'Album',
      members: [
        for (final row in (json['members'] as List? ?? const []))
          SharedAlbumMember.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }
}

class SharedAlbumMember {
  const SharedAlbumMember({
    required this.index,
    required this.kind,
    required this.name,
    required this.mime,
    required this.size,
  });

  final int index;
  final String kind;
  final String name;
  final String mime;
  final int size;

  factory SharedAlbumMember.fromJson(Map<String, dynamic> json) {
    return SharedAlbumMember(
      index: (json['index'] as num).toInt(),
      kind: json['kind'] as String? ?? 'image',
      name: json['name'] as String? ?? 'item',
      mime: json['mime'] as String? ?? 'application/octet-stream',
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

Uint8List? decodeCoverJpeg(String? b64) {
  if (b64 == null || b64.isEmpty) return null;
  try {
    return Uint8List.fromList(base64Decode(b64));
  } catch (_) {
    return null;
  }
}
