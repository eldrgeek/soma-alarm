import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'list_store.dart';
import 'reminders.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.store, this.reminders});

  final ListStore store;
  final Reminders? reminders;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _times = <CheckList, TimeOfDay>{};
  final _on = <CheckList, bool>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = widget.reminders;
    if (r == null) return;
    for (final l in CheckList.builtIn) {
      _times[l] = await r.time(l);
      _on[l] = await r.enabled(l);
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickTime(CheckList list) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _times[list]!,
    );
    if (picked == null) return;
    await widget.reminders!.set(list, time: picked);
    await _load();
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.store.exportText()));
    if (mounted) _say('All your lists copied.');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final found = ListStore.parse(data?.text ?? '');
    if (!mounted) return;
    if (found.isEmpty) {
      _say('No lists found. Copy the block of text with your lists first.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace your lists?'),
        content: Text(
          [
            for (final e in found.lists.entries)
              '${e.key.title}: ${widget.store.items(e.key).length} items now, '
                  '${e.value.length} in the copied text.',
            for (final e in found.own.entries)
              '${e.key}: ${e.value.items.length} in the copied text.',
            if (found.people.isNotEmpty)
              'People: ${widget.store.people.length} now, '
                  '${found.people.length} in the copied text.',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final count = await widget.store.importText(data!.text!);
    if (mounted) _say('Loaded $count items.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      children: [
        for (final l in _times.keys)
          SwitchListTile(
            value: _on[l]!,
            onChanged: (v) async {
              await widget.reminders!.set(l, enabled: v);
              await _load();
            },
            title: Text('${l.title} reminder'),
            subtitle: Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _pickTime(l),
                child: Text(_times[l]!.format(context)),
              ),
            ),
          ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.copy),
          title: const Text('Copy my lists'),
          onTap: _copy,
        ),
        ListTile(
          leading: const Icon(Icons.content_paste),
          title: const Text('Paste my lists'),
          subtitle: const Text('Replaces the lists in the copied text'),
          onTap: _paste,
        ),
      ],
    ),
  );
}
