from pathlib import Path
import re

root = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\onedrop')

# ---------- drop_service.dart ----------
svc_path = root / 'lib/services/drop_service.dart'
svc = svc_path.read_text(encoding='utf-8')

if 'class DropReceivedBatch' not in svc:
    svc = svc.replace(
        'class DropOutgoing {',
        '''class DropReceivedBatch {
  const DropReceivedBatch({
    required this.message,
    required this.paths,
    required this.peerName,
  });

  final String message;
  final List<String> paths;
  final String peerName;
}

class DropOutgoing {''',
        1,
    )

svc = svc.replace(
    'final received = StreamController<String>.broadcast();',
    'final received = StreamController<DropReceivedBatch>.broadcast();',
    1,
)

if '_savedByOffer' not in svc:
    svc = svc.replace(
        'final received = StreamController<DropReceivedBatch>.broadcast();',
        '''final received = StreamController<DropReceivedBatch>.broadcast();
  final Map<String, List<String>> _savedByOffer = {};''',
        1,
    )

old_save = '''  static Future<void> saveFile(File file, DropFileInfo info) async {
    final dest = await _uniqueDest(info);
    await file.copy(dest.path);
  }'''
new_save = '''  static Future<File> saveFile(File file, DropFileInfo info) async {
    final dest = await _uniqueDest(info);
    await file.copy(dest.path);
    return dest;
  }'''
if old_save not in svc:
    raise SystemExit('saveFile missing')
svc = svc.replace(old_save, new_save, 1)

old_recv = '''    await DropInbox.saveFile(temp, info);
    if (temp.existsSync()) {
      try {
        temp.deleteSync();
      } catch (_) {}
    }
    if (index == offer.files.length - 1) {
      _offers.remove(id);
      _publishReceive(offer, total, total, index, force: true, done: true);
      received.add(
        offer.files.length == 1
            ? 'Received 1 photo from ${offer.peerName}'
            : 'Received ${offer.files.length} photos from ${offer.peerName}',
      );
    } else {
      _publishReceive(
        offer,
        prior + info.size,
        total,
        index + 1,
        force: true,
      );
    }'''
new_recv = '''    final saved = await DropInbox.saveFile(temp, info);
    (_savedByOffer[id] ??= []).add(saved.path);
    if (temp.existsSync()) {
      try {
        temp.deleteSync();
      } catch (_) {}
    }
    if (index == offer.files.length - 1) {
      _offers.remove(id);
      _publishReceive(offer, total, total, index, force: true, done: true);
      final paths = _savedByOffer.remove(id) ?? const <String>[];
      final message = offer.files.length == 1
          ? 'Received 1 photo from ${offer.peerName}'
          : 'Received ${offer.files.length} photos from ${offer.peerName}';
      received.add(
        DropReceivedBatch(
          message: message,
          paths: paths,
          peerName: offer.peerName,
        ),
      );
    } else {
      _publishReceive(
        offer,
        prior + info.size,
        total,
        index + 1,
        force: true,
      );
    }'''
if old_recv not in svc:
    raise SystemExit('recv missing')
svc = svc.replace(old_recv, new_recv, 1)
svc_path.write_text(svc, encoding='utf-8')
print('service ok')

# ---------- drop_controller.dart ----------
ctl_path = root / 'lib/core/drop_controller.dart'
ctl = ctl_path.read_text(encoding='utf-8')
if "import 'dart:io';" not in ctl:
    ctl = ctl.replace("import 'dart:async';\n", "import 'dart:async';\nimport 'dart:io';\n", 1)

ctl = ctl.replace(
    'late final StreamSubscription<String> _received;',
    'late final StreamSubscription<DropReceivedBatch> _received;',
    1,
)

old_listen = '''    _received = DropService.instance.received.stream.listen((message) {
      toast = message;
      incoming = null;
      _applyBusy();
      notifyListeners();
      unawaited(PanelWindow.show(force: true));
      _toastTimer?.cancel();
      _receiveDoneTimer?.cancel();
      _toastTimer = Timer(const Duration(seconds: 4), () {
        toast = null;
        notifyListeners();
      });
      _receiveDoneTimer = Timer(const Duration(milliseconds: 800), () {
        if (receiveProgress?.done != true) return;
        receiveProgress = null;
        _applyBusy();
        notifyListeners();
      });
    });'''
