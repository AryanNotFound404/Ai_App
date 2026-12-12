import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:wechat_assets_picker/wechat_assets_picker.dart';
import 'chat_screen.dart';
import 'db.dart';
import 'main.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Project> _projects = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final l = await AppDb.I.projects();
    if (mounted) setState(() => _projects = l);
  }

  Future<String?> _askName() => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: kSurface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
        builder: (ctx) {
          final c = TextEditingController();
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('New project', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              TextField(
                controller: c,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
                decoration: InputDecoration(
                  hintText: 'Project name (e.g. Urdu Book, Science Notes)',
                  filled: true,
                  fillColor: kBg,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, c.text.trim()),
                  child: const Text('Next: select pages'),
                ),
              ),
            ]),
          );
        },
      );

  Future<void> _newProject() async {
    final name = await _askName();
    if (name == null || name.isEmpty || !mounted) return;
    final assets = await AssetPicker.pickAssets(
      context,
      pickerConfig: const AssetPickerConfig(
        maxAssets: 300,
        requestType: RequestType.image,
        themeColor: kAccent,
      ),
    );
    if (assets == null || assets.isEmpty || !mounted) return;

    showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()));
    final paths = <String>[];
    for (final a in assets) {
      final f = await a.originFile;
      if (f != null) paths.add(f.path);
    }
    if (!mounted) return;
    Navigator.pop(context); // close loader
    if (paths.isEmpty) return;

    final id = await AppDb.I.createProject(name);
    await AppDb.I.addPages(id, paths);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(projectId: id, name: name)));
    _reload();
  }

  Future<void> _confirmDelete(Project p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${p.name}"?'),
        content: const Text('Its pages, index and chat history will be removed from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      await AppDb.I.deleteProject(p.id);
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Book Indexer', style: TextStyle(fontWeight: FontWeight.w700))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 64,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: kAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                onPressed: _newProject,
                icon: const Icon(Icons.add, size: 28),
                label: const Text('Project', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              ),
            ),
          ),
          Expanded(
            child: _projects.isEmpty
                ? const Center(child: Text('No projects yet.\nTap + Project to import book pages.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _projects.length,
                    itemBuilder: (_, i) {
                      final p = _projects[i];
                      final complete = p.done >= p.total;
                      return Card(
                        color: kSurface,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          leading: const CircleAvatar(backgroundColor: kBg, child: Icon(Icons.menu_book_rounded, color: kAccent)),
                          title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(complete ? '${p.total} pages Â· indexed' : '${p.total} pages Â· indexing ${p.done}/${p.total}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(projectId: p.id, name: p.name)));
                            _reload();
                          },
                          onLongPress: () => _confirmDelete(p),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      );
}
