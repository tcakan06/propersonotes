import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../models/log_entry.dart';

class LogTile extends StatelessWidget {
  final LogEntry entry;
  final bool showDate;

  const LogTile({super.key, required this.entry, this.showDate = false});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color) = switch (entry.level) {
      LogLevel.info => (Icons.info_outline_rounded, cs.primary),
      LogLevel.success => (Icons.check_circle_outline_rounded, Colors.green),
      LogLevel.warning => (Icons.warning_amber_rounded, Colors.orange),
      LogLevel.error => (Icons.error_outline_rounded, cs.error),
    };
    final fmt = DateFormat(showDate ? 'dd.MM.yyyy HH:mm:ss' : 'HH:mm:ss');
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color),
      title: Text(entry.message),
      subtitle: Text(fmt.format(entry.time)),
    );
  }
}
