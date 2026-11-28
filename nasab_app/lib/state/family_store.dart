import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/seed_data.dart';
import '../domain/genealogy.dart';
import '../domain/permissions.dart';
import '../models/app_role.dart';
import '../models/family_event.dart';
import '../models/marriage.dart';
import '../models/person.dart';

enum RequestKind { add, edit }

class PendingRequest {
  const PendingRequest({
    required this.id,
    required this.kind,
    required this.record,
    required this.by,
  });
  final int id;
  final RequestKind kind;
  final Person record;
  final String by;

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'record': record.toJson(),
    'by': by,
  };

  factory PendingRequest.fromJson(Map<String, dynamic> j) => PendingRequest(
    id: j['id'] as int,
    kind: RequestKind.values.byName(j['kind'] as String),
    record: Person.fromJson(j['record'] as Map<String, dynamic>),
    by: j['by'] as String,
  );
}

class StoreResult {
  const StoreResult(this.ok, this.message);
  final bool ok;
  final String message;
}

/// Single source of truth for the app; persists after every mutation.
class FamilyStore extends ChangeNotifier {
  FamilyStore._(
    this._prefs, {
    List<Person> persons = seedPersons,
    List<Marriage> marriages = seedMarriages,
    List<FamilyEvent> events = seedEvents,
    int selectedId = seedSelectedId,
  }) : _seedPersons = persons,
       _seedMarriages = marriages,
       _seedEvents = events,
       _seedSelectedId = selectedId,
       _persons = List.of(persons),
       _marriages = List.of(marriages),
       _events = List.of(events),
       _selectedId = selectedId;

  static const storageKey = 'nasab_state_v1';

  final SharedPreferences? _prefs;

  final List<Person> _seedPersons;
  final List<Marriage> _seedMarriages;
  final List<FamilyEvent> _seedEvents;
  final int _seedSelectedId;

  List<Person> _persons;
  List<Marriage> _marriages;
  List<FamilyEvent> _events;
  List<PendingRequest> _pending = [];
  AppRole _role = AppRole.superAdmin;
  bool _hideSensitiveForMembers = true;
  int _selectedId;
  bool _pinned = false;
  Genealogy? _genealogy;

  List<Person> get persons => List.unmodifiable(_persons);
  List<Marriage> get marriages => List.unmodifiable(_marriages);
  List<FamilyEvent> get events => List.unmodifiable(_events);
  List<PendingRequest> get pending => List.unmodifiable(_pending);
  AppRole get role => _role;
  bool get hideSensitiveForMembers => _hideSensitiveForMembers;
  int get selectedId => _selectedId;

  /// Whether [id] is the person the user explicitly pinned.
  bool isPinned(int id) => _pinned && _selectedId == id;
  bool get isEmpty => _persons.isEmpty;
  Person? get selected =>
      genealogy.byId(_selectedId) ?? (_persons.isEmpty ? null : _persons.first);
  Genealogy get genealogy => _genealogy ??= Genealogy(_persons, _marriages);
  bool get showSensitive => _role.canViewSensitive || !_hideSensitiveForMembers;

  /// In-memory store (no persistence), useful for previews and tests.
  factory FamilyStore.memory({
    List<Person> persons = seedPersons,
    List<Marriage> marriages = seedMarriages,
    List<FamilyEvent> events = seedEvents,
    int selectedId = seedSelectedId,
  }) => FamilyStore._(
    null,
    persons: persons,
    marriages: marriages,
    events: events,
    selectedId: selectedId,
  );

