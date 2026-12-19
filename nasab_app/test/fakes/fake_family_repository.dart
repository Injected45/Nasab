import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';

import '../fixtures/seed_data.dart';

/// In-memory backend for widget/state tests (no I/O, no timers).
class FakeFamilyRepository implements FamilyRepository {
  FakeFamilyRepository({List<Person>? persons, List<Marriage>? marriages})
      : persons = {for (final p in persons ?? seedPersons) p.id: p},
        marriages = {for (final m in marriages ?? seedMarriages) m.id: m};

  final Map<int, Person> persons;
  final Map<int, Marriage> marriages;
  int version = 1;
  final Map<int, int> _personVersion = {};
  final Map<int, int> _marriageVersion = {};
  final List<int> _deleted = [];

  /// Fail the next calls as if offline.
  bool offline = false;

  /// Answer `changes` with 410 (privacy changed → full reload).
  bool gone = false;

  /// Writes queue instead of applying (member behaviour).
  bool queueWrites = false;

  /// Fields the server masks on the person card.
  List<String> maskedOnCard = const [];
  PersonCan can = const PersonCan(update: true, direct: true, addChild: true);

  ApiException? failNextWrite;
  int snapshotCalls = 0;
  int changesCalls = 0;
  final List<Map<String, dynamic>> writes = [];

  /// The next write is applied, but its answer is lost on the way back.
  bool loseNextAnswer = false;

  /// Every write arrives and every answer to one is lost; reading works.
  bool loseAnswers = false;

  /// Called while a write is on its way.
  void Function()? onWrite;

  /// Answers already given, by idempotency key (like the server's middleware).
  final Map<String, Object> answered = {};

  Future<T> _once<T extends Object>(String? key, Future<T> Function() write) async {
    onWrite?.call();
    if (key != null && answered[key] is T) {
      _check();
      if (loseAnswers) throw const ApiException(0, ApiException.connection);
      return answered[key]! as T;
    }
    final answer = await write();
    if (key != null) answered[key] = answer;
    if (loseNextAnswer) {
      loseNextAnswer = false;
      offline = true;
      throw const ApiException(0, ApiException.connection);
    }
    if (loseAnswers) throw const ApiException(0, ApiException.connection);
    return answer;
  }
  List<FamilyEvent> eventList = [
    const FamilyEvent(id: 1, type: EventType.gathering, title: 'لقاء صلة الرحم السنوي', details: 'دعوة', date: 'اليوم', canDelete: true),
  ];
  List<ChangeRequestItem> requests = [];
  bool hideSensitive = true;

  void _check() {
    if (offline) throw const ApiException(0, ApiException.connection);
  }

  /// Simulates another device editing a person.
  void serverEdit(Person p) {
    version++;
    persons[p.id] = p;
    _personVersion[p.id] = version;
  }

  /// Simulates another device editing a marriage.
  void serverEditMarriage(Marriage m) {
    version++;
    marriages[m.id] = m;
    _marriageVersion[m.id] = version;
  }

  void serverDelete(int id) {
    version++;
    persons.remove(id);
    _deleted.add(id);
    _personVersion[id] = version;
  }

  /// A snapshot/delta row as the server sends it (`PersonLiteResource`): the
  /// biography, places and source are there; phone, national id and the
  /// narration are not (they come only with the card). Tests that skip this
  /// step see fields the real app never receives, which is how the Prophet's
  /// foster brothers once vanished without a single test failing.
  static Person _row(Person p) => Person.fromApi(p.toApiLite());

  @override
  Future<TreeSnapshot> snapshot() async {
    _check();
    snapshotCalls++;
    return TreeSnapshot(version: version, persons: persons.values.map(_row).toList(), marriages: marriages.values.toList());
  }

  @override
  Future<TreeDelta> changes(int since) async {
    _check();
    changesCalls++;
    if (gone || since > version) throw const ApiException(410, 'نسخة الشجرة غير معروفة.');
    final changed = _personVersion.entries.where((e) => e.value > since).map((e) => e.key).toSet();
    return TreeDelta(
      version: version,
      persons: [for (final id in changed) if (persons.containsKey(id)) _row(persons[id]!)],
      marriages: [for (final e in _marriageVersion.entries) if (e.value > since) marriages[e.key]!],
      deletedPersons: [for (final id in _deleted) if (changed.contains(id)) id],
    );
  }

  @override
  Future<Person> person(int id) async {
    _check();
    final p = persons[id];
    if (p == null) throw const ApiException(404, 'هذا السجل لم يعد موجوداً (ربما تم دمجه).');
    // The full card: every field, minus what the "server" masks, plus `can`.
    final full = Person.fromApi({
      ...p.toApiLite(),
      ...p.toApiFields(),
      'id': p.id,
      'version': p.version,
      for (final f in maskedOnCard) f: null,
      'masked': maskedOnCard,
      'can': {'update': can.update, 'direct': can.direct, 'add_child': can.addChild, 'reason': can.reason},
    });
    return full.copyWith(audioTitle: p.audioTitle, audioDuration: p.audioDuration, images: p.images);
  }

