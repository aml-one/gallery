from pathlib import Path

root = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\onedrop')
ctl = (root / 'lib/core/drop_controller.dart').read_text(encoding='utf-8')
i = ctl.find('void _applyBusy')
print(ctl[i : i + 250])
print('has dart io', "import 'dart:io';" in ctl)
for line in ctl.splitlines():
    if '_received' in line and 'StreamSubscription' in line:
        print('sub', line)

media = (root / 'lib/widgets/media_quick_preview.dart').read_text(encoding='utf-8')
print('isVideoPath', media.count('isVideoPath'))
print('muted line', [l for l in media.splitlines() if 'muted' in l][:8])
print('Offstage', 'Offstage' in media)
