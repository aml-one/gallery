from pathlib import Path
import re

p = Path(r'C:\Users\ambru\source\repos\aml-systems\gallery\onedrop\lib\widgets\media_quick_preview.dart')
t = p.read_text(encoding='utf-8')
t = t.replace('    final ink = AmlTheme.inkOf(context);\n', '')
t = re.sub(
    r"\n\s*// Keep analyzer happy when ink unused on image-only path\.\n\s*Offstage\(child: Text\('\$ink'\)\),",
    '',
    t,
)
t = re.sub(r"\n\s*Offstage\(child: Text\('\$ink'\)\),", '', t)
p.write_text(t, encoding='utf-8')
print('Offstage', 'Offstage' in t)
print('final ink', 'final ink' in t)
