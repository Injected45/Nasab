import 'dart:convert';
import 'dart:typed_data';

import 'package:nasab_app/core/api_exception.dart';
import 'package:nasab_app/data/offline_pack.dart';
import 'package:nasab_app/data/repositories/family_repository.dart';
import 'package:nasab_app/domain/accounts.dart';
import 'package:nasab_app/domain/genealogy.dart';
import 'package:nasab_app/models/app_role.dart';
import 'package:nasab_app/models/family_document.dart';
import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/models/suggestion.dart';
import 'package:nasab_app/state/family_store.dart'
    show kDocumentsAdminOnly, kWifeDeleteAdminOnly, kWifeDirectOnly, kWifeHasChildren;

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
  final List<int> _deletedMarriages = [];

  /// Fail the next calls as if offline.
  bool offline = false;

  /// Answer `changes` with 410 (privacy changed → full reload).
  bool gone = false;

  /// The administration changed the signed-in account (another role or part),
  /// as `UserController::update` does: its deltas from before answer 410, and
  /// it stays signed in (owner, 2026-12-22).
  void accountChanged() => _resetVersion = ++version;

  /// Writes queue instead of applying (member behaviour).
  bool queueWrites = false;

  /// Who is signed in: the server gives the accounts and the history to a super
  /// admin only.
  String role = 'super_admin';

  /// The part of the tree the account sees, sent beside the rows (null: all of
  /// it). The rows themselves are whatever [persons] holds.
  TreeScopeInfo? scope;

  /// The scope hashes `changes` was called with.
  final scopesAsked = <String?>[];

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

  /// Every write passes here, as it passes the server's middleware: without a
  /// connection nothing is applied, and a key is applied once.
  Future<T> _once<T extends Object>(String? key, Future<T> Function() write) async {
    onWrite?.call();
    if (key != null && answered[key] is T) {
      _check();
      if (loseAnswers) throw const ApiException(0, ApiException.connection);
      return answered[key]! as T;
    }
    await _maybeFail();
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

  static const _noRecord = ApiException(404, 'هذا السجل لم يعد موجوداً (ربما تم دمجه).');
  static const _notFound = ApiException(404, 'العنصر غير موجود.');

  Person _person(int id) => persons[id] ?? (throw _noRecord);

  /// Deltas from before this version are refused: what may be seen changed.
  int _resetVersion = 0;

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

  /// Simulates another device deleting a marriage.
  void serverDeleteMarriage(int id) {
    version++;
    marriages.remove(id);
    _deletedMarriages.add(id);
    _marriageVersion[id] = version;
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
    return TreeSnapshot(
      version: version,
      persons: persons.values.map(_row).toList(),
      marriages: marriages.values.toList(),
      scope: scope,
    );
  }

  @override
  Future<TreeDelta> changes(int since, {String? scope}) async {
    _check();
    changesCalls++;
    scopesAsked.add(scope);
    if (scope != this.scope?.hash) throw const ApiException(410, 'نسخة الشجرة غير معروفة.');
    if (gone || since > version || since < _resetVersion) throw const ApiException(410, 'نسخة الشجرة غير معروفة.');
    final changed = _personVersion.entries.where((e) => e.value > since).map((e) => e.key).toSet();
    return TreeDelta(
      version: version,
      persons: [for (final id in changed) if (persons.containsKey(id)) _row(persons[id]!)],
      marriages: [for (final e in _marriageVersion.entries) if (e.value > since && marriages.containsKey(e.key)) marriages[e.key]!],
      deletedPersons: [for (final id in _deleted) if (changed.contains(id)) id],
      deletedMarriages: [for (final id in _deletedMarriages) if ((_marriageVersion[id] ?? 0) > since && !marriages.containsKey(id)) id],
      scope: this.scope,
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

  Future<void> _maybeFail() async {
    final f = failNextWrite;
    if (f != null) {
      failNextWrite = null;
      throw f;
    }
    _check();
  }

  // ---- What is beside the tree (`GET /offline`) ----

  int packCalls = 0;

  /// The sections that came with their data in the last answer.
  List<String> packSent = const [];

  /// Person id → the history rows, as the server sends them.
  Map<int, List<Map<String, dynamic>>> historyRows = {};

  static String? _iso(DateTime? d) => d?.toUtc().toIso8601String();

  Map<String, List<Map<String, dynamic>>> _sections() {
    final admin = role == 'super_admin';
    return {
      'media': [
        for (final p in persons.values)
          if (_hasNarration(p) || p.images.isNotEmpty)
            {
              'id': p.id,
              'narration': _hasNarration(p)
                  ? {'key': 'k${_narrationKey[p.id] ?? 0}', 'ext': 'mp3', 'title': p.audioTitle, 'duration_sec': 60}
                  : null,
              'images': [for (final i in p.images) {'id': i.id, 'title': i.title}],
            },
      ],
      'requests': [
        for (final r in requests)
          {
            'id': r.id,
            'type': r.kind.apiValue,
            'status': r.status.name,
            'person_id': r.personId,
            'payload': r.payload,
            'current': r.current,
            'requested_by': {'name': r.requesterName},
            'review_note': r.reviewNote,
            'created_at': _iso(r.createdAt),
          },
      ],
      // A super admin all of them, anyone else his own (SuggestionController::listFor).
      'suggestions': [
        for (final s in suggestions.reversed)
          if (admin || s.authorId == accountId)
            {
              'id': s.id,
              'title': s.title,
              'body': s.body,
              'status': s.status.apiValue,
              'reply': s.reply,
              'replied_at': _iso(s.repliedAt),
              'created_at': _iso(s.createdAt),
              'author': {'id': s.authorId, 'name': s.authorName},
            },
      ],
      // Every account has them all, linked only to the names it sees.
      'documents': [
        for (final d in documentList)
          {
            'id': d.id,
            'title': d.title,
            'note': d.note,
            'ext': d.ext,
            'person_ids': _seen(d.personIds),
            'created_at': _iso(d.createdAt),
          },
      ],
      if (!maskedOnCard.contains('phone'))
        'private': [
          for (final p in persons.values)
            if (p.phone != null || p.nationalId != null) {'id': p.id, 'phone': p.phone, 'national_id': p.nationalId},
        ],
      if (admin) ...{
        'users': [
          for (final u in accounts)
            {
              'id': u.id,
              'name': u.name,
              'phone': u.phone,
              'role': u.role.apiValue,
              'role_label': u.roleLabel,
              'scope_label': u.scopeLabel,
              'is_active': u.isActive,
              'branch_root_person_id': u.branchRootPersonId,
              'linked_person_id': u.linkedPersonId,
              'view_scope': u.viewScope,
              'view_root_person_id': u.viewRootPersonId,
              'view_branch_person_id': u.viewBranchPersonId,
              'simple_ui': u.simpleUi,
              'last_login_at': _iso(u.lastLoginAt),
              'first_login_at': _iso(u.firstLoginAt),
              'last_seen_at': _iso(u.lastSeenAt),
            },
        ],
        'activity': [
          for (final MapEntry(key: id, value: a) in activity.entries)
            {
              'user_id': id,
              'data': [
                for (final i in a.items)
                  {
                    'action': i.action,
                    'person_id': i.personId,
                    'person_name': i.personName,
                    'fields': i.fields,
                    'status': i.status?.name,
                    'note': i.note,
                    'detail': i.detail,
                    'created_at': _iso(i.createdAt),
                  },
              ],
              'meta': {'added': a.added, 'edited': a.edited, 'pending': a.pending, 'truncated': a.truncated},
            },
        ],
        'history': [for (final e in historyRows.entries) {'person_id': e.key, 'data': e.value}],
      },
    };
  }

  @override
  Future<OfflinePack> offlinePack(OfflinePack? held) async {
    _check();
    packCalls++;
    final known = held?.hashes ?? const {};
    final answer = <String, dynamic>{};
    packSent = [];
    for (final MapEntry(key: name, value: rows) in _sections().entries) {
      final text = jsonEncode(rows);
      final hash = '${text.length}-${text.hashCode}';
      final same = known[name] == hash;
      answer[name] = {'hash': hash, if (!same) 'data': jsonDecode(text)};
      if (!same) packSent = [...packSent, name];
    }
    return (held ?? OfflinePack(const {})).updatedWith(answer);
  }

  static bool _hasNarration(Person p) => p.hasNarration || p.audioTitle != null;

  final Map<int, int> _narrationKey = {};

  /// The files on the server, by the name the device keeps them under.
  final Map<String, List<int>> uploaded = {};
  int fileCalls = 0;

  /// Every file asked for, in order.
  final List<MediaFile> fetched = [];

  @override
  Future<Uint8List> file(MediaFile f) async {
    _check();
    fileCalls++;
    fetched.add(f);
    final exists = switch (f.kind) {
      MediaKind.image => persons.values.any((p) => p.images.any((i) => i.id == f.id)),
      MediaKind.narration => persons.containsKey(f.id) && _hasNarration(persons[f.id]!),
      MediaKind.document => documentList.any((d) => d.id == f.id),
    };
    if (!exists) throw _notFound;
    final prefix = switch (f.kind) { MediaKind.image => 'img', MediaKind.narration => 'nar', MediaKind.document => 'doc' };
    return Uint8List.fromList(uploaded['${prefix}_${f.id}'] ?? [f.id]);
  }

  /// «الوثائق والمصادر», newest first.
  List<FamilyDocument> documentList = [];

  List<int> _seen(List<int> ids) => [for (final id in ids) if (persons.containsKey(id)) id]..sort();

  static const _documentsAdminOnly = ApiException(403, kDocumentsAdminOnly);

  @override
  Future<List<FamilyDocument>> documents() async {
    _check();
    return [
      for (final d in documentList)
        d.copyWith(
          personIds: _seen(d.personIds),
          url: () => 'https://api.test/document-files/${d.id}',
          thumbUrl: () => 'https://api.test/document-files/${d.id}?size=thumb',
        ),
    ];
  }

  @override
  Future<FamilyDocument> uploadDocument(List<int> bytes, String filename, Map<String, dynamic> fields,
      {void Function(double progress)? onProgress, String? key}) => _once(key, () async {
    if (role != 'super_admin') throw _documentsAdminOnly;
    onProgress?.call(1);
    final next = documentList.fold(0, (m, d) => d.id > m ? d.id : m) + 1;
    uploaded['doc_$next'] = bytes;
    final d = FamilyDocument(
      id: next,
      title: fields['title'] as String,
      note: fields['note'] as String?,
      personIds: _seen(FamilyDocument.idsOf(fields['person_ids'])),
      ext: filename.split('.').last.toLowerCase(),
      createdAt: DateTime.now(),
    );
    writes.add({'document': next, 'fields': fields});
    documentList = [d, ...documentList];
    // With its signed link, as DocumentResource answers.
    return d.copyWith(url: () => 'https://api.test/document-files/$next');
  });

  @override
  Future<FamilyDocument> updateDocument(int id, Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    if (role != 'super_admin') throw _documentsAdminOnly;
    final old = documentList.where((d) => d.id == id).firstOrNull ?? (throw _notFound);
    final d = old.edited(fields);
    writes.add({'document': id, 'fields': fields});
    documentList = [for (final x in documentList) x.id == id ? d : x];
    return d;
  });

  @override
  Future<void> deleteDocument(int id, {String? key}) => _once(key, () async {
    if (role != 'super_admin') throw _documentsAdminOnly;
    if (!documentList.any((d) => d.id == id)) throw _notFound;
    writes.add({'deleted_document': id});
    documentList = [for (final d in documentList) if (d.id != id) d];
    return true;
  });

  @override
  Future<WriteResult> createPerson(Map<String, dynamic> fields, {String? key}) =>
      _once(key, () => _createPerson(fields));

  Future<WriteResult> _createPerson(Map<String, dynamic> fields) async {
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
    if (checkVersions && _person(id).version != version) {
      throw const ApiException(409, 'تم تعديل هذا السجل من مستخدم آخر، حدّث الصفحة.');
    }
    writes.add({'update': id, 'fields': fields, 'version': version});
    if (queueWrites) return const Queued(2, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.');
    final p = _edited(id, fields, version + 1);
    serverEdit(p);
    return Applied(p, 'تم حفظ التعديلات.');
  }

  Person _edited(int id, Map<String, dynamic> fields, int version) {
    final old = _person(id);
    return Person.fromApi({...old.toApiLite(), ...old.toApiFields(), ...fields, 'version': version})
        .copyWith(audioTitle: old.audioTitle, audioDuration: old.audioDuration, images: old.images);
  }

  @override
  Future<MarriageWrite> addMarriage(int fatherId, String wifeName, {required bool inside, int? wifeId, String? wifeInfo, String? key}) =>
      _once(key, () async {
        if (!queueWrites) return (marriage: await _addMarriage(fatherId, wifeName, inside, wifeId, wifeInfo), queued: null);
        writes.add({
          'propose_wife': fatherId,
          'fields': {'wife_name': wifeName, 'origin_type': inside ? 'inside' : 'outside', 'wife_id': ?wifeId, 'wife_info': ?wifeInfo},
        });
        return (marriage: null, queued: const Queued(3, 'تم إرسال الطلب إلى قائمة الاعتماد المركزي.'));
      });

  Future<Marriage> _addMarriage(int fatherId, String wifeName, bool inside, int? wifeId, String? wifeInfo) async =>
      _addMarriageNow(fatherId, wifeName, inside, wifeId, wifeInfo);

  Marriage _addMarriageNow(int fatherId, String wifeName, bool inside, int? wifeId, String? wifeInfo) {
    final id = marriages.keys.fold(100, (m, k) => k > m ? k : m) + 1;
    final m = Marriage(
      id: id,
      husbandId: fatherId,
      wifeName: wifeName,
      wifeId: wifeId,
      wifeInfo: wifeInfo,
      originType: inside ? Marriage.insideLabel : Marriage.outsideLabel,
      order: marriages.values.where((e) => e.husbandId == fatherId).length + 1,
    );
    serverEditMarriage(m);
    return m;
  }

  @override
  Future<MarriageWrite> updateMarriage(int id, Map<String, dynamic> fields, int version, {String? key}) =>
      _once(key, () async {
        if (!queueWrites) return (marriage: await _updateMarriage(id, fields, version), queued: null);
        if (fields.keys.any((k) => k != 'wife_name')) throw const ApiException(403, kWifeDirectOnly);
        writes.add({'propose_marriage': id, 'fields': fields, 'version': version});
        return (marriage: null, queued: const Queued(4, 'تم إرسال التعديل إلى قائمة الاعتماد المركزي.'));
      });

  Future<Marriage> _updateMarriage(int id, Map<String, dynamic> fields, int version) async {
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
      wifeInfo: fields.containsKey('wife_info') ? fields['wife_info'] as String? : m.wifeInfo,
      originType: m.originType,
      order: m.order,
      version: m.version + 1,
    );
    serverEditMarriage(updated);
    return updated;
  }

  /// As MarriageWriter::delete: a wife with no children, by a super admin;
  /// her own record goes too when it was hers alone.
  @override
  Future<String> deleteMarriage(int id, {String? key}) => _once(key, () async {
    if (role != 'super_admin') throw const ApiException(403, kWifeDeleteAdminOnly);
    final m = marriages[id] ?? (throw _noRecord);
    if (persons.values.any((p) => p.marriageId == id)) {
      throw const ApiException(422, kWifeHasChildren, fieldErrors: {'marriage': [kWifeHasChildren]});
    }
    final w = m.wifeId == null ? null : persons[m.wifeId];
    final alone = w != null &&
        w.fatherId == null &&
        w.motherId == null &&
        !marriages.values.any((o) => o.id != id && (o.wifeId == w.id || o.husbandId == w.id)) &&
        !persons.values.any((p) => p.motherId == w.id || p.fatherId == w.id);
    writes.add({'delete_marriage': id, 'with_record': alone});
    serverDeleteMarriage(id);
    if (alone) serverDelete(w.id);
    for (final r in requests.where((r) => r.payload['marriage_id'] == id || (alone && r.personId == w.id)).toList()) {
      serverDecide(r.id, approve: false);
    }
    return 'تم حذف الزوجة.';
  });

  @override
  Future<WriteResult> addFatherOf(int childId, String name, {String? nickname, String? key}) => _once(key, () async {
    final child = _person(childId);
    if (child.fatherId != null) throw const ApiException(422, 'لهذا الاسم أب مسجل بالفعل.');
    writes.add({'father': childId, 'name': name});
    final id = persons.keys.fold(0, (m, k) => k > m ? k : m) + 1;
    final father = Person(id: id, firstName: name, nickname: nickname, isAlive: false, stage: child.stage);
    serverEdit(father);
    serverEdit(child.copyWith(fatherId: id));
    return Applied(father, 'تمت إضافة ${father.firstName} أبًا لـ ${child.firstName}.');
  });

  @override
  Future<String> deletePerson(int id, {List<int>? known, String? key}) => _once(key, () async {
    _person(id);
    final ids = <int>{id};
    var grew = true;
    while (grew) {
      grew = false;
      for (final p in persons.values) {
        if (p.fatherId != null && ids.contains(p.fatherId) && ids.add(p.id)) grew = true;
      }
    }
    final added = known == null ? 0 : ids.difference(known.toSet()).length;
    if (added > 0) {
      throw ApiException(409, 'أُضيف إلى هذه الذرية بعد قرارك ($added). راجعها ثم أعد الحذف.');
    }
    writes.add({'delete': id, 'known': known});
    for (final i in ids) {
      serverDelete(i);
    }
    return ids.length == 1 ? 'تم حذف الاسم وكل بياناته.' : 'تم حذف الاسم وذريته (${ids.length}) وكل بياناتهم.';
  });

  @override
  Future<Person> uploadNarration(int personId, List<int> bytes, String filename, String title,
      {int? durationSec, void Function(double progress)? onProgress, String? key}) => _once(key, () async {
    onProgress?.call(1);
    writes.add({'narration': personId, 'title': title});
    uploaded['nar_$personId'] = bytes;
    _narrationKey.update(personId, (n) => n + 1, ifAbsent: () => 1);
    final p = _person(personId).copyWith(audioTitle: title, audioDuration: '01:00', hasNarration: true);
    serverEdit(p);
    return p;
  });

  @override
  Future<Person> deleteNarration(int personId, {String? key}) => _once(key, () async {
    if (!_hasNarration(_person(personId))) throw _notFound;
    writes.add({'narration_deleted': personId});
    final p = _person(personId).copyWith(audioTitle: null, audioDuration: null, hasNarration: false);
    serverEdit(p);
    return p;
  });

  @override
  Future<Person> uploadImage(int personId, List<int> bytes, String filename, String title,
      {void Function(double progress)? onProgress, String? key}) => _once(key, () async {
    onProgress?.call(1);
    final p = _person(personId);
    writes.add({'image': personId, 'title': title});
    final next = persons.values.expand((p) => p.images).fold(0, (m, i) => i.id > m ? i.id : m) + 1;
    uploaded['img_$next'] = bytes;
    final saved = p.copyWith(
      images: [...p.images, SourceImage(id: next, title: title, url: 'https://api.test/person-images/$next')],
    );
    serverEdit(saved);
    return saved;
  });

  @override
  Future<Person> deleteImage(int personId, int imageId, {String? key}) => _once(key, () async {
    final p = _person(personId);
    if (!p.images.any((i) => i.id == imageId)) throw _notFound;
    writes.add({'image_deleted': imageId});
    final saved = p.copyWith(images: [for (final i in p.images) if (i.id != imageId) i]);
    serverEdit(saved);
    return saved;
  });

  @override
  Future<List<FamilyEvent>> events() async {
    _check();
    return eventList;
  }

  @override
  Future<FamilyEvent> postEvent(Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    writes.add({'event': fields});
    final e = FamilyEvent.fromApi({
      ...fields,
      'id': eventList.fold(10, (m, e) => e.id > m ? e.id : m) + 1,
      'author': {'name': 'مدير'},
      'can_delete': true,
      'created_at': DateTime.now().toIso8601String(),
    });
    eventList = [e, ...eventList];
    return e;
  });

  @override
  Future<void> deleteEvent(int id, {String? key}) => _once(key, () async {
    if (!eventList.any((e) => e.id == id)) throw _notFound;
    writes.add({'event_deleted': id});
    eventList = eventList.where((e) => e.id != id).toList();
    return true;
  });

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

  /// Requests already decided: what became of them, and the person who resulted.
  final Map<int, (RequestStatus, int?)> decided = {};

  /// Decided requests about a wife: what resulted is a marriage.
  final Set<int> _wives = {};

  ChangeRequestItem _pendingRequest(int id) {
    if (decided[id] case (final status, final result)?) {
      final wife = _wives.contains(id);
      throw ApiException(
        409,
        'تمت معالجة هذا الطلب مسبقاً.',
        body: {
          'status': status.name,
          'resulting_person_id': wife ? null : result,
          'resulting_marriage_id': wife ? result : null,
        },
      );
    }
    return requests.where((r) => r.id == id).firstOrNull ?? (throw _notFound);
  }

  /// Decides request [id] as another approver would.
  int? serverDecide(int id, {required bool approve}) {
    final r = _pendingRequest(id);
    int? result;
    if (approve) {
      switch (r.kind) {
        case RequestKind.wifeAdd:
          final p = r.payload;
          result = _addMarriageNow(r.personId!, p['wife_name'] as String, p['origin_type'] != 'outside', p['wife_id'] as int?, p['wife_info'] as String?).id;
        case RequestKind.wifeEdit:
          final m = marriages[r.payload['marriage_id']]!;
          result = m.id;
          serverEditMarriage(Marriage.fromApi({...m.toApi(), 'wife_name': r.payload['wife_name'], 'version': m.version + 1}));
        case RequestKind.add || RequestKind.edit:
          result = r.personId ?? persons.keys.fold(0, (m, k) => k > m ? k : m) + 1;
          serverEdit(
            r.kind == RequestKind.add
                ? Person.fromApi({...r.payload, 'id': result, 'version': 1})
                : _edited(result, r.payload, _person(result).version + 1),
          );
      }
    }
    requests = requests.where((e) => e.id != id).toList();
    if (r.kind.isWife) _wives.add(id);
    decided[id] = (approve ? RequestStatus.approved : RequestStatus.rejected, result);
    return result;
  }

  @override
  Future<(int, String?)> approve(int id, {String? key}) => _once(key, () async {
    final result = serverDecide(id, approve: true)!;
    writes.add({'approve': id});
    return (result, null);
  });

  @override
  Future<void> reject(int id, {String? note, String? key}) => _once(key, () async {
    serverDecide(id, approve: false);
    writes.add({'reject': id, 'note': note});
    return true;
  });

  @override
  Future<Person> merge(int duplicateId, int targetId, {String? key}) => _once(key, () async {
    _person(duplicateId);
    _person(targetId);
    writes.add({'merge': duplicateId, 'target': targetId});
    for (final p in persons.values.where((p) => p.fatherId == duplicateId).toList()) {
      serverEdit(p.copyWith(fatherId: targetId));
    }
    serverDelete(duplicateId);
    return persons[targetId]!;
  });

  @override
  Future<bool> hideSensitiveForMembers() async {
    _check();
    return hideSensitive;
  }

  @override
  Future<bool> setHideSensitiveForMembers(bool hide, {String? key}) => _once(key, () async {
    writes.add({'hide': hide});
    if (hide != hideSensitive) _resetVersion = ++version;
    return hideSensitive = hide;
  });

  int exportPolls = 0;

  @override
  Future<ExportJob> startExport(String format) async {
    _check();
    return const ExportJob(id: 1, status: 'queued');
  }

  @override
  Future<ExportJob> exportStatus(int id) async {
    _check();
    exportPolls++;
    return ExportJob(id: id, status: 'done', downloadUrl: 'https://api.test/exports/$id/download?signature=x');
  }

  List<UserAccount> accounts = [];

  /// What each account did, for the activity screen.
  Map<int, UserActivity> activity = {};

  UserAccount _account(int id, Map<String, dynamic> f, UserAccount? old) {
    if (accounts.any((u) => u.id != id && u.phone == f['phone'])) {
      const taken = 'رقم الهاتف مستخدم لحساب آخر.';
      throw const ApiException(422, taken, fieldErrors: {'phone': [taken]});
    }
    // Like UserController::place: what the account is, checked as a whole.
    T pick<T>(String k, T now) => f.containsKey(k) ? f[k] as T : now;
    final role = f['role'] == null ? old!.role : AppRole.fromApi(f['role'] as String);
    final linked = pick<int?>('linked_person_id', old?.linkedPersonId);
    var scope = pick<String?>('view_scope', old?.viewScope) ?? 'all';
    var ceiling = pick<int?>('view_root_person_id', old?.viewRootPersonId);
    var wide = pick<int?>('view_branch_person_id', old?.viewBranchPersonId);
    var branch = old?.branchRootPersonId;
    if (old == null || AccountRules.fields.any(f.containsKey)) {
      final refusal = AccountRules.refusal(
        role: role,
        linked: linked,
        viewScope: scope,
        ceiling: ceiling,
        branch: wide,
        branchSent: f.containsKey('view_branch_person_id'),
        g: Genealogy(persons.values.toList(), marriages.values.toList()),
      );
      if (refusal case (final field, final why)) throw ApiException(422, why, fieldErrors: {field: [why]});
      if (role == AppRole.superAdmin) scope = 'all';
      if (scope != 'line') ceiling = null;
      wide = AccountRules.branchFor(viewScope: scope, linked: linked, ceiling: ceiling, branch: wide, byId: (id) => persons[id]);
      branch = role == AppRole.superAdmin || role == AppRole.viewer ? null : linked;
    }
    return UserAccount(
      id: id,
      name: f['name'] as String? ?? old!.name,
      phone: f['phone'] as String? ?? old!.phone,
      role: role,
      roleLabel: role.label,
      scopeLabel: AccountRules.scopeLabel(
        role: role,
        viewScope: scope,
        linked: linked,
        viewRoot: ceiling,
        viewBranch: wide,
        branch: branch,
        byId: (id) => persons[id],
      ),
      isActive: f['is_active'] as bool? ?? old?.isActive ?? true,
      branchRootPersonId: branch,
      linkedPersonId: linked,
      viewScope: scope,
      viewRootPersonId: ceiling,
      viewBranchPersonId: wide,
      simpleUi: f['simple_ui'] as bool? ?? old?.simpleUi ?? true,
    );
  }

  /// Every suggestion, oldest first.
  List<Suggestion> suggestions = [];

  /// The signed-in account (meJson's), whose own suggestions he reads.
  int accountId = 1;
  String accountName = 'مستخدم';

  static void _checkSuggestion(Map<String, dynamic> f) {
    final errors = <String, List<String>>{};
    for (final (field, most, empty, long) in const [
      ('title', Suggestion.maxTitle, 'اكتب عنوان المقترح.', 'عنوان المقترح لا يزيد على 30 حرفاً.'),
      ('body', Suggestion.maxBody, 'اكتب المقترح.', 'المقترح لا يزيد على 400 حرف.'),
      ('reply', Suggestion.maxReply, null, 'الرد لا يزيد على 400 حرف.'),
    ]) {
      if (!f.containsKey(field)) continue;
      final text = ((f[field] as String?) ?? '').trim();
      final why = text.isEmpty ? empty : (Suggestion.letters(text) > most ? long : null);
      if (why != null) errors[field] = [why];
    }
    // Every field at once, as the server answers.
    if (errors.isNotEmpty) throw ApiException(422, errors.values.first.first, fieldErrors: errors);
  }

  @override
  Future<Suggestion> sendSuggestion(Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    _checkSuggestion({'title': fields['title'], 'body': fields['body']});
    final s = Suggestion(
      id: suggestions.fold(0, (m, s) => s.id > m ? s.id : m) + 1,
      title: (fields['title'] as String).trim(),
      body: (fields['body'] as String).trim(),
      createdAt: DateTime.now(),
      authorId: accountId,
      authorName: accountName,
    );
    writes.add({'suggestion': s.id, 'fields': fields});
    suggestions = [...suggestions, s];
    return s;
  });

  @override
  Future<Suggestion> markSuggestion(int id, Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    if (role != 'super_admin') throw const ApiException(403, 'متابعة المقترحات للإدارة العليا فقط.');
    _checkSuggestion(fields);
    final old = suggestions.where((s) => s.id == id).firstOrNull ?? (throw _notFound);
    final s = old.marked(
      status: fields['status'] as String?,
      replies: fields.containsKey('reply'),
      reply: fields['reply'] as String?,
      at: DateTime.now(),
    );
    writes.add({'suggestion': id, 'fields': fields});
    suggestions = [for (final x in suggestions) x.id == id ? s : x];
    return s;
  });

  @override
  Future<UserAccount> createUser(Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    final u = _account(accounts.fold(0, (m, u) => u.id > m ? u.id : m) + 1, fields, null);
    writes.add({'user': u.id, 'fields': fields});
    accounts = [...accounts, u];
    return u;
  });

  @override
  Future<UserAccount> updateUser(int id, Map<String, dynamic> fields, {String? key}) => _once(key, () async {
    final old = accounts.where((u) => u.id == id).firstOrNull ?? (throw _notFound);
    final u = _account(id, fields, old);
    writes.add({'user': id, 'fields': fields});
    accounts = [for (final a in accounts) a.id == id ? u : a];
    return u;
  });

  @override
  Future<void> deleteUser(int id, {String? key}) => _once(key, () async {
    if (!accounts.any((u) => u.id == id)) throw _notFound;
    if (id == accountId) throw const ApiException(422, 'لا يمكنك حذف حسابك.');
    writes.add({'deleted_user': id});
    accounts = [for (final a in accounts) if (a.id != id) a];
    return true;
  });
}
