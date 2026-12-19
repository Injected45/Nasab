import 'dart:math';

import '../models/marriage.dart';
import '../models/person.dart';

/// Records saved offline carry an id from here up until the server gives them
/// theirs. Above every real id, so a child added offline sorts last among his
/// brothers, as he will after it is sent.
const kLocalIdBase = 1000000000000;

bool isLocalId(int? id) => id != null && id >= kLocalIdBase;

enum OpKind {
  createPerson,
  updatePerson,
  addMarriage,
  updateMarriage;

  bool get isPerson => this == createPerson || this == updatePerson;
  bool get isCreate => this == createPerson || this == addMarriage;
}

/// One write saved on the device and not yet accepted by the server.
class PendingOp {
  const PendingOp({
    required this.key,
    required this.kind,
    required this.id,
    required this.fields,
    required this.createdAt,
    this.before = const {},
    this.version = 1,
    this.review = false,
    this.attempted = false,
    this.error,
    this.current,
  });

  /// Sent as `Idempotency-Key`: the server applies it at most once.
  final String key;
  final OpKind kind;

  /// The record changed, or the local id of the one being created.
  final int id;

  /// API fields. Ids in them may be local until the record they name is sent.
  final Map<String, dynamic> fields;

  /// What the user saw in the changed fields, to tell a real conflict (someone
  /// changed the same field) from a harmless one (another field changed).
  final Map<String, dynamic> before;
  final int version;

  /// A member's proposal: it goes to central review and is not shown in the tree.
  final bool review;

  /// Sent at least once with no answer, so it may already be in the tree.
  final bool attempted;

  /// Why the server refused it; null while it waits to be sent.
  final String? error;

  /// After a conflict: what the changed fields hold on the server now.
  final Map<String, dynamic>? current;
  final DateTime createdAt;

  bool get refused => error != null;

  static const _references = ['father_id', 'mother_id', 'marriage_id', 'wife_id', 'husband_id'];

  /// Local ids this write needs and that are not its own.
  Iterable<int> get needs => [
    if (!kind.isCreate && isLocalId(id)) id,
    for (final f in _references)
      if (fields[f] is int && isLocalId(fields[f] as int)) fields[f] as int,
  ];

  PendingOp copyWith({
    int? version,
    Map<String, dynamic>? before,
    bool? review,
    bool? attempted,
    String? Function()? error,
    Map<String, dynamic>? Function()? current,
  }) => PendingOp(
    key: key,
    kind: kind,
    id: id,
    fields: fields,
    createdAt: createdAt,
    before: before ?? this.before,
    version: version ?? this.version,
    review: review ?? this.review,
    attempted: attempted ?? this.attempted,
    error: error == null ? this.error : error(),
    current: current == null ? this.current : current(),
  );

