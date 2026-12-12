import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Project {
  final int id;
  final String name;
  final int total, done;
  Project(this.id, this.name, this.total, this.done);
}

class PageRow {
  final int id, projectId, idx;
  final String src;
  final String? path;
  PageRow(this.id, this.projectId, this.idx, this.src, this.path);
}

class Match {
  final int pageId, pageNumber;
  final String path, snippet;
  Match(this.pageId, this.pageNumber, this.path, this.snippet);
  Map<String, dynamic> toJson() =>
      {'id': pageId, 'n': pageNumber, 'path': path, 'snip': snippet};
  factory Match.fromJson(Map<String, dynamic> j) =>
      Match(j['id'], j['n'], j['path'], j['snip']);
}

class Msg {
  final int id;
  final String role; // 'user' | 'bot'
  final String text;
  final String? imagePath, queryText;
  final List<Match> matches;
  Msg(this.id, this.role, this.text, this.imagePath, this.queryText, this.matches);
}

/// Words used for FTS queries (Urdu, Hindi, English...).
List<String> tokenize(String s) {
  final seen = <String>{};
  for (final m in RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true).allMatches(s)) {
    final t = m.group(0)!;
    if (t.length >= 2) seen.add(t);
    if (seen.length >= 40) break;
  }
  return seen.toList();
}

Future<int> _countQuery(Database db, String sql, List<Object?> args) async {
  final r = await db.rawQuery(sql, args);
  if (r.isEmpty || r.first.values.isEmpty) return 0;
  final v = r.first.values.first;
  return v is int ? v : int.tryParse('$v') ?? 0;
}

class AppDb {
  AppDb._(this.db, this.root);
  static late AppDb I;
  final Database db;
  final String root;

    static String? initError;

  static Future<void> _createSchema(Database db) async {
    await db.execute('CREATE TABLE IF NOT EXISTS projects(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, created_at INTEGER NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS pages(id INTEGER PRIMARY KEY AUTOINCREMENT, project_id INTEGER NOT NULL, idx INTEGER NOT NULL, src TEXT NOT NULL, path TEXT, indexed INTEGER NOT NULL DEFAULT 0)');
    await db.execute('CREATE INDEX IF NOT EXISTS pages_project ON pages(project_id, indexed)');
    await db.execute('CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY AUTOINCREMENT, project_id INTEGER NOT NULL, role TEXT NOT NULL, text TEXT NOT NULL, image_path TEXT, query_text TEXT, matches TEXT, created_at INTEGER NOT NULL)');
    await db.execute("CREATE VIRTUAL TABLE IF NOT EXISTS page_fts USING fts5(text, project_id UNINDEXED, page_id UNINDEXED, tokenize='unicode61')");
  }

