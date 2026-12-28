import 'package:material_ui/material_ui.dart';

import 'src/app.dart';
import 'src/list_store.dart';
import 'src/reminders.dart';
import 'src/updates.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await ListStore.load();
  final reminders = Reminders();
  runApp(
    PulseApp(store: store, reminders: reminders, updates: const Updates()),
  );
}
