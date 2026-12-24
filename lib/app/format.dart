import '../core/sessions/session.dart';

/// 0:07, 12:08 or 1:02:08.
String clock(Duration d) {
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  if (d.inHours == 0) return '${d.inMinutes}:$s';
  return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:$s';
}

String roughLength(Duration d) => d.inSeconds < 60
    ? '${d.inSeconds} sec'
    : '${(d.inSeconds / 60).round()} min';

/// "Meera", "Meera and Joseph", "Meera, Joseph and Anjali".
String nameList(Iterable<String> names) {
  final all = names.toList();
  if (all.length < 2) return all.join();
  return '${all.sublist(0, all.length - 1).join(', ')} and ${all.last}';
}

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

String _time(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'am' : 'pm'}';
}

String fullDate(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

String dayName(DateTime t, DateTime now) {
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  final year = t.year == now.year ? '' : ' ${t.year}';
  return '${t.day} ${_months[t.month - 1]}$year';
}

extension SessionText on Session {
  String get title => name ?? 'Conversation at ${_time(createdAt)}';
  String get names => people.isEmpty
      ? 'Names were not saved'
      : nameList(people.map((p) => p.name));
}