  static FamilyStore load(
    SharedPreferences prefs, {
    List<Person> persons = seedPersons,
    List<Marriage> marriages = seedMarriages,
    List<FamilyEvent> events = seedEvents,
    int selectedId = seedSelectedId,
  }) {
    final s = FamilyStore._(
      prefs,
      persons: persons,
      marriages: marriages,
      events: events,
      selectedId: selectedId,
    );
    final raw = prefs.getString(storageKey);
    if (raw != null) {
      try {
        s._restore(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {
        s._resetFields();
      }
    }
    return s;
  }

  void _restore(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
        (j[k] as List).map((e) => f(e as Map<String, dynamic>)).toList();
    final persons = list('persons', Person.fromJson);
    _persons = persons;
    _marriages = list('marriages', Marriage.fromJson);
    _events = list('events', FamilyEvent.fromJson);
    _pending = list('pending', PendingRequest.fromJson);
    _role = AppRole.values.byName(j['role'] as String);
    _hideSensitiveForMembers = j['hideSensitive'] as bool;
    _selectedId = j['selectedId'] as int;
    _pinned = (j['pinned'] as bool?) ?? false;
    if (_persons.every((p) => p.id != _selectedId)) {
      _selectedId = _persons.isEmpty ? 0 : _persons.first.id;
    }
  }

  void _resetFields() {
    _persons = List.of(_seedPersons);
    _marriages = List.of(_seedMarriages);
    _events = List.of(_seedEvents);
    _pending = [];
    _role = AppRole.superAdmin;
    _hideSensitiveForMembers = true;
    _selectedId = _seedSelectedId;
    _pinned = false;
  }

  void _commit() {
    _genealogy = null;
    notifyListeners();
    _prefs?.setString(
      storageKey,
      jsonEncode({
        'persons': _persons.map((e) => e.toJson()).toList(),
        'marriages': _marriages.map((e) => e.toJson()).toList(),
        'events': _events.map((e) => e.toJson()).toList(),
        'pending': _pending.map((e) => e.toJson()).toList(),
        'role': _role.name,
        'hideSensitive': _hideSensitiveForMembers,
        'selectedId': _selectedId,
        'pinned': _pinned,
      }),
    );
  }

  int _nextId() {
    final ids = [
      ..._persons.map((p) => p.id),
      ..._pending.map((r) => r.record.id),
    ];
    return ids.fold(0, (m, id) => id > m ? id : m) + 1;
  }

  int _nextRequestId() => _pending.fold(0, (m, r) => r.id > m ? r.id : m) + 1;

  /// A child is entered under one parent. When that parent is a woman she is his
  /// mother, never his «father»: the link moves to [Person.motherId] so that the
  /// nasab and the kinship calculator never call a woman a father.
  Person _parentFix(Person p) {
    final parent = genealogy.byId(p.fatherId);
    if (parent == null || parent.gender != Gender.female) return p;
    return p.copyWith(fatherId: null, motherId: parent.id, marriageId: null);
  }

  /// Adds [draft] (its id is ignored) directly or as a pending proposal.
  StoreResult addPerson(Person draft) {
    draft = _parentFix(draft);
    if (draft.firstName.trim().isEmpty) {
      return const StoreResult(false, 'يرجى إدخال الاسم الأول.');
    }
    // the parent he is entered under: the father, or the mother alone
    final father =
        genealogy.byId(draft.fatherId) ?? genealogy.byId(draft.motherId);
    if (father == null && _persons.isNotEmpty) {
      return const StoreResult(false, 'يرجى اختيار الأب في السلسلة.');
    }
    final check = father == null
        ? (_role == AppRole.superAdmin
              ? const EditDecision.allow(direct: true)
              : const EditDecision.deny(
                  'إضافة الجد الأول من صلاحية المشرف العام فقط.',
                ))
        : canAddChild(_role, father, genealogy);
    if (!check.ok) return StoreResult(false, check.reason!);
    final record = draft.copyWith(
      id: _nextId(),
      firstName: draft.firstName.trim(),
    );
    if (check.direct) {
      _persons = [..._persons, record];
      _selectedId = record.id;
      _commit();
      return const StoreResult(
        true,
        'تمت إضافة الفرد مباشرة واعتماده في الشجرة.',
      );
    }
    _pending = [
      ..._pending,
      PendingRequest(
        id: _nextRequestId(),
        kind: RequestKind.add,
        record: record,
        by: _role.label,
      ),
    ];
    _commit();
    return const StoreResult(
      true,
      'تم إرسال الطلب إلى قائمة الاعتماد المركزي.',
    );
  }

  /// Adds a new father above [childId] (who must have none) and links them.
  /// Used to extend the tree backwards towards the origin; super admin only.
  StoreResult addFatherOf(int childId, String name, {String? nickname}) {
    final child = genealogy.byId(childId);
    if (child == null) return const StoreResult(false, 'السجل غير موجود.');
    if (child.fatherId != null) {
      return const StoreResult(false, 'لهذا الاسم أب مسجل بالفعل.');
    }
    if (_role != AppRole.superAdmin) {
      return const StoreResult(
        false,
        'إضافة الأب الأعلى من صلاحية المشرف العام فقط.',
      );
    }
    final clean = name.trim();
    if (clean.isEmpty) return const StoreResult(false, 'يرجى إدخال الاسم.');
    final father = Person(
      id: _nextId(),
      firstName: clean,
      nickname: nickname,
      isAlive: false,
      stage: child.stage,
    );
    _persons = [
      for (final p in _persons)
        p.id == childId ? p.copyWith(fatherId: father.id) : p,
      father,
    ];
    _selectedId = father.id;
    _commit();
    return StoreResult(
      true,
      'تمت إضافة ${father.firstName} أبًا لـ ${child.firstName}.',
    );
  }

  StoreResult updatePerson(Person updated) {
    updated = _parentFix(updated);
    final existing = genealogy.byId(updated.id);
    if (existing == null) return const StoreResult(false, 'السجل غير موجود.');
    if (updated.firstName.trim().isEmpty) {
      return const StoreResult(false, 'يرجى إدخال الاسم الأول.');
    }
    // neither parent may be one of his own descendants
    final parentId = updated.fatherId ?? updated.motherId;
    if (parentId != null && genealogy.isUnder(parentId, updated.id)) {
      return const StoreResult(false, 'لا يمكن جعل أحد الذرية أباً لجده.');
    }
    final check = canModify(_role, existing, genealogy);
    if (!check.ok) return StoreResult(false, check.reason!);
    if (check.direct) {
      _persons = [for (final p in _persons) p.id == updated.id ? updated : p];
      _commit();
      return const StoreResult(true, 'تم حفظ التعديلات.');
    }
    _pending = [
      ..._pending,
      PendingRequest(
        id: _nextRequestId(),
        kind: RequestKind.edit,
        record: updated,
        by: _role.label,
      ),
    ];
    _commit();
    return const StoreResult(
      true,
      'تم إرسال التعديل إلى قائمة الاعتماد المركزي.',
    );
  }

  StoreResult approve(int requestId) {
    if (!_role.canApprove) {
      return const StoreResult(false, 'الاعتماد متاح للإدارة العليا فقط.');
    }
    final req = _pending.where((r) => r.id == requestId).firstOrNull;
    if (req == null) return const StoreResult(false, 'الطلب غير موجود.');
    _pending = _pending.where((r) => r.id != requestId).toList();
    if (req.kind == RequestKind.add) {
      final record = _persons.any((p) => p.id == req.record.id)
          ? req.record.copyWith(id: _nextId())
          : req.record;
      _persons = [..._persons, record];
    } else {
      _persons = [
        for (final p in _persons) p.id == req.record.id ? req.record : p,
      ];
    }
    _commit();
    return const StoreResult(true, 'تم اعتماد الطلب وإضافته للشجرة.');
  }

  StoreResult reject(int requestId) {
    if (!_role.canApprove) {
      return const StoreResult(false, 'الاعتماد متاح للإدارة العليا فقط.');
    }
    _pending = _pending.where((r) => r.id != requestId).toList();
    _commit();
    return const StoreResult(true, 'تم رفض الطلب.');
  }

  StoreResult merge(int duplicateId, int targetId) {
    if (!_role.canMerge) {
      return const StoreResult(false, 'دمج التكرارات متاح للإدارة العليا فقط.');
    }
    try {
      _persons = mergePersons(
        _persons,
        duplicateId: duplicateId,
        targetId: targetId,
      );
    } on ArgumentError catch (e) {
      return StoreResult(false, e.message as String);
    }
    // Marriages owned by the duplicate now belong to the target.
    _marriages = [
      for (final m in _marriages)
        m.husbandId == duplicateId
            ? Marriage(
                id: m.id,
                husbandId: targetId,
                wifeName: m.wifeName,
                originType: m.originType,
                order: m.order,
                wifeId: m.wifeId,
              )
            : m,
    ];
    if (_selectedId == duplicateId) _selectedId = targetId;
    _commit();
    return const StoreResult(
      true,
      'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.',
    );
  }

  /// Ids of [id] and every descendant beneath it.
  Set<int> branchIds(int id) {
    final ids = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final p in _persons) {
        final under =
            (p.fatherId != null && ids.contains(p.fatherId)) ||
            (p.fatherId == null &&
                p.motherId != null &&
                ids.contains(p.motherId));
        if (under && ids.add(p.id)) {
          grew = true;
        }
      }
    }
    return ids;
  }

