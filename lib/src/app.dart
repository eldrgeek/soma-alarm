import 'package:material_ui/material_ui.dart';

import 'list_page.dart';
import 'list_store.dart';
import 'reminders.dart';
import 'updates.dart';

class PulseApp extends StatelessWidget {
  const PulseApp({
    super.key,
    required this.store,
    this.reminders,
    this.updates,
  });

  final ListStore store;

  /// Null in tests, which have no notification service or network.
  final Reminders? reminders;
  final Updates? updates;

  static ThemeData _theme(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFD4522A),
      brightness: brightness,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Pulse',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    home: ListPage(store: store, reminders: reminders, updates: updates),
  );
}
