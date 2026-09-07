import 'media_item.dart';

class SelectionReport {
  const SelectionReport({
    required this.count,
    required this.photos,
    required this.videos,
    required this.bytes,
  });

  final int count;
  final int photos;
  final int videos;
  final int bytes;

  factory SelectionReport.tally(
    Iterable<GalleryItem> items, {
    int bytes = 0,
  }) {
    var photos = 0;
    var videos = 0;
    var n = 0;
    for (final item in items) {
      n++;
      if (item.isVideo) {
        videos++;
      } else {
        photos++;
      }
    }
    return SelectionReport(
      count: n,
      photos: photos,
      videos: videos,
      bytes: bytes,
    );
  }

  static Future<SelectionReport> measure(List<GalleryItem> items) async {
    var bytes = 0;
    const chunk = 16;
    for (var i = 0; i < items.length; i += chunk) {
      final slice = items.sublist(i, (i + chunk).clamp(0, items.length));
      final sizes = await Future.wait(slice.map((item) => item.byteLength()));
      for (final size in sizes) {
        bytes += size;
      }
    }
    return SelectionReport.tally(items, bytes: bytes);
  }

  String get headline => count == 1 ? '1 item' : '$count items';

  String get mix {
    final parts = <String>[];
    if (photos > 0) {
      parts.add(photos == 1 ? '1 photo' : '$photos photos');
    }
    if (videos > 0) {
      parts.add(videos == 1 ? '1 video' : '$videos videos');
    }
    return parts.join(' · ');
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}
