import 'package:flutter/material.dart';
import 'db.dart';
import 'home_screen.dart';

const kBg = Color(0xFF090D16);
const kSurface = Color(0xFF131A2A);
const kAccent = Color(0xFF3B82F6);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.init();
  runApp(const BookIndexerApp());
}

class BookIndexerApp extends StatelessWidget {
  const BookIndexerApp({super.key});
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
        home: const HomeScreen(),
      );
}