  /// The same write after the server gave [local] its [real] id.
  PendingOp _renumbered(int local, int real) {
    Map<String, dynamic> map(Map<String, dynamic> m) => {
      for (final e in m.entries) e.key: _references.contains(e.key) && e.value == local ? real : e.value,
    };
    return PendingOp(
      key: key,
      kind: kind,
      id: id == local ? real : id,
      fields: map(fields),
      createdAt: createdAt,
      before: map(before),
      version: version,
      review: review,
      attempted: attempted,
      error: error,
      current: current,
    );
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'kind': kind.name,
    'id': id,
    'fields': fields,
    'before': before,
    'version': version,
    'review': review,
    'attempted': attempted,
    'error': error,
    'current': current,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory PendingOp.fromJson(Map<String, dynamic> j) => PendingOp(
    key: j['key'] as String,
    kind: OpKind.values.byName(j['kind'] as String),
    id: j['id'] as int,
    fields: (j['fields'] as Map).cast<String, dynamic>(),
    before: (j['before'] as Map? ?? const {}).cast<String, dynamic>(),
    version: j['version'] as int? ?? 1,
    review: j['review'] == true,
    attempted: j['attempted'] == true,
    error: j['error'] as String?,
    current: (j['current'] as Map?)?.cast<String, dynamic>(),
    createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
  );

  /// A random (version 4) UUID.
  static String newKey() {
    final r = Random.secure();
    final b = [for (var i = 0; i < 16; i++) r.nextInt(256)];
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// The writes waiting for a connection, in the order they were made. Pure
/// bookkeeping: `FamilyStore` sends them and saves this on the device.
///
/// They are kept apart from the cached server rows and laid over them for
/// display ([overlay]), so a sync never mixes the two.
class Outbox {
  Outbox();

  final List<PendingOp> _ops = [];
  int _nextLocal = kLocalIdBase;

  List<PendingOp> get ops => List.unmodifiable(_ops);
  bool get isEmpty => _ops.isEmpty;

  /// Still on their way (the refused ones wait for the user instead).
  int get waiting => _ops.where((o) => !o.refused).length;
  int get refused => _ops.where((o) => o.refused).length;

  int allocateId() => _nextLocal++;

  void add(PendingOp op) => _ops.add(op);

  PendingOp? byKey(String key) => _ops.where((o) => o.key == key).firstOrNull;

  /// The next write that can be sent. One that needs a record the server
  /// refused stays behind until the user settles that record.
  PendingOp? get next => _ops.where((o) => !o.refused && o.needs.isEmpty).firstOrNull;

  void replace(PendingOp op) {
    final i = _ops.indexWhere((o) => o.key == op.key);
    if (i >= 0) _ops[i] = op;
  }

  /// [op] is in the tree now, as [id] at [version]: later writes to the same
  /// record follow it to its new id and version.
  void sent(PendingOp op, {required int id, required int version}) {
    _ops.removeWhere((o) => o.key == op.key);
    for (var i = 0; i < _ops.length; i++) {
      var o = _ops[i];
      if (op.id != id) o = o._renumbered(op.id, id);
      if (o.kind.isPerson == op.kind.isPerson && o.id == id && !o.kind.isCreate) o = o.copyWith(version: version);
      _ops[i] = o;
    }
  }

  /// [op] went to central review instead of the tree, so what was added under
  /// a record it creates has nothing to stand on yet.
  void sentForReview(PendingOp op) {
    final stranded = op.kind.isCreate ? _dependents(op.id) : const <String>{};
    _ops.removeWhere((o) => o.key == op.key);
    for (final key in stranded) {
      replace(byKey(key)!.copyWith(error: () => 'أُرسل السجل الأصل للمراجعة المركزية. أعد الإضافة بعد اعتماده.'));
    }
  }

  /// Keys of every write that needs the local record [id], however far down.
  Set<String> _dependents(int id) {
    final keys = <String>{};
    final ids = {id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final o in _ops) {
        if (!o.needs.any(ids.contains) || !keys.add(o.key)) continue;
        if (o.kind.isCreate) ids.add(o.id);
        grew = true;
      }
    }
    return keys;
  }

  /// The writes that go with [key] when it is dropped (itself included).
  Set<String> withDependents(String key) {
    final op = byKey(key);
    if (op == null) return const {};
    return {key, if (op.kind.isCreate) ..._dependents(op.id)};
  }

  void discard(String key) {
    final keys = withDependents(key);
    _ops.removeWhere((o) => keys.contains(o.key));
  }

  /// The write that created the local person [id], if it is still here.
  PendingOp? creationOf(int id) =>
      _ops.where((o) => o.kind == OpKind.createPerson && o.id == id).firstOrNull;

  /// Whether person [id] carries changes that are not in the tree yet.
  bool touchesPerson(int id) => _ops.any((o) => !o.refused && !o.review && o.kind.isPerson && o.id == id);

  /// What was typed on this device for the fields of person [id], newest last.
  /// The private ones are read from here: they are in no cached row.
  Map<String, dynamic> typedFor(int id) => {
    for (final o in _ops)
      if (!o.refused && !o.review && o.kind.isPerson && o.id == id) ...o.fields,
  };

  /// The tree with the waiting writes applied. Refused ones, proposals and
  /// whatever depends on them are left out: the tree shows what is accepted or
  /// still on its way there.
  (Map<int, Person>, Map<int, Marriage>) overlay(Map<int, Person> basePersons, Map<int, Marriage> baseMarriages) {
    final persons = {...basePersons};
    final marriages = {...baseMarriages};
    for (final o in _ops) {
      if (o.refused || o.review) continue;
      if (!o.needs.every((id) => persons.containsKey(id) || marriages.containsKey(id))) continue;
      switch (o.kind) {
        case OpKind.createPerson:
          persons[o.id] = _row({...o.fields, 'id': o.id, 'version': o.version});
        case OpKind.updatePerson:
          final p = persons[o.id];
          if (p != null) persons[o.id] = _row({...p.toApiLite(), ...o.fields});
        case OpKind.addMarriage:
          final husband = o.fields['husband_id'] as int;
          final last = marriages.values
              .where((m) => m.husbandId == husband)
              .fold(0, (n, m) => m.order > n ? m.order : n);
          marriages[o.id] = Marriage.fromApi({...o.fields, 'id': o.id, 'order': last + 1});
        case OpKind.updateMarriage:
          final m = marriages[o.id];
          if (m != null) marriages[o.id] = Marriage.fromApi({...m.toApi(), ...o.fields});
      }
    }
    return (persons, marriages);
  }

  /// A row like the server's: never the phone or the national id, and the
  /// living have no death year or burial place.
  static Person _row(Map<String, dynamic> j) => Person.fromApi({
    ...j,
    'phone': null,
    'national_id': null,
    if ((j['is_alive'] as bool?) ?? true) ...{'death_year': null, 'burial_place': null},
  });

  Map<String, dynamic> toJson() => {
    'next_local': _nextLocal,
    'ops': [for (final o in _ops) o.toJson()],
  };

  void restore(Map<String, dynamic>? j) {
    _ops.clear();
    for (final o in (j?['ops'] as List? ?? const [])) {
      try {
        _ops.add(PendingOp.fromJson((o as Map).cast<String, dynamic>()));
      } catch (_) {
        // One unreadable entry must not keep the app, or the others, closed.
      }
    }
    _nextLocal = max(j?['next_local'] as int? ?? kLocalIdBase, kLocalIdBase);
  }
}
