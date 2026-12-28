import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'list_store.dart';
import 'person.dart';

/// Everyone to keep in touch with: today's quick hellos, then the people it is
/// time to spend longer with, then those who can wait.
class PeopleView extends StatelessWidget {
  const PeopleView({super.key, required this.store, required this.editing});

  final ListStore store;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    final people = [...store.people]
      ..sort((a, b) {
        final due = store.dueIn(a).compareTo(store.dueIn(b));
        return due != 0 ? due : a.name.compareTo(b.name);
      });
    if (people.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'No one here yet. Tap the pencil, then Add person.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22),
          ),
        ),
      );
    }
    bool hello(Person p) => p.everyDays == 1 && p.minutes == null;
    bool due(Person p) => store.dueIn(p) <= 0;
    final sections = {
      'Say hello today': people.where((p) => due(p) && hello(p)),
      'Time to catch up': people.where((p) => due(p) && !hello(p)),
      'Later': people.where((p) => !due(p)),
    };
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final MapEntry(key: title, value: group) in sections.entries)
          if (group.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            for (final p in group)
              _PersonRow(
                person: p,
                store: store,
                editing: editing,
                key: ValueKey(p.id),
              ),
          ],
      ],
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.person,
    required this.store,
    required this.editing,
  });

  final Person person;
  final ListStore store;
  final bool editing;

  String _details() {
    final since = store.daysSince(person);
    final wait = store.dueIn(person);
    final every = Person.describeDays(person.everyDays);
    return [
      every[0].toUpperCase() + every.substring(1),
      if (person.minutes != null) '${person.minutes} min',
      if (since == 1) 'last yesterday',
      if (since != null && since > 1) 'last $since days ago',
      if (wait > 0) wait == 1 ? 'due tomorrow' : 'due in $wait days',
    ].join(' · ');
  }

  Future<void> _remove(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await store.removePerson(person);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${person.name}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => store.savePerson(person),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final done = store.contactedToday(person);
    return Semantics(
      checked: editing ? null : done,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
        leading: editing
            ? IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: 'Remove',
                onPressed: () => _remove(context),
              )
            : Icon(
                done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 32,
                color: done ? cs.primary : cs.outline,
              ),
        title: Text(
          person.name,
          style: TextStyle(
            fontSize: 22,
            color: done ? cs.onSurfaceVariant : cs.onSurface,
          ),
        ),
        subtitle: Text(_details(), style: const TextStyle(fontSize: 16)),
        onTap: () {
          if (editing) {
            unawaited(editPerson(context, store, person: person));
          } else {
            unawaited(HapticFeedback.selectionClick());
            unawaited(store.toggleContact(person));
          }
        },
      ),
    );
  }
}

/// Adds a person, or changes [person].
Future<void> editPerson(
  BuildContext context,
  ListStore store, {
  Person? person,
}) async {
  final changed = await showDialog<Person>(
    context: context,
    builder: (_) => _PersonDialog(
      person: person ?? Person(id: store.newId(), name: ''),
    ),
  );
  if (changed != null) await store.savePerson(changed);
}

class _PersonDialog extends StatefulWidget {
  const _PersonDialog({required this.person});

  final Person person;

  @override
  State<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends State<_PersonDialog> {
  late final _name = TextEditingController(text: widget.person.name);
  late int _every = widget.person.everyDays;
  late int? _minutes = widget.person.minutes;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
      context,
      Person(
        id: widget.person.id,
        name: name,
        everyDays: _every,
        minutes: _minutes,
        last: widget.person.last,
        before: widget.person.before,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = {1, 2, 3, 7, 14, 30, 90, widget.person.everyDays}.toList()
      ..sort();
    final lengths = {15, 30, 60, ?widget.person.minutes}.toList()..sort();
    return AlertDialog(
      title: Text(widget.person.name.isEmpty ? 'Add person' : 'Change person'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.person.name.isEmpty,
              textCapitalization: TextCapitalization.words,
              style: const TextStyle(fontSize: 20),
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              initialValue: _every,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'How often'),
              items: [
                for (final d in days)
                  DropdownMenuItem(
                    value: d,
                    child: Text(Person.describeDays(d)),
                  ),
              ],
              onChanged: (v) => setState(() => _every = v!),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int?>(
              initialValue: _minutes,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Time to set aside'),
              items: [
                const DropdownMenuItem(child: Text('Quick hello')),
                for (final m in lengths)
                  DropdownMenuItem(value: m, child: Text('$m minutes')),
              ],
              onChanged: (v) => setState(() => _minutes = v),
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
}
