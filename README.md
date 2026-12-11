# Offline Book Indexer (Flutter)

1. Install Flutter (stable) + Android SDK, then run `./setup.sh` (needs internet once).
   It runs `flutter create`, downloads `urd/hin/eng.traineddata` (tessdata_fast) into `assets/tessdata/`,
   sets minSdk 24, adds permissions, and runs `flutter pub get`.
2. `flutter build apk --release --split-per-abi` -> `build/app/outputs/flutter-apk/`
3. After install the app needs no network.

Files: lib/db.dart (SQLite+FTS5), lib/indexer.dart (resize isolate + Tesseract pipeline),
lib/home_screen.dart (projects), lib/chat_screen.dart (chat, photo query, results).
