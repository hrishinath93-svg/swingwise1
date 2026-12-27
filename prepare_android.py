"""Enable network access in the generated Android app manifest."""
from pathlib import Path

manifest = Path("android/app/src/main/AndroidManifest.xml")
text = manifest.read_text(encoding="utf-8")
permission = '<uses-permission android:name="android.permission.INTERNET" />'
if 'android.permission.INTERNET' not in text:
    text = text.replace('<application', '    ' + permission + '\n    <application', 1)
    manifest.write_text(text, encoding="utf-8")
