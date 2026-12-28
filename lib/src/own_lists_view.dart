import 'package:material_ui/material_ui.dart';

import 'list_store.dart';

/// The lists Mike has made, beyond the three built in.
class OwnListsView extends StatelessWidget {
  const OwnListsView({super.key, required this.store, required this.onOpen});

  final ListStore store;
  final void Function(CheckList) onOpen;

  @override
  Widget build(BuildContext context) {
    final lists = store.ownLists;
    if (lists.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Tap + to make a list, such as groceries or packing.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22),
          ),
        ),
      );
    }
    return ListView(
      children: [
        for (final l in lists)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 4,
            ),
            title: Text(l.title, style: const TextStyle(fontSize: 22)),
            subtitle: Text(
              [
                '${store.doneCount(l)} of ${store.items(l).length} done',
                if (l.daily) 'starts fresh every day',
              ].join(' · '),
              style: const TextStyle(fontSize: 16),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onOpen(l),
          ),
      ],
    );
  }
}

/// Asks for a title and whether the list starts fresh daily. Null if cancelled.
Future<({String title, bool daily})?> askForList(
  BuildContext context, {
  CheckList? list,
}) => showDialog(
  context: context,
  builder: (_) => _ListDialog(list: list),
);

Future<bool> confirmDelete(BuildContext context, CheckList list) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${list.title}?'),
        content: const Text('The list and its items will be gone for good.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

class _ListDialog extends StatefulWidget {
  const _ListDialog({this.list});

  final CheckList? list;

  @override
  State<_ListDialog> createState() => _ListDialogState();
}

class _ListDialogState extends State<_ListDialog> {
  late final _title = TextEditingController(text: widget.list?.title);
  late bool _daily = widget.list?.daily ?? false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isNotEmpty) {
      Navigator.pop(context, (title: title, daily: _daily));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.list == null ? 'New list' : 'Change list'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            autofocus: widget.list == null,
            textCapitalization: TextCapitalization.sentences,
            style: const TextStyle(fontSize: 20),
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _daily,
            onChanged: (v) => setState(() => _daily = v),
            title: const Text('Start fresh every day'),
            subtitle: const Text('If off, ticks stay until you clear them'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