  /// Permanently deletes [id] with all its data: descendants, marriages and
  /// pending requests that belong to them. Super admin only.
  StoreResult deletePerson(int id) {
    if (_role != AppRole.superAdmin) {
      return const StoreResult(
        false,
        'حذف الأسماء من صلاحية المشرف العام فقط.',
      );
    }
    if (genealogy.byId(id) == null) {
      return const StoreResult(false, 'السجل غير موجود.');
    }
    final ids = branchIds(id);
    _persons = [
      for (final p in _persons)
        if (!ids.contains(p.id))
          (p.motherId != null && ids.contains(p.motherId))
              ? p.copyWith(motherId: null)
              : p,
    ];
    _marriages = [
      for (final m in _marriages)
        if (!ids.contains(m.husbandId))
          ids.contains(m.wifeId) ? m.withoutWifeLink() : m,
    ];
    _pending = _pending
        .where(
          (r) => !ids.contains(r.record.id) && !ids.contains(r.record.fatherId),
        )
        .toList();
    if (ids.contains(_selectedId)) {
      _selectedId = _persons.isEmpty ? 0 : _persons.first.id;
    }
    _commit();
    return StoreResult(
      true,
      ids.length == 1
          ? 'تم حذف الاسم وكل بياناته.'
          : 'تم حذف الاسم وذريته (${ids.length}) وكل بياناتهم.',
    );
  }

