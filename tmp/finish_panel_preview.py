from pathlib import Path

root = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\onedrop')
panel_path = root / 'lib/panel.dart'
panel = panel_path.read_text(encoding='utf-8')

if 'media_quick_preview' not in panel:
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

old_stack = """                const AirGrabOverlay(),
                if (controller.toast != null)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: _Toast(message: controller.toast!),
                  ),"""
new_stack = """                const AirGrabOverlay(),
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
                  ),"""
if old_stack not in panel:
    raise SystemExit('stack missing')
panel = panel.replace(old_stack, new_stack, 1)

old_call = """            child: _QueuedBanner(
              files: pending,
              onClear: controller.clearSend,
              onArm: DropPrefs.airGrabEnabled ? controller.armAirGrab : null,
            ),"""
new_call = """            child: _QueuedBanner(
              files: pending,
              onClear: controller.clearSend,
              onArm: DropPrefs.airGrabEnabled ? controller.armAirGrab : null,
              onPreview: controller.previewPending,
            ),"""
if old_call not in panel:
    raise SystemExit('call missing')
panel = panel.replace(old_call, new_call, 1)

old_cls = """class _QueuedBanner extends StatelessWidget {
  const _QueuedBanner({
    required this.files,
    required this.onClear,
    this.onArm,
  });

  final List<DropOutgoing> files;
  final VoidCallback onClear;
  final VoidCallback? onArm;"""
new_cls = """class _QueuedBanner extends StatelessWidget {
  const _QueuedBanner({
    required this.files,
    required this.onClear,
    this.onArm,
    this.onPreview,
  });

  final List<DropOutgoing> files;
  final VoidCallback onClear;
  final VoidCallback? onArm;
  final VoidCallback? onPreview;"""
if old_cls not in panel:
    raise SystemExit('class missing')
panel = panel.replace(old_cls, new_cls, 1)

old_row = """          Icon(Icons.collections_rounded, size: 16, color: AmlTheme.pink),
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
          ),"""
new_row = """          Expanded(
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
          ),"""
if old_row not in panel:
    i = panel.find('Icons.collections_rounded')
    raise SystemExit('row missing:\n' + repr(panel[i - 40 : i + 350]))
panel = panel.replace(old_row, new_row, 1)

panel_path.write_text(panel, encoding='utf-8')
print('panel ok')

cl = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\changelog\gallery-changelog-v1.0.1')
text = cl.read_text(encoding='utf-8')
line = '[feature] One Drop on Windows opens a quick preview for received photos and videos, with muted autoplay like Gallery'
if line not in text:
    if '## Features\n' not in text:
        raise SystemExit('features header missing')
    cl.write_text(text.replace('## Features\n', '## Features\n' + line + '\n', 1), encoding='utf-8')
    print('changelog ok')
else:
    print('changelog already')
