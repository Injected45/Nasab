import 'dart:convert';
import 'dart:io';

import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

/// The real family tree, read from the backend's seed file (the one
/// `php artisan migrate:fresh --seed` loads). Tests audit it as data.
class RealTree {
  const RealTree({
    required this.persons,
    required this.marriages,
    required this.events,
    required this.selectedId,
  });

  /// Relative to the app package (flutter test runs there).
  static const path = '../backend/database/data/prophet_family.json';

  final List<Person> persons;
  final List<Marriage> marriages;
  final List<FamilyEvent> events;
  final int selectedId;

  static RealTree load() => parse(File(path).readAsStringSync());

  static RealTree parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        ((j[k] as List?) ?? const []).map((e) => f(e as Map<String, dynamic>)).toList();
    return RealTree(
      persons: list('persons', Person.fromJson),
      marriages: list('marriages', Marriage.fromJson),
      // Seed events use the server shape; the app's fixtures don't need them.
      events: const [],
      selectedId: (j['selectedId'] as int?) ?? 66,
    );
  }
}
