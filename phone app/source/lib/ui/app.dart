import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app_model.dart';
import 'history_page.dart';
import 'sentences_page.dart';
import 'talk_page.dart';
import 'theme.dart';

class SignovaApp extends StatelessWidget {
  const SignovaApp({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Signova',
    debugShowCheckedModeBanner: false,
    theme: signovaTheme(),
    home: HomePage(model: model),
  );
}

/// The three main screens with the bar at the bottom.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.model});
  final AppModel model;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: SignovaColors.surface,
      ),
      child: Scaffold(
        body: ListenableBuilder(
          listenable: model,
          builder: (context, _) => switch (_page) {
            0 => TalkPage(model: model),
            1 => HistoryPage(model: model),
            _ => SentencesPage(model: model),
          },
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _page,
          onDestinationSelected: (page) => setState(() => _page = page),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.sign_language_outlined),
              selectedIcon: Icon(Icons.sign_language),
              label: 'Talk',
            ),
            NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history),
              label: 'History',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books),
              label: 'Sentences',
            ),
          ],
        ),
      ),
    );
  }
}

/// A short message at the bottom, with a way to take the action back.
void showUndo(BuildContext context, String text, VoidCallback undo) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: 'Undo', onPressed: undo),
      ),
    );
}

void showNote(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
}
