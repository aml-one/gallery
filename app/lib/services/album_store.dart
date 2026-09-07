import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class UserAlbum {
  UserAlbum({
    required this.id,
    required this.name,
    required this.memberIds,
    this.coverId,
  });

  final String id;
  String name;
  final List<String> memberIds;
  String? coverId;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'memberIds': memberIds,
        'coverId': coverId,
      };

  static UserAlbum fromJson(Map<String, dynamic> json) {
    return UserAlbum(
      id: json['id'] as String,
      name: json['name'] as String,
      memberIds: (json['memberIds'] as List<dynamic>).cast<String>(),
      coverId: json['coverId'] as String?,
    );
  }
}

class AlbumStore {
  AlbumStore._();

  static List<UserAlbum> _albums = [];
  static bool _loaded = false;

  static String normalizeName(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ');

  static bool nameTaken(String name, {String? exceptId}) {
    final key = normalizeName(name).toLowerCase();
    if (key.isEmpty) return false;
    return _albums.any(
      (album) =>
          album.id != exceptId &&
          normalizeName(album.name).toLowerCase() == key,
    );
  }

  static void resetForTest([List<UserAlbum>? albums]) {
    _albums = albums ?? [];
    _loaded = true;
  }

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'albums.json'));
  }

  static Future<List<UserAlbum>> all() async {
    await _ensure();
    return List.unmodifiable(_albums);
  }

  static Future<UserAlbum> create(String name) async {
    await _ensure();
    final trimmed = normalizeName(name);
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'empty');
    }
    if (nameTaken(trimmed)) {
      throw ArgumentError.value(name, 'name', 'already used');
    }
    final album = UserAlbum(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: trimmed,
      memberIds: [],
    );
    _albums = [..._albums, album];
    await _save();
    return album;
  }

  static Future<void> rename(String id, String name) async {
    await _ensure();
    final trimmed = normalizeName(name);
    final album = _albums.where((item) => item.id == id).firstOrNull;
    if (album == null || trimmed.isEmpty) return;
    if (nameTaken(trimmed, exceptId: id)) return;
    album.name = trimmed;
    await _save();
  }

  static Future<void> addMembers(String id, Iterable<String> memberIds) async {
    await _ensure();
    final album = _albums.where((item) => item.id == id).firstOrNull;
    if (album == null) return;
    for (final member in memberIds) {
      if (!album.memberIds.contains(member)) album.memberIds.add(member);
    }
    album.coverId ??= album.memberIds.firstOrNull;
    await _save();
  }

  static Future<void> removeMembers(String id, Iterable<String> memberIds) async {
    await _ensure();
    final album = _albums.where((item) => item.id == id).firstOrNull;
    if (album == null) return;
    album.memberIds.removeWhere(memberIds.contains);
    if (album.coverId != null && !album.memberIds.contains(album.coverId)) {
      album.coverId = album.memberIds.firstOrNull;
    }
    await _save();
  }

  static Future<void> remove(String id) async {
    await _ensure();
    _albums = _albums.where((item) => item.id != id).toList();
    await _save();
  }

  static Future<void> _ensure() async {
    if (_loaded) return;
    final file = await _file();
    if (file.existsSync()) {
      final raw = jsonDecode(file.readAsStringSync()) as List<dynamic>;
      _albums = raw.map((item) => UserAlbum.fromJson(item as Map<String, dynamic>)).toList();
    }
    _loaded = true;
  }

  static Future<void> _save() async {
    final file = await _file();
    await file.writeAsString(
      jsonEncode(_albums.map((item) => item.toJson()).toList()),
    );
  }
}