  static Future<void> init() async {
    initError = null;
    if (kIsWeb) {
      throw UnsupportedError('Local SQLite storage is not supported on Flutter Web. Test on Android APK/emulator.');
    }
    final dir = await getApplicationDocumentsDirectory();
    final dbPathFile = p.join(dir.path, 'book_indexer.db');
    try {
      final db = await databaseFactory.openDatabase(
        dbPathFile,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => _createSchema(db),
        ),
      );
      I = AppDb._(db, dir.path);
    } catch (e1) {
      try {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        final db = await databaseFactoryFfi.openDatabase(
          dbPathFile,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) => _createSchema(db),
          ),
        );
        I = AppDb._(db, dir.path);
      } catch (e2) {
        initError = 'DB init failed: $e1 | FFI fallback: $e2';
        rethrow;
      }
    }
  }

  String projectDir(int id) {
    final d = Directory(p.join(root, 'projects', '$id'))..createSync(recursive: true);
    return d.path;
  }

  Future<int> createProject(String name) =>
      db.insert('projects', {'name': name, 'created_at': DateTime.now().millisecondsSinceEpoch});

  Future<List<Project>> projects() async {
    final r = await db.rawQuery('''
      SELECT pr.id, pr.name,
        (SELECT COUNT(*) FROM pages WHERE project_id = pr.id) AS total,
        (SELECT COUNT(*) FROM pages WHERE project_id = pr.id AND indexed = 1) AS done
      FROM projects pr ORDER BY pr.id DESC''');
    return r.map((e) => Project(e['id'] as int, e['name'] as String, e['total'] as int, e['done'] as int)).toList();
  }

  Future<void> deleteProject(int id) async {
    await db.transaction((t) async {
      await t.delete('page_fts', where: 'project_id = ?', whereArgs: [id]);
      await t.delete('pages', where: 'project_id = ?', whereArgs: [id]);
      await t.delete('messages', where: 'project_id = ?', whereArgs: [id]);
      await t.delete('projects', where: 'id = ?', whereArgs: [id]);
    });
    final d = Directory(p.join(root, 'projects', '$id'));
    if (d.existsSync()) d.deleteSync(recursive: true);
  }

  Future<void> addPages(int projectId, List<String> srcPaths) async {
    final b = db.batch();
    for (var i = 0; i < srcPaths.length; i++) {
      b.insert('pages', {'project_id': projectId, 'idx': i, 'src': srcPaths[i]});
    }
    await b.commit(noResult: true);
  }

  Future<int> pageCount(int pid) async { final r = await db.rawQuery('SELECT COUNT(*) FROM pages WHERE project_id = ?', [pid]); if (r.isEmpty || r.first.values.isEmpty) return 0; final v = r.first.values.first; return v is int ? v : int.tryParse("$v") ?? 0; }

  Future<int> indexedCount(int pid) async => _countQuery(db, 'SELECT COUNT(*) FROM pages WHERE project_id = ? AND indexed = 1', [pid]);

  Future<List<PageRow>> pendingPages(int pid) async {
    final r = await db.query('pages', where: 'project_id = ? AND indexed = 0', whereArgs: [pid], orderBy: 'idx');
    return r.map((e) => PageRow(e['id'] as int, pid, e['idx'] as int, e['src'] as String, e['path'] as String?)).toList();
  }

  Future<void> setPagePath(int pageId, String path) =>
      db.update('pages', {'path': path}, where: 'id = ?', whereArgs: [pageId]);

  Future<void> markIndexed(PageRow pg, String text) => db.transaction((t) async {
        await t.delete('page_fts', where: 'page_id = ?', whereArgs: [pg.id]);
        if (text.trim().isNotEmpty) {
          await t.insert('page_fts', {'text': text, 'project_id': pg.projectId, 'page_id': pg.id});
        }
        await t.update('pages', {'indexed': 1}, where: 'id = ?', whereArgs: [pg.id]);
      });

  Future<void> addMessage(int pid, String role, String text,
      {String? imagePath, String? queryText, List<Match> matches = const []}) =>
      db.insert('messages', {
        'project_id': pid,
        'role': role,
        'text': text,
        'image_path': imagePath,
        'query_text': queryText,
        'matches': jsonEncode(matches.map((m) => m.toJson()).toList()),
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });

  Future<List<Msg>> messages(int pid) async {
    final r = await db.query('messages', where: 'project_id = ?', whereArgs: [pid], orderBy: 'id');
    return r.map((e) {
      final raw = e['matches'] as String?;
      final ms = raw == null ? <Match>[] : (jsonDecode(raw) as List).map((x) => Match.fromJson(x)).toList();
      return Msg(e['id'] as int, e['role'] as String, e['text'] as String,
          e['image_path'] as String?, e['query_text'] as String?, ms);
    }).toList();
  }

  /// FTS5 + BM25 search. Lower bm25() = better, so ascending order.
  Future<List<Match>> search(int pid, String query, {int limit = 3}) async {
    final tokens = tokenize(query);
    if (tokens.isEmpty) return [];
    final match = tokens.map((t) => '"${t.replaceAll('"', '')}"').join(' OR ');
    final r = await db.rawQuery('''
      SELECT pages.id AS pid, pages.idx AS idx, pages.path AS path,
             bm25(page_fts) AS score,
             snippet(page_fts, 0, '[[', ']]', ' â€¦ ', 48) AS snip
      FROM page_fts JOIN pages ON pages.id = page_fts.page_id
      WHERE page_fts MATCH ? AND page_fts.project_id = ?
      ORDER BY score LIMIT ?''', [match, pid, limit]);
    return r.map((e) => Match(e['pid'] as int, (e['idx'] as int) + 1, e['path'] as String, e['snip'] as String)).toList();
  }
}
