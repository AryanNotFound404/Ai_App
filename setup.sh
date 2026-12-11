#!/usr/bin/env bash
# Run once, on a machine with Flutter installed and internet access.
set -euo pipefail
cd "$(dirname "$0")"

# 1. Generate the Android scaffolding around the existing lib/ and pubspec.yaml
flutter create --platforms=android --org com.offline.bookindexer --project-name offline_book_indexer .

# 2. Download offline OCR models (tessdata_fast)
mkdir -p assets/tessdata
for L in urd hin eng; do
  curl -L --fail -o "assets/tessdata/$L.traineddata" \
    "https://github.com/tesseract-ocr/tessdata_fast/raw/main/$L.traineddata"
done
ls -lh assets/tessdata

# 3. Android config: minSdk 24, permissions, app label
python3 - <<'PY'
import re, pathlib
for name in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    p = pathlib.Path(name)
    if not p.exists(): continue
    s = p.read_text()
    s = re.sub(r"minSdk(Version)?\s*=\s*flutter\.minSdkVersion", "minSdk = 24" if name.endswith("kts") else "minSdkVersion 24", s)
    s = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", s)
    p.write_text(s)
    print("patched", name)

m = pathlib.Path("android/app/src/main/AndroidManifest.xml")
s = m.read_text()
perms = '''    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" android:maxSdkVersion="32"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
'''
if "READ_MEDIA_IMAGES" not in s:
    s = s.replace("<application", perms + "    <application", 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="Book Indexer"', s, count=1)
m.write_text(s)
print("patched manifest")
PY

flutter pub get
echo "Done. Build with:  flutter build apk --release --split-per-abi"