new_listen = '''    _received = DropService.instance.received.stream.listen((batch) {
      toast = batch.message;
      incoming = null;
      _applyBusy();
      if (batch.paths.isNotEmpty) {
        openPreview(batch.paths, title: 'From ${batch.peerName}');
      } else {
        notifyListeners();
        unawaited(PanelWindow.show(force: true));
      }
      _toastTimer?.cancel();
      _receiveDoneTimer?.cancel();
      _toastTimer = Timer(const Duration(seconds: 4), () {
        toast = null;
        notifyListeners();
      });
      _receiveDoneTimer = Timer(const Duration(milliseconds: 800), () {
        if (receiveProgress?.done != true) return;
        receiveProgress = null;
        _applyBusy();
        notifyListeners();
      });
    });'''
if old_listen not in ctl:
    raise SystemExit('listen missing')
ctl = ctl.replace(old_listen, new_listen, 1)

if 'List<String>? previewPaths' not in ctl:
    ctl = ctl.replace(
        '  String? toast;\n  bool settingsOpen = false;',
        '  String? toast;\n  List<String>? previewPaths;\n  String? previewTitle;\n  bool settingsOpen = false;',
        1,
    )

ctl = ctl.replace(
    '    PanelWindow.busy = incoming != null || transferring || receiveProgress != null;',
    '    PanelWindow.busy =\n        incoming != null || transferring || receiveProgress != null || previewPaths != null;',
    1,
)

methods = '''
  void openPreview(List<String> paths, {String? title}) {
    final existing = [
      for (final path in paths)
        if (path.isNotEmpty && File(path).existsSync()) path,
    ];
    if (existing.isEmpty) return;
    previewPaths = existing;
    previewTitle = title;
    settingsOpen = false;
    notifyListeners();
    unawaited(PanelWindow.setPreviewing(true));
    unawaited(PanelWindow.show(force: true));
  }

  void previewPending() {
    openPreview(
      [for (final item in pending) item.file.path],
      title: 'Ready to send',
    );
  }

  void closePreview() {
    if (previewPaths == null) return;
    previewPaths = null;
    previewTitle = null;
    notifyListeners();
    unawaited(PanelWindow.setPreviewing(false));
  }

'''
if 'void openPreview(' not in ctl:
    ctl = ctl.replace('  @override\n  void dispose() {', methods + '  @override\n  void dispose() {', 1)

ctl_path.write_text(ctl, encoding='utf-8')
print('controller ok')

# ---------- panel_window.dart ----------
pw_path = root / 'lib/core/panel_window.dart'
pw = pw_path.read_text(encoding='utf-8')
if 'previewSize' not in pw:
    pw = pw.replace(
        '  static const Size size = Size(370, 425);',
        '  static const Size size = Size(370, 425);\n  static const Size previewSize = Size(440, 620);',
        1,
    )
if 'static bool _previewing' not in pw:
    pw = pw.replace(
        '  static bool _beacon = false;',
        '  static bool _beacon = false;\n  static bool _previewing = false;',
        1,
    )
if 'static Size get activeSize' not in pw:
    pw = pw.replace(
        '  static bool get beacon => _beacon;',
        '  static bool get beacon => _beacon;\n  static Size get activeSize => _previewing ? previewSize : size;',
        1,
    )

old_dock = '''      final x = origin.dx + visible.width - size.width - margin;
      final y = origin.dy > 28
          ? origin.dy + margin
          : origin.dy + visible.height - size.height - margin;
      await windowManager.setBounds(
        Rect.fromLTWH(x, y, size.width, size.height),
      );'''
new_dock = '''      final panel = activeSize;
      final x = origin.dx + visible.width - panel.width - margin;
      final y = origin.dy > 28
          ? origin.dy + margin
          : origin.dy + visible.height - panel.height - margin;
      await windowManager.setBounds(
        Rect.fromLTWH(x, y, panel.width, panel.height),
      );'''
if old_dock not in pw:
    raise SystemExit('dock missing')
pw = pw.replace(old_dock, new_dock, 1)

# Only replace the hideBeacon restore (has setHasShadow before it)
old_restore = '''      await windowManager.setHasShadow(true);
      await windowManager.setMinimumSize(size);
      await windowManager.setMaximumSize(size);
      await dockToClock();'''
new_restore = '''      await windowManager.setHasShadow(true);
      await windowManager.setMinimumSize(activeSize);
      await windowManager.setMaximumSize(activeSize);
      await dockToClock();'''
if old_restore not in pw:
    raise SystemExit('restore missing')
pw = pw.replace(old_restore, new_restore, 1)

if 'static Future<void> setPreviewing' not in pw:
    pw = pw.replace(
        '  static Future<void> show({bool force = false}) async {',
        '''  static Future<void> setPreviewing(bool on) async {
    if (!_desktop || _previewing == on) return;
    _previewing = on;
    final target = activeSize;
    try {
      await windowManager.setMinimumSize(target);
      await windowManager.setMaximumSize(target);
      await dockToClock();
    } catch (_) {}
  }

  static Future<void> show({bool force = false}) async {''',
        1,
    )

