import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'db.dart';

const ocrLanguages = 'urd+hin+eng';

/// Runs in a background isolate via compute(): decode, fix rotation, downscale, save JPEG.
/// args = [srcPath, dstPath, maxSide]
bool resizeJob(List<String> a) {
  final bytes = File(a[0]).readAsBytesSync();
  var im = img.decodeImage(bytes);
  if (im == null) throw Exception('Cannot decode ${a[0]}');
  im = img.bakeOrientation(im);
  final maxSide = int.parse(a[2]);
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height ? img.copyResize(im, width: maxSide) : img.copyResize(im, height: maxSide);
  }
  File(a[1]).writeAsBytesSync(img.encodeJpg(im, quality: 88));
  return true;
}

Future<String> ocrRead(String path) async {
  final t = await FlutterTesseractOcr.extractText(path,
      language: ocrLanguages, args: {'psm': '3', 'preserve_interword_spaces': '1'});
  return t.trim();
}

class IndexProgress {
  final int done, total;
  const IndexProgress(this.done, this.total);
}

/// Singleton: keeps indexing even if the user leaves the chat screen.
/// Tesseract itself runs on a native thread; image decoding runs in a Dart isolate,
/// so the UI thread only receives lightweight progress updates.
class Indexer {
  Indexer._();
  static final instance = Indexer._();
  final _progress = <int, ValueNotifier<IndexProgress?>>{};
  final _running = <int>{};

  ValueNotifier<IndexProgress?> progressOf(int pid) =>
      _progress.putIfAbsent(pid, () => ValueNotifier<IndexProgress?>(null));

  /// Idempotent: indexes whatever pages are still pending (also resumes after app restart).
  Future<void> run(int pid) async {
    if (!_running.add(pid)) return;
    final db = AppDb.I;
    final notifier = progressOf(pid);
    try {
      final pending = await db.pendingPages(pid);
      if (pending.isEmpty) return;
      final total = await db.pageCount(pid);
      var done = total - pending.length;
      notifier.value = IndexProgress(done, total);
      final dir = db.projectDir(pid);
      for (final pg in pending) {
        var text = '';
        try {
          var path = pg.path;
          if (path == null || !File(path).existsSync()) {
            path = p.join(dir, 'page_${pg.idx.toString().padLeft(4, '0')}.jpg');
            await compute(resizeJob, [pg.src, path, '2000']);
            await db.setPagePath(pg.id, path);
          }
          text = await ocrRead(path);
        } catch (e) {
          debugPrint('Page ${pg.idx + 1} failed: $e');
        }
        await db.markIndexed(pg, text);
        done++;
        notifier.value = IndexProgress(done, total);
      }
      await db.addMessage(pid, 'bot', 'Done! All pages indexed offline. Ask anything or send a photo.');
    } finally {
      _running.remove(pid);
      notifier.value = null;
    }
  }
}
