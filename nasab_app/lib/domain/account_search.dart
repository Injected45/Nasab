import '../data/repositories/family_repository.dart' show UserAccount;
import 'arabic_normalizer.dart';
import 'phone.dart';

/// The search of «إدارة المستخدمين» (owner, 2026-12-24: «بحث برقم او اسم …
/// بحث ذكي بحيث يكون البحث باي اسم او حرف او كلمة»). Every word typed must be
/// found, in any order, as any part of the name or of the phone:
/// - spelling variants match (أ إ آ ا، ة ه، ى ي، ؤ و، ئ ي, the tashkeel);
/// - «عبدالله» finds «عبد الله» and the other way round;
/// - a phone matches however it is written (0925…، 925…، 218925…، +218925…،
///   00218925…, Arabic digits), and so does any part of it;
/// - «بن» and «بنت» between the names may be typed or not.
///
/// The best matches come first: a name that starts with what was typed, then a
/// word of it, then a part of a word.
class AccountSearch {
  AccountSearch(String query) : _words = _fold(query).split(' ').where((w) => w.isNotEmpty).toList();

  final List<String> _words;

  bool get isEmpty => _words.isEmpty;

  /// Typed between the names of a person, but rarely in an account's name.
  static const _joiners = {'بن', 'ابن', 'بنت'};

  /// [users] that match, the best first, in their own order among equals.
  List<UserAccount> apply(List<UserAccount> users) {
    if (isEmpty) return users;
    final scored = [
      for (final (i, u) in users.indexed)
        if (score(u) case final s when s > 0) (u: u, s: s, i: i),
    ]..sort((a, b) => a.s != b.s ? b.s.compareTo(a.s) : a.i.compareTo(b.i));
    return [for (final r in scored) r.u];
  }

  /// How well [u] matches; 0 when one of the words is nowhere in it.
  int score(UserAccount u) {
    final name = _fold(u.name);
    final parts = name.split(' ');
    final joined = name.replaceAll(' ', '');
    final phone = _digits(u.phone);
    final local = _digits(localPhone(u.phone));
    var total = 0;
    for (final w in _words) {
      var s = 0;
      if (name.startsWith(w)) {
        s = 4;
      } else if (parts.any((p) => p.startsWith(w))) {
        s = 3;
      } else if (name.contains(w) || joined.contains(w)) {
        s = 2;
      }
      if (RegExp(r'^\+?[0-9]+$').hasMatch(w)) {
        var d = w.replaceAll('+', '');
        if (d.startsWith('00')) d = d.substring(2);
        if (phone.startsWith(d) || local.startsWith(d)) {
          s = s > 4 ? s : 4;
        } else if (phone.contains(d) || local.contains(d)) {
          s = s > 3 ? s : 3;
        }
      }
      if (s == 0 && !_joiners.contains(w)) return 0;
      total += s;
    }
    return total;
  }

  static String _digits(String s) => s.replaceAll(RegExp('[^0-9]'), '');

  /// One form for comparing: what [normalizeArabic] does, the hamza on its
  /// seat, digits 0-9, small Latin letters.
  static String _fold(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      // Arabic-Indic and Persian digits, as WesternDigitsFormatter.convert.
      b.writeCharCode(r >= 0x0660 && r <= 0x0669 ? r - 0x0660 + 0x30 : r >= 0x06F0 && r <= 0x06F9 ? r - 0x06F0 + 0x30 : r);
    }
    return normalizeArabic(
      b.toString().replaceAll('ؤ', 'و').replaceAll('ئ', 'ي').replaceAll('ء', '').replaceAll(RegExp('[،,.؛;]'), ' '),
    ).toLowerCase();
  }
}

/// The lists of «إدارة المستخدمين» (owner, 2026-12-24):
/// - the activated accounts, the oldest activation first and the newest last;
/// - those that have not entered the app yet, in the order they were registered;
/// - the stopped ones («موقوف»), in a list of their own: a stopped account
///   cannot sign in, so it never waits to be activated.
///
/// An account's number is its place in its own list, so a search keeps it.
class AccountSections {
  AccountSections._(this.activated, this.waiting, this.stopped)
    : _numbers = {
        for (final list in [activated, waiting, stopped])
          for (final (i, u) in list.indexed) u.id: i + 1,
      };

  factory AccountSections.of(List<UserAccount> users) {
    // Activated first, the oldest activation on top; then by registration (a
    // local id, added offline, last).
    int order(UserAccount a, UserAccount b) => switch ((a.activatedAt, b.activatedAt)) {
      (final x?, final y?) when x != y => x.compareTo(y),
      (_?, null) => -1,
      (null, _?) => 1,
      _ => a.id.compareTo(b.id),
    };
    final stopped = [for (final u in users) if (!u.isActive) u]..sort(order);
    final activated = [for (final u in users) if (u.isActive && u.activatedAt != null) u]..sort(order);
    final waiting = [for (final u in users) if (u.isActive && u.activatedAt == null) u]..sort(order);
    return AccountSections._(activated, waiting, stopped);
  }

  final List<UserAccount> activated;
  final List<UserAccount> waiting;
  final List<UserAccount> stopped;
  final Map<int, int> _numbers;

  int numberOf(UserAccount u) => _numbers[u.id] ?? 0;
}
