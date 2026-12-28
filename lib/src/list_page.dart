import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'list_store.dart';
import 'own_lists_view.dart';
import 'people_view.dart';
import 'reminders.dart';
import 'settings_page.dart';
import 'shortcuts.dart';
import 'updates.dart';

enum _Tab { checklist, people, lists }

enum _ListAction { clear, change, delete }

class ListPage extends StatefulWidget {
  const ListPage({
    super.key,
    required this.store,
    this.reminders,
    this.updates,
  });

  final ListStore store;
  final Reminders? reminders;
  final Updates? updates;

  @override
  State<ListPage> createState() => _ListPageState();
}

class _ListPageState extends State<ListPage> with WidgetsBindingObserver {
  late CheckList _list = widget.store.listForNow;
  _Tab _tab = _Tab.checklist;
  bool _editing = false;
  DateTime? _leftAt;
  DateTime? _checkedAt;
  String? _update;

  ListStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startReminders());
    unawaited(_checkForUpdate());
  }

  Future<void> _startReminders() async {
    try {
      await widget.reminders?.start(_show);
    } catch (e) {
      debugPrint('Pulse: reminders failed to start: $e');
      if (mounted) _say('Reminders could not be set. The lists still work.');
    }
  }

  /// At most once a day. Being offline is not worth a message.
  Future<void> _checkForUpdate() async {
    final last = _checkedAt;
    if (widget.updates == null ||
        last != null &&
            DateTime.now().difference(last) < const Duration(days: 1)) {
      return;
    }
    try {
      final version = await widget.updates!.available();
      _checkedAt = DateTime.now();
      if (mounted) setState(() => _update = version);
    } catch (e) {
      debugPrint('Pulse: update check failed: $e');
    }
  }

  Future<void> _download() async {
    if (!await widget.updates!.download() && mounted) {
      _say('Could not open the browser.');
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
    unawaited(_checkForUpdate());
    // After a real absence, show the list for this time of day. A quick trip
    // to another app comes back to the same place.
    final left = _leftAt;
    if (left != null &&
        DateTime.now().difference(left) > const Duration(hours: 1)) {
      _show(_store.listForNow);
    }
  }

  void _show(CheckList list) {
    if (!mounted) return;
    setState(() {
      _list = list;
      _tab = _Tab.checklist;
      _editing = false;
    });
  }

  void _showTab(_Tab tab) => setState(() {
    _tab = tab;
    _editing = false;
  });

  bool get _inOwnList => _tab == _Tab.checklist && !_list.isBuiltIn;

  Future<void> _add() async {
    switch (_tab) {
      case _Tab.checklist:
        await _editLabel();
      case _Tab.people:
        await editPerson(context, _store);
      case _Tab.lists:
        final made = await askForList(context);
        if (made == null) return;
        _show(await _store.addList(made.title, daily: made.daily));
    }
  }

  Future<void> _listMenu(_ListAction action) async {
    final list = _list;
    switch (action) {
      case _ListAction.change:
        final made = await askForList(context, list: list);
        if (made == null) return;
        final changed = await _store.changeList(
          list,
          title: made.title,
          daily: made.daily,
        );
        if (mounted) setState(() => _list = changed);
      case _ListAction.clear:
        await _store.clearTicks(list);
      case _ListAction.delete:
        if (!await confirmDelete(context, list) || !mounted) return;
        _showTab(_Tab.lists);
        await _store.deleteList(list);
    }
  }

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
    // The phone's back gesture leaves one of Mike's own lists for My lists.
    builder: (context, _) => PopScope(
      canPop: !_inOwnList,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _showTab(_Tab.lists);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _inOwnList
              ? BackButton(onPressed: () => _showTab(_Tab.lists))
              : null,
          title: Text(switch (_tab) {
            _Tab.checklist => _list.title,
            _Tab.people => 'People',
            _Tab.lists => 'My lists',
          }),
          actions: [
            if (_update != null)
              TextButton(onPressed: _download, child: const Text('Update')),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: switch (_tab) {
                _Tab.checklist => 'Add item',
                _Tab.people => 'Add person',
                _Tab.lists => 'New list',
              },
              onPressed: _add,
            ),
            if (_tab != _Tab.lists)
              IconButton(
                icon: Icon(_editing ? Icons.check : Icons.edit_outlined),
                tooltip: _editing ? 'Done editing' : 'Edit list',
                onPressed: () => setState(() => _editing = !_editing),
              ),
            if (_inOwnList)
              PopupMenuButton<_ListAction>(
                tooltip: 'More',
                onSelected: _listMenu,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: _ListAction.clear,
                    child: Text('Clear ticks'),
                  ),
                  PopupMenuItem(
                    value: _ListAction.change,
                    child: Text('Change list'),
                  ),
                  PopupMenuItem(
                    value: _ListAction.delete,
                    child: Text('Delete list'),
                  ),
                ],
              )
            else
              IconButton(
                icon: const Icon(Icons.settings_outlined),
                tooltip: 'Settings',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsPage(
                      store: _store,
                      reminders: widget.reminders,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          child: switch (_tab) {
            _Tab.people => PeopleView(store: _store, editing: _editing),
            _Tab.lists => OwnListsView(store: _store, onOpen: _show),
            _Tab.checklist when _store.isEmpty => _Empty(onPaste: _paste),
            _Tab.checklist when _editing => _buildEditor(),
            _Tab.checklist => _buildChecklist(),
          },
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: switch (_tab) {
            _Tab.checklist when _list.isBuiltIn => CheckList.builtIn.indexOf(
              _list,
            ),
            _Tab.people => 3,
            _ => 4,
          },
          onDestinationSelected: (i) => switch (i) {
            3 => _showTab(_Tab.people),
            4 => _showTab(_Tab.lists),
            _ => _show(CheckList.builtIn[i]),
          },
          destinations: [
            for (final (l, icon) in const [
              (CheckList.wake, Icons.alarm),
              (CheckList.am, Icons.wb_sunny_outlined),
              (CheckList.pm, Icons.nightlight_outlined),
            ])
              NavigationDestination(icon: Icon(icon), label: l.title),
            NavigationDestination(
              icon: Badge.count(
                count: _store.dueCount,
                isLabelVisible: _store.dueCount > 0,
                child: const Icon(Icons.people_outline),
              ),
              label: 'People',
            ),
            const NavigationDestination(
              icon: Icon(Icons.checklist),
              label: 'My lists',
            ),
          ],
        ),
      ),
    ),
  );

  /// Where a finished list leads, so the next thing is one tap away.
  Widget? _next() => switch (_list) {
    CheckList.wake => FilledButton(
      onPressed: () => _show(CheckList.am),
      child: const Text('Go to Morning'),
    ),
    CheckList.am when _store.dueCount > 0 => FilledButton(
      onPressed: () => _showTab(_Tab.people),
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
                    ? 'Nothing on this list yet. Tap + to add to it.'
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
            key: PageStorageKey(_list.id),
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
            'Copy your lists, then tap the button. Or tap + to start by hand.',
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