  Marriage addMarriage({
    required int husbandId,
    required String wifeName,
    required String originType,
  }) {
    final id = _marriages.fold(100, (m, e) => e.id > m ? e.id : m) + 1;
    final order = genealogy.marriagesOf(husbandId).length + 1;
    final m = Marriage(
      id: id,
      husbandId: husbandId,
      wifeName: wifeName,
      originType: originType,
      order: order,
    );
    _marriages = [..._marriages, m];
    _commit();
    return m;
  }

  void postEvent({
    required EventType type,
    required String title,
    required String details,
  }) {
    final id = _events.fold(0, (m, e) => e.id > m ? e.id : m) + 1;
    _events = [
      FamilyEvent(
        id: id,
        type: type,
        title: title,
        details: details,
        date: 'الآن',
      ),
      ..._events,
    ];
    _commit();
  }

  void removeEvent(int id) {
    _events = _events.where((e) => e.id != id).toList();
    _commit();
  }

  void setRole(AppRole role) {
    _role = role;
    _commit();
  }

  void toggleHideSensitive() {
    _hideSensitiveForMembers = !_hideSensitiveForMembers;
    _commit();
  }

  void select(int id) {
    if (genealogy.byId(id) == null) return;
    _selectedId = id;
    _pinned = true;
    _commit();
  }

  /// Removes the pin: the selection goes back to the default person.
  void unselect() {
    _pinned = false;
    _selectedId = genealogy.byId(_seedSelectedId) != null
        ? _seedSelectedId
        : (_persons.isEmpty ? 0 : _persons.first.id);
    _commit();
  }

  void resetToSeed() {
    _resetFields();
    _commit();
  }
}
