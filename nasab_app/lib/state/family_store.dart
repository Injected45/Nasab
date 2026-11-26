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
  const PendingRequest({required this.id, required this.kind, required this.record, required this.by});
  final int id;
  final RequestKind kind;
  final Person record;
  final String by;

  Map<String, dynamic> toJson() =>
      {'id': id, 'kind': kind.name, 'record': record.toJson(), 'by': by};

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
  FamilyStore._(this._prefs);

  static const storageKey = 'nasab_state_v1';

  final SharedPreferences? _prefs;

  List<Person> _persons = List.of(seedPersons);
  List<Marriage> _marriages = List.of(seedMarriages);
  List<FamilyEvent> _events = List.of(seedEvents);
  List<PendingRequest> _pending = [];
  AppRole _role = AppRole.superAdmin;
  bool _hideSensitiveForMembers = true;
  int _selectedId = 7;
  Genealogy? _genealogy;

  List<Person> get persons => List.unmodifiable(_persons);
  List<Marriage> get marriages => List.unmodifiable(_marriages);
  List<FamilyEvent> get events => List.unmodifiable(_events);
  List<PendingRequest> get pending => List.unmodifiable(_pending);
  AppRole get role => _role;
  bool get hideSensitiveForMembers => _hideSensitiveForMembers;
  int get selectedId => _selectedId;
  Person get selected => genealogy.byId(_selectedId) ?? _persons.first;
  Genealogy get genealogy => _genealogy ??= Genealogy(_persons, _marriages);
  bool get showSensitive => _role.canViewSensitive || !_hideSensitiveForMembers;

  /// In-memory store (no persistence), useful for previews and tests.
  factory FamilyStore.memory() => FamilyStore._(null);

  static FamilyStore load(SharedPreferences prefs) {
    final s = FamilyStore._(prefs);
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
    if (persons.isEmpty) throw const FormatException('empty');
    _persons = persons;
    _marriages = list('marriages', Marriage.fromJson);
    _events = list('events', FamilyEvent.fromJson);
    _pending = list('pending', PendingRequest.fromJson);
    _role = AppRole.values.byName(j['role'] as String);
    _hideSensitiveForMembers = j['hideSensitive'] as bool;
    _selectedId = j['selectedId'] as int;
    if (_persons.every((p) => p.id != _selectedId)) _selectedId = _persons.first.id;
  }

  void _resetFields() {
    _persons = List.of(seedPersons);
    _marriages = List.of(seedMarriages);
    _events = List.of(seedEvents);
    _pending = [];
    _role = AppRole.superAdmin;
    _hideSensitiveForMembers = true;
    _selectedId = 7;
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
      }),
    );
  }

  int _nextId() {
    final ids = [..._persons.map((p) => p.id), ..._pending.map((r) => r.record.id)];
    return ids.fold(0, (m, id) => id > m ? id : m) + 1;
  }

  int _nextRequestId() => _pending.fold(0, (m, r) => r.id > m ? r.id : m) + 1;

  /// Adds [draft] (its id is ignored) directly or as a pending proposal.
  StoreResult addPerson(Person draft) {
    if (draft.firstName.trim().isEmpty) return const StoreResult(false, 'يرجى إدخال الاسم الأول.');
    final father = genealogy.byId(draft.fatherId);
    if (father == null) return const StoreResult(false, 'يرجى اختيار الأب في السلسلة.');
    final check = canAddChild(_role, father, genealogy);
    if (!check.ok) return StoreResult(false, check.reason!);
    final record = draft.copyWith(id: _nextId(), firstName: draft.firstName.trim());
    if (check.direct) {
      _persons = [..._persons, record];
      _selectedId = record.id;
      _commit();
      return const StoreResult(true, 'تمت إضافة الفرد مباشرة واعتماده في الشجرة.');
    }
    _pending = [
      ..._pending,
      PendingRequest(id: _nextRequestId(), kind: RequestKind.add, record: record, by: _role.label),
    ];
    _commit();
    return const StoreResult(true, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');
  }

  StoreResult updatePerson(Person updated) {
    final existing = genealogy.byId(updated.id);
    if (existing == null) return const StoreResult(false, 'السجل غير موجود.');
    if (updated.firstName.trim().isEmpty) return const StoreResult(false, 'يرجى إدخال الاسم الأول.');
    if (updated.fatherId != null && genealogy.isUnder(updated.fatherId!, updated.id)) {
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
      PendingRequest(id: _nextRequestId(), kind: RequestKind.edit, record: updated, by: _role.label),
    ];
    _commit();
    return const StoreResult(true, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');
  }

  StoreResult approve(int requestId) {
    if (!_role.canApprove) return const StoreResult(false, 'الاعتماد متاح للإدارة العليا فقط.');
    final req = _pending.where((r) => r.id == requestId).firstOrNull;
    if (req == null) return const StoreResult(false, 'الطلب غير موجود.');
    _pending = _pending.where((r) => r.id != requestId).toList();
    if (req.kind == RequestKind.add) {
      final record = _persons.any((p) => p.id == req.record.id)
          ? req.record.copyWith(id: _nextId())
          : req.record;
      _persons = [..._persons, record];
    } else {
      _persons = [for (final p in _persons) p.id == req.record.id ? req.record : p];
    }
    _commit();
    return const StoreResult(true, 'تم اعتماد الطلب وإضافته للشجرة.');
  }

  StoreResult reject(int requestId) {
    if (!_role.canApprove) return const StoreResult(false, 'الاعتماد متاح للإدارة العليا فقط.');
    _pending = _pending.where((r) => r.id != requestId).toList();
    _commit();
    return const StoreResult(true, 'تم رفض الطلب.');
  }

  StoreResult merge(int duplicateId, int targetId) {
    if (!_role.canMerge) return const StoreResult(false, 'دمج التكرارات متاح للإدارة العليا فقط.');
    try {
      _persons = mergePersons(_persons, duplicateId: duplicateId, targetId: targetId);
    } on ArgumentError catch (e) {
      return StoreResult(false, e.message as String);
    }
    // Marriages owned by the duplicate now belong to the target.
    _marriages = [
      for (final m in _marriages)
        m.husbandId == duplicateId
            ? Marriage(id: m.id, husbandId: targetId, wifeName: m.wifeName, originType: m.originType, order: m.order)
            : m,
    ];
    if (_selectedId == duplicateId) _selectedId = targetId;
    _commit();
    return const StoreResult(true, 'تم دمج السجل المكرر ونقل كافة التفرعات بنجاح.');
  }

  Marriage addMarriage({required int husbandId, required String wifeName, required String originType}) {
    final id = _marriages.fold(100, (m, e) => e.id > m ? e.id : m) + 1;
    final order = genealogy.marriagesOf(husbandId).length + 1;
    final m = Marriage(id: id, husbandId: husbandId, wifeName: wifeName, originType: originType, order: order);
    _marriages = [..._marriages, m];
    _commit();
    return m;
  }

  void postEvent({required EventType type, required String title, required String details}) {
    final id = _events.fold(0, (m, e) => e.id > m ? e.id : m) + 1;
    _events = [FamilyEvent(id: id, type: type, title: title, details: details, date: 'الآن'), ..._events];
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
    _commit();
  }

  void resetToSeed() {
    _resetFields();
    _commit();
  }
}