pw_path.write_text(pw, encoding='utf-8')
print('panel_window ok')

# ---------- panel.dart ----------
panel_path = root / 'lib/panel.dart'
panel = panel_path.read_text(encoding='utf-8')

if "media_quick_preview.dart" not in panel:
    if "import 'widgets/air_grab_overlay.dart';" in panel:
        panel = panel.replace(
            "import 'widgets/air_grab_overlay.dart';",
            "import 'widgets/air_grab_overlay.dart';\nimport 'widgets/media_quick_preview.dart';",
            1,
        )
    else:
        panel = panel.replace(
            "import 'services/drop_service.dart';",
            "import 'services/drop_service.dart';\nimport 'widgets/media_quick_preview.dart';",
            1,
        )

old_stack = '''                const AirGrabOverlay(),
                if (controller.toast != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: _Toast(message: controller.toast!),
                  ),'''
new_stack = '''                const AirGrabOverlay(),
                if (controller.previewPaths != null)
                  Positioned.fill(
                    child: MediaQuickPreview(
                      paths: controller.previewPaths!,
                      title: controller.previewTitle,
                      onClose: controller.closePreview,
                    ),
                  ),
                if (controller.toast != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: _Toast(message: controller.toast!),
                  ),'''
if old_stack not in panel:
    raise SystemExit('stack missing')
panel = panel.replace(old_stack, new_stack, 1)

old_call = '''            _QueuedBanner(
              files: pending,
              onClear: controller.clearSend,
              onArm: DropPrefs.airGrabEnabled ? controller.armAirGrab : null,
            ),'''
new_call = '''            _QueuedBanner(
              files: pending,
              onClear: controller.clearSend,
              onArm: DropPrefs.airGrabEnabled ? controller.armAirGrab : null,
              onPreview: controller.previewPending,
            ),'''
if old_call not in panel:
    raise SystemExit('queued call missing')
panel = panel.replace(old_call, new_call, 1)

old_cls = '''class _QueuedBanner extends StatelessWidget {
  const _QueuedBanner({
    required this.files,
    required this.onClear,
    this.onArm,
  });

  final List<DropOutgoing> files;
  final VoidCallback onClear;
  final VoidCallback? onArm;'''
new_cls = '''class _QueuedBanner extends StatelessWidget {
  const _QueuedBanner({
    required this.files,
    required this.onClear,
    this.onArm,
    this.onPreview,
  });

  final List<DropOutgoing> files;
  final VoidCallback onClear;
  final VoidCallback? onArm;
  final VoidCallback? onPreview;'''
if old_cls not in panel:
    raise SystemExit('queued class missing')
panel = panel.replace(old_cls, new_cls, 1)

old_row = '''          Icon(Icons.collections_rounded, size: 16, color: AmlTheme.pink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Send ${dropPayloadLabel(photos: photos, videos: videos)}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: AmlTheme.inkOf(context),
              ),
            ),
          ),'''
new_row = '''          Expanded(
            child: InkWell(
              onTap: onPreview,
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Icon(Icons.collections_rounded, size: 16, color: AmlTheme.pink),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Send ${dropPayloadLabel(photos: photos, videos: videos)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: AmlTheme.inkOf(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),'''
if old_row not in panel:
    raise SystemExit('queued row missing')
panel = panel.replace(old_row, new_row, 1)

panel_path.write_text(panel, encoding='utf-8')
print('panel ok')

# ---------- media: drop Offstage hack; keep ink if unused remove ----------
media_path = root / 'lib/widgets/media_quick_preview.dart'
media = media_path.read_text(encoding='utf-8')
media = re.sub(r"\n\s*Offstage\(child: Text\('\$ink'\)\),?\n", '\n', media)
# remove unused locals if present
media = media.replace('    final ink = AmlTheme.inkOf(context);\n', '')
# keep muted if used
media_path.write_text(media, encoding='utf-8')
print('media ok')

# ---------- changelog ----------
cl_path = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\changelog\gallery-changelog-v1.0.1')
cl = cl_path.read_text(encoding='utf-8')
line = '[feature] One Drop on Windows opens a quick preview for received photos and videos, with muted autoplay like Gallery'
if line not in cl:
    cl = cl.replace('## Features\n', f'## Features\n{line}\n', 1)
    cl_path.write_text(cl, encoding='utf-8')
print('changelog ok')
print('DONE')
