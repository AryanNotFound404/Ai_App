import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'db.dart';
import 'indexer.dart';
import 'main.dart';

bool _isRtl(String s) => RegExp(r'[\u0590-\u08FF]').hasMatch(s);

/// Turns FTS snippet markers [[word]] into highlighted spans.
Widget highlighted(String s, {double size = 15}) {
  final spans = <InlineSpan>[];
  var last = 0;
  for (final m in RegExp(r'\[\[(.*?)\]\]', dotAll: true).allMatches(s)) {
    if (m.start > last) spans.add(TextSpan(text: s.substring(last, m.start)));
    spans.add(TextSpan(
        text: m.group(1),
        style: const TextStyle(backgroundColor: Color(0x99FACC15), color: Colors.white, fontWeight: FontWeight.w700)));
    last = m.end;
  }
  if (last < s.length) spans.add(TextSpan(text: s.substring(last)));
  final rtl = _isRtl(s);
  return Text.rich(TextSpan(children: spans),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: rtl ? TextAlign.right : TextAlign.left,
      style: TextStyle(fontSize: size + (rtl ? 2 : 0), height: 1.6));
}

class ChatScreen extends StatefulWidget {
  final int projectId;
  final String name;
  const ChatScreen({super.key, required this.projectId, required this.name});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  List<Msg> _msgs = [];
  bool _busy = false;
  late final ValueNotifier<IndexProgress?> _prog;

  int get _pid => widget.projectId;

  @override
  void initState() {
    super.initState();
    _prog = Indexer.instance.progressOf(_pid);
    _prog.addListener(_onProgress);
    _load();
    Indexer.instance.run(_pid); // idempotent: resumes any pending pages
  }

  @override
  void dispose() {
    _prog.removeListener(_onProgress);
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onProgress() {
    if (!mounted) return;
    if (_prog.value == null) {
      _load();
    } else {
      setState(() {});
    }
  }

  Future<void> _load() async {
    final m = await AppDb.I.messages(_pid);
    if (!mounted) return;
    setState(() => _msgs = m);
    _toBottom();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent + 200,
              duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  Future<void> _sendText() async {
    final t = _ctrl.text.trim();
    if (t.isEmpty || _busy) return;
    _ctrl.clear();
    await AppDb.I.addMessage(_pid, 'user', t);
    await _load();
    await _answer(t, fromPhoto: false);
  }

  Future<void> _sendPhoto(ImageSource source) async {
    if (_busy) return;
    final x = await ImagePicker().pickImage(source: source);
    if (x == null) return;
    setState(() => _busy = true);
    String q = '';
    String dst = x.path;
    try {
      dst = p.join(AppDb.I.projectDir(_pid), 'q_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await compute(resizeJob, [x.path, dst, '1600']);
      await AppDb.I.addMessage(_pid, 'user', '', imagePath: dst);
      await _load();
      q = await ocrRead(dst);
    } catch (e) {
      debugPrint('Query OCR failed: $e');
    }
    await _answer(q, fromPhoto: true);
  }

  Future<void> _answer(String q, {required bool fromPhoto}) async {
    setState(() => _busy = true);
    _toBottom();
    final matches = await AppDb.I.search(_pid, q, limit: 3);
    final prog = _prog.value;
    final note = prog != null
        ? '\n\nIndexing is still running (${prog.done}/${prog.total} pages), so results may be incomplete.'
        : '';
    String body;
    if (fromPhoto && q.trim().isEmpty) {
      body = "I couldn't read any text in that photo. Try a sharper, closer picture.";
    } else if (matches.isEmpty) {
      body = 'No matching pages found for those words.';
    } else {
      final others = matches.skip(1).map((m) => m.pageNumber).toList();
      body = 'Best match: page ${matches.first.pageNumber}'
          '${others.isEmpty ? '' : ' (also pages ${others.join(', ')})'}.';
    }
    await AppDb.I.addMessage(_pid, 'bot', body + note,
        queryText: fromPhoto && q.trim().isNotEmpty ? q.trim() : null, matches: matches);
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final prog = _prog.value;
    final extra = (prog != null ? 1 : 0) + (_busy ? 1 : 0);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(widget.name, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Leave'),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.all(12),
            itemCount: _msgs.length + extra,
            itemBuilder: (_, i) {
              if (i < _msgs.length) return _Bubble(msg: _msgs[i]);
              if (prog != null && i == _msgs.length) {
                return _Plain(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Analyzing pages offline: ${prog.done}/${prog.total}...'),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: prog.total == 0 ? null : prog.done / prog.total),
                ]));
              }
              return const _Plain(child: Text('Searching...'));
            },
          ),
        ),
        _inputBar(),
      ]),
    );
  }

  Widget _inputBar() => SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          color: kSurface,
          child: Row(children: [
            IconButton(icon: const Icon(Icons.photo_camera_outlined), onPressed: () => _sendPhoto(ImageSource.camera)),
            IconButton(icon: const Icon(Icons.photo_library_outlined), onPressed: () => _sendPhoto(ImageSource.gallery)),
            Expanded(
              child: TextField(
                controller: _ctrl,
                minLines: 1,
                maxLines: 4,
                onSubmitted: (_) => _sendText(),
                decoration: InputDecoration(
                  hintText: 'Type a word, question or paragraph...',
                  filled: true,
                  fillColor: kBg,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                ),
              ),
            ),
            IconButton(icon: const Icon(Icons.send_rounded, color: kAccent), onPressed: _sendText),
          ]),
        ),
      );
}

class _Plain extends StatelessWidget {
  final Widget child;
  const _Plain({required this.child});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
          decoration: BoxDecoration(color: kSurface, borderRadius: BorderRadius.circular(16)),
          child: child,
        ),
      );
}

class _Bubble extends StatelessWidget {
  final Msg msg;
  const _Bubble({required this.msg});

  @override
  Widget build(BuildContext context) {
    final user = msg.role == 'user';
    final w = MediaQuery.of(context).size.width;
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        constraints: BoxConstraints(maxWidth: w * 0.85),
        decoration: BoxDecoration(
          color: user ? kAccent : kSurface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (msg.imagePath != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: GestureDetector(
                onTap: () => _openViewer(context, msg.imagePath!, 'Your photo'),
                child: Image.file(File(msg.imagePath!), width: w * 0.6, cacheWidth: 600, fit: BoxFit.cover),
              ),
            ),
          if (msg.text.isNotEmpty) Text(msg.text, style: const TextStyle(height: 1.4)),
          if (msg.queryText != null) ...[
            const SizedBox(height: 10),
            const Text('Read from your photo:', style: TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: kBg, borderRadius: BorderRadius.circular(8)),
              child: Text(msg.queryText!,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  textDirection: _isRtl(msg.queryText!) ? TextDirection.rtl : TextDirection.ltr),
            ),
          ],
          for (final m in msg.matches) ...[
            const SizedBox(height: 12),
            Text('Page ${m.pageNumber}', style: const TextStyle(color: kAccent, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            highlighted(m.snippet),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: () => _openViewer(context, m.path, 'Page ${m.pageNumber}'),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(m.path), width: double.infinity, height: 180, cacheWidth: 800, fit: BoxFit.cover, alignment: Alignment.topCenter),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  void _openViewer(BuildContext context, String path, String title) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => _FullImage(path: path, title: title)));
}

class _FullImage extends StatelessWidget {
  final String path, title;
  const _FullImage({required this.path, required this.title});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, title: Text(title)),
        body: InteractiveViewer(
          minScale: 1,
          maxScale: 8,
          child: Center(child: Image.file(File(path))),
        ),
      );
}
