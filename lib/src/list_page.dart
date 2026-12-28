import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'list_store.dart';
import 'people_view.dart';
import 'reminders.dart';
import 'settings_page.dart';
import 'shortcuts.dart';

class ListPage extends StatefulWidget {
  const ListPage({super.key, required this.store, this.reminders});

  final ListStore store;
  final Reminders? reminders;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> with WidgetsBindingObserver {
  late DayList _list = widget.store.listForNow;
  bool _people = false;
  bool _editing = false;
  DateTime? _leftAt;

  ListStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startReminders());
  }

  Future<void> _startReminders() async {
    try {
      await widget.reminders?.start(_show);
    } catch (e) {
      debugPrint('Pulse: reminders failed to start: $e');
      if (mounted) _say('Reminders could not be set. The lists still work.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _leftAt = DateTime.now();
    if (state != AppLifecycleState.resumed) return;
    _store.refreshDay();
    // After a real absence, show the list for this time of day. A quick trip
    // to another app comes back to the same place.
    final left = _leftAt;
    if (left != null &&
        DateTime.now().difference(left) > const Duration(hours: 1)) {
      _show(_store.listForNow);
    }
  }

  void _show(DayList list) {
    if (!mounted) return;
    setState(() {
      _list = list;
      _people = false;
      _editing = false;
    });
  }

  void _showPeople() => setState(() {
    _people = true;
    _editing = false;
  });

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), action: action));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final count = await _store.importText(data?.text ?? '');
    if (!mounted) return;
    _say(
      count == 0
          ? 'No lists found. Copy the block of text with your lists first.'
          : 'Loaded $count items.',
    );
  }

  Future<void> _editLabel({CheckItem? item}) async {
    final label = await showDialog<String>(
      context: context,
      builder: (_) => _LabelDialog(initial: item?.label),
    );
    if (label == null) return;
    if (item == null) {
      await _store.add(_list, label);
    } else {
      await _store.rename(_list, item, label);
    }
  }

  Future<void> _remove(CheckItem item) async {
    final list = _list;
    final at = await _store.remove(list, item);
    if (!mounted || at < 0) return;
    _say(
      'Removed "${item.label}"',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _store.insert(list, at, item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Text(
          _store.isEmpty
              ? 'Pulse'
              : _people
              ? 'People'
              : _list.title,
        ),
        actions: [
          if (!_store.isEmpty)
            IconButton(
              icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
              tooltip: _editing ? 'Done editing' : 'Edit list',
              onPressed: () => setState(() => _editing = !_editing),
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    SettingsPage(store: _store, reminders: widget.reminders),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _store.isEmpty
            ? _Empty(onPaste: _paste)
            : _people
            ? PeopleView(store: _store, editing: _editing)
            : _editing
            ? _buildEditor()
            : _buildChecklist(),
      ),
      floatingActionButton: _editing
          ? FloatingActionButton.extended(
              onPressed: () =>
                  _people ? editPerson(context, _store) : _editLabel(),
              icon: const Icon(Icons.add),
              label: Text(_people ? 'Add person' : 'Add item'),
            )
          : null,
      bottomNavigationBar: _store.isEmpty
          ? null
          : NavigationBar(
              selectedIndex: _people ? DayList.values.length : _list.index,
              onDestinationSelected: (i) => i < DayList.values.length
                  ? _show(DayList.values[i])
                  : _showPeople(),
              destinations: [
                for (final l in DayList.values)
                  NavigationDestination(
                    icon: Icon(switch (l) {
                      DayList.wake => Icons.alarm,
                      DayList.am => Icons.wb_sunny_outlined,
                      DayList.pm => Icons.nightlight_outlined,
                    }),
                    label: l.title,
                  ),
                NavigationDestination(
                  icon: Badge.count(
                    count: _store.dueCount,
                    isLabelVisible: _store.dueCount > 0,
                    child: const Icon(Icons.people_outline),
                  ),
                  label: 'People',
                ),
              ],
            ),
    ),
  );

  /// Where a finished list leads, so the next thing is one tap away.
  Widget? _next() => switch (_list) {
    DayList.wake => FilledButton(
      onPressed: () => _show(DayList.am),
      child: const Text('Go to Morning'),
    ),
    DayList.am when _store.dueCount > 0 => FilledButton(
      onPressed: _showPeople,
      child: const Text('Go to People'),
    ),
    _ => null,
  };

  Widget _buildChecklist() {
    final items = _store.items(_list);
    final done = _store.doneCount(_list);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(value: items.isEmpty ? 0 : done / items.length),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                items.isEmpty
                    ? 'Nothing on this list yet. Tap the pencil to add to it.'
                    : done == items.length
                    ? 'All done.'
                    : '$done of ${items.length} done',
                style: theme.textTheme.titleMedium,
              ),
              if (items.isNotEmpty && done == items.length) ?_next(),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey(_list),
            itemCount: items.length,
            itemBuilder: (_, i) => _ItemRow(
              item: items[i],
              tickedAt: _store.tickedAt(items[i]),
              onTap: () {
                unawaited(HapticFeedback.selectionClick());
                unawaited(_store.toggle(items[i]));
              },
              onShortcut: (s) async {
                if (!await s.open() && mounted) {
                  _say('Could not open that app.');
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEditor() {
    final items = _store.items(_list);
    return ReorderableListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      // `to` counts the slot the item is leaving.
      // ignore: deprecated_member_use
      onReorder: (from, to) =>
          _store.move(_list, from, to > from ? to - 1 : to),
      itemBuilder: (_, i) => ListTile(
        key: ValueKey(items[i].id),
        leading: IconButton(
          icon: const Icon(Icons.remove_circle_outline),
          tooltip: 'Remove',
          onPressed: () => _remove(items[i]),
        ),
        title: Text(items[i].label, style: const TextStyle(fontSize: 20)),
        onTap: () => _editLabel(item: items[i]),
        trailing: ReorderableDragStartListener(
          index: i,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.drag_handle),
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.tickedAt,
    required this.onTap,
    required this.onShortcut,
  });

  final CheckItem item;
  final DateTime? tickedAt;
  final VoidCallback onTap;
  final void Function(Shortcut) onShortcut;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final at = tickedAt;
    return Semantics(
      checked: at != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Icon(
                  at != null
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 32,
                  color: at != null ? cs.primary : cs.outline,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 22,
                      color: at != null ? cs.onSurfaceVariant : cs.onSurface,
                    ),
                  ),
                ),
                if (at != null)
                  Text(
                    DateFormat.jm().format(at),
                    style: TextStyle(fontSize: 16, color: cs.onSurfaceVariant),
                  )
                else
                  for (final s in Shortcut.forLabel(item.label))
                    IconButton(
                      icon: Icon(s.icon),
                      tooltip: s.tooltip,
                      onPressed: () => onShortcut(s),
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onPaste});

  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Copy your lists, then tap the button.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onPaste,
            icon: const Icon(Icons.content_paste),
            label: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Paste my lists', style: TextStyle(fontSize: 20)),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LabelDialog extends StatefulWidget {
  const _LabelDialog({this.initial});

  final String? initial;

  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'Add item' : 'Change item'),
    content: TextField(
      controller: _text,
      autofocus: true,
      textCapitalization: TextCapitalization.sentences,
      style: const TextStyle(fontSize: 20),
      onSubmitted: (v) => Navigator.pop(context, v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _text.text),
        child: const Text('Save'),
      ),
    ],
  );
}
