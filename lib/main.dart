import 'package:flutter/material.dart';
import 'db.dart';
import 'home_screen.dart';

const kBg = Color(0xFF090D16);
const kSurface = Color(0xFF131A2A);
const kAccent = Color(0xFF3B82F6);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? startupError;
  try {
    await AppDb.init();
  } catch (e, st) {
    startupError = '$e\n$st';
  }
  runApp(BookIndexerApp(startupError: startupError));
}

class BookIndexerApp extends StatelessWidget {
  final String? startupError;
  const BookIndexerApp({super.key, this.startupError});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Book Indexer',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: kAccent, surface: kSurface),
          appBarTheme: const AppBarTheme(backgroundColor: kBg, elevation: 0, centerTitle: false),
          useMaterial3: true,
        ),
        home: startupError != null
            ? Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SingleChildScrollView(
                      child: Text(
                        'Startup Error:\n\n$startupError',
                        style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                      ),
                    ),
                  ),
                ),
              )
            : const HomeScreen(),
      );
}
