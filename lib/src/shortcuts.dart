import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Something an item can open. Chosen by the words in the item's label, so it
/// keeps working when the lists are edited.
enum Shortcut {
  calendar(Icons.calendar_today, 'Open calendar'),
  alarms(Icons.alarm, 'Open alarms'),
  imUp(Icons.send, 'Send on WhatsApp');

  const Shortcut(this.icon, this.tooltip);
  final IconData icon;
  final String tooltip;

  static const _channel = MethodChannel('org.esr.sidekick/open');

  static List<Shortcut> forLabel(String label) {
    final text = label.toLowerCase().replaceAll('’', "'");
    return [
      if (text.contains('calendar')) calendar,
      if (RegExp(r'\balarms?\b').hasMatch(text)) alarms,
      if (text.contains("i'm up")) imUp,
    ];
  }

  /// Opens the app. For [imUp], WhatsApp asks who to send to and nothing is
  /// sent until the person sends it.
  Future<bool> open() async {
    try {
      return await _channel.invokeMethod<bool>(name) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