  Future<WriteResult> _maybeFail() async {
    final f = failNextWrite;
    if (f != null) {
      failNextWrite = null;
      throw f;
    }
    _check();
    return const Queued(0, '');
  }

  @override
  Future<WriteResult> createPerson(Map<String, dynamic> fields, {String? key}) =>
      _once(key, () => _createPerson(fields));

  Future<WriteResult> _createPerson(Map<String, dynamic> fields) async {
    await _maybeFail();
    writes.add({'create': fields});
    if (queueWrites) return const Queued(1, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.');
    final id = persons.keys.fold(0, (m, k) => k > m ? k : m) + 1;
    final p = Person.fromApi({...fields, 'id': id, 'version': 1});
    serverEdit(p);
    return Applied(p, 'تمت إضافة الفرد مباشرة واعتماده في الشجرة.');
  }

  @override
  Future<WriteResult> updatePerson(int id, Map<String, dynamic> fields, int version, {String? key}) =>
      _once(key, () => _updatePerson(id, fields, version));

  /// Answer a stale version with 409, like the server. Off by default: many
  /// tests edit records without caring for versions.
  bool checkVersions = false;

  Future<WriteResult> _updatePerson(int id, Map<String, dynamic> fields, int version) async {
    await _maybeFail();
    if (checkVersions && persons[id]!.version != version) {
      throw const ApiException(409, 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.');
    }
    writes.add({'update': id, 'fields': fields, 'version': version});
    if (queueWrites) return const Queued(2, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');
    final merged = {...persons[id]!.toApiLite(), ...persons[id]!.toApiFields(), ...fields, 'version': version + 1};
    final p = Person.fromApi(merged);
    serverEdit(p);
    return Applied(p, 'تم حفظ التعديلات.');
  }

  @override
  Future<Marriage> addMarriage(int fatherId, String wifeName, {required bool inside, int? wifeId, String? key}) =>
      _once(key, () => _addMarriage(fatherId, wifeName, inside, wifeId));

  Future<Marriage> _addMarriage(int fatherId, String wifeName, bool inside, int? wifeId) async {
    _check();
    final id = marriages.keys.fold(100, (m, k) => k > m ? k : m) + 1;
    final m = Marriage(
      id: id,
      husbandId: fatherId,
      wifeName: wifeName,
      wifeId: wifeId,
      originType: inside ? Marriage.insideLabel : Marriage.outsideLabel,
      order: marriages.values.where((e) => e.husbandId == fatherId).length + 1,
    );
    marriages[id] = m;
    version++;
    return m;
  }

  @override
  Future<Marriage> updateMarriage(int id, Map<String, dynamic> fields, int version, {String? key}) =>
      _once(key, () => _updateMarriage(id, fields, version));

  Future<Marriage> _updateMarriage(int id, Map<String, dynamic> fields, int version) async {
    _check();
    writes.add({'marriage': id, 'fields': fields, 'version': version});
    final m = marriages[id]!;
    if (checkVersions && m.version != version) {
      throw const ApiException(409, 'تم تعديل هذا السجل من مستخدم آخر.');
    }
    final updated = Marriage(
      id: m.id,
      husbandId: m.husbandId,
      wifeName: fields['wife_name'] as String? ?? m.wifeName,
      wifeId: fields.containsKey('wife_id') ? fields['wife_id'] as int? : m.wifeId,
      originType: m.originType,
      order: m.order,
      version: m.version + 1,
    );
    marriages[id] = updated;
    this.version++;
    return updated;
  }

  @override
  Future<WriteResult> addFatherOf(int childId, String name, {String? nickname}) async {
    _check();
    final id = persons.keys.fold(0, (m, k) => k > m ? k : m) + 1;
    final father = Person(id: id, firstName: name, nickname: nickname, isAlive: false, stage: persons[childId]!.stage);
    serverEdit(father);
    serverEdit(persons[childId]!.copyWith(fatherId: id));
    return Applied(father, 'تمت إضافة ${father.firstName} أبًا لـ ${persons[childId]!.firstName}.');
  }

  @override
  Future<String> deletePerson(int id) async {
    _check();
    final ids = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final p in persons.values) {
        if (p.fatherId != null && ids.contains(p.fatherId) && ids.add(p.id)) grew = true;
      }
    }
    for (final i in ids) {
      serverDelete(i);
    }
    return ids.length == 1 ? 'تم حذف الاسم وكل بياناته.' : 'تم حذف الاسم وذريته (${ids.length}) وكل بياناتهم.';
  }

  @override
  Future<Person> uploadNarration(int personId, List<int> bytes, String filename, String title,
      {int? durationSec, void Function(double progress)? onProgress}) async {
    _check();
    onProgress?.call(1);
    final p = persons[personId]!.copyWith(audioTitle: title, audioDuration: '01:00', hasNarration: true);
    serverEdit(p);
    return p;
  }

  @override
  Future<Person> deleteNarration(int personId) async {
    final p = persons[personId]!.copyWith(audioTitle: null, audioDuration: null, hasNarration: false);
    serverEdit(p);
    return p;
  }

  @override
  Future<Person> uploadImage(int personId, List<int> bytes, String filename, String title,
      {void Function(double progress)? onProgress}) async {
    _check();
    onProgress?.call(1);
    final p = persons[personId]!;
    final next = p.images.fold(0, (m, i) => i.id > m ? i.id : m) + 1;
    final saved = p.copyWith(
      images: [...p.images, SourceImage(id: next, title: title, url: 'https://api.test/person-images/$next')],
    );
    serverEdit(saved);
    return saved;
  }

  @override
  Future<Person> deleteImage(int personId, int imageId) async {
    _check();
    final p = persons[personId]!;
    final saved = p.copyWith(images: [for (final i in p.images) if (i.id != imageId) i]);
    serverEdit(saved);
    return saved;
  }

  @override
  Future<List<AuditEntry>> auditLogs({int? personId}) async => const [];

  @override
  Future<List<FamilyEvent>> events() async {
    _check();
    return eventList;
  }

  @override
  Future<FamilyEvent> postEvent({required EventType type, required String title, String? details, DateTime? date}) async {
    _check();
    final e = FamilyEvent(id: eventList.length + 10, type: type, title: title, details: details ?? '', date: 'اليوم', canDelete: true);
    eventList = [e, ...eventList];
    return e;
  }

  @override
  Future<void> deleteEvent(int id) async => eventList = eventList.where((e) => e.id != id).toList();

  @override
  Future<Map<String, int>> locations() async {
    _check();
    final m = <String, int>{};
    for (final p in persons.values) {
      final k = p.currentPlace ?? 'غير محدد';
      m[k] = (m[k] ?? 0) + 1;
    }
    return m;
  }

  @override
  Future<int> pendingCount() async {
    _check();
    return requests.where((r) => r.status == RequestStatus.pending).length;
  }

  @override
  Future<List<ChangeRequestItem>> changeRequests({RequestStatus? status, bool mine = false}) async =>
      requests.where((r) => status == null || r.status == status).toList();

  @override
  Future<(ChangeRequestItem, String?)> approve(int id) async {
    final r = requests.firstWhere((e) => e.id == id);
    requests = requests.where((e) => e.id != id).toList();
    return (r, null);
  }

  @override
  Future<ChangeRequestItem> reject(int id, {String? note}) async {
    final r = requests.firstWhere((e) => e.id == id);
    requests = requests.where((e) => e.id != id).toList();
    return r;
  }

  @override
  Future<Person> merge(int duplicateId, int targetId) async {
    for (final p in persons.values.where((p) => p.fatherId == duplicateId).toList()) {
      serverEdit(p.copyWith(fatherId: targetId));
    }
    serverDelete(duplicateId);
    return persons[targetId]!;
  }

  @override
  Future<bool> hideSensitiveForMembers() async => hideSensitive;

  @override
  Future<bool> setHideSensitiveForMembers(bool hide) async => hideSensitive = hide;

  int exportPolls = 0;

  @override
  Future<ExportJob> startExport(String format) async => const ExportJob(id: 1, status: 'queued');

  @override
  Future<ExportJob> exportStatus(int id) async {
    exportPolls++;
    return ExportJob(id: id, status: 'done', downloadUrl: 'https://api.test/exports/$id/download?signature=x');
  }

  List<UserAccount> accounts = [];

  @override
  Future<List<UserAccount>> users() async => accounts;

  /// What each account did, for the activity screen.
  Map<int, UserActivity> activity = {};

  @override
  Future<UserActivity> userActivity(int userId) async => activity[userId] ?? const UserActivity();

  @override
  Future<UserAccount> createUser(Map<String, dynamic> fields) async {
    final u = UserAccount(
      id: accounts.length + 1,
      name: fields['name'] as String,
      phone: fields['phone'] as String,
      role: AppRole.fromApi(fields['role'] as String),
      roleLabel: fields['role'] as String,
      scopeLabel: '',
      isActive: true,
      branchRootPersonId: fields['branch_root_person_id'] as int?,
    );
    accounts = [...accounts, u];
    return u;
  }

  @override
  Future<UserAccount> updateUser(int id, Map<String, dynamic> fields) async => accounts.firstWhere((u) => u.id == id);
}
