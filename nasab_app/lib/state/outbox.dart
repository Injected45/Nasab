import 'dart:math';

/// Records saved offline carry an id from here up until the server gives them
/// theirs. Above every real id, so a child added offline sorts last among his
/// brothers, as he will after it is sent.
const kLocalIdBase = 1000000000000;

bool isLocalId(int? id) => id != null && id >= kLocalIdBase;

/// What [PendingOp.id] is the id of. Two kinds of record may share a number.
enum OpRecord { person, marriage, request, event, user, image, suggestion, document, none }

enum OpKind {
  createPerson(OpRecord.person, creates: true),
  updatePerson(OpRecord.person, versioned: true),
  addMarriage(OpRecord.marriage, creates: true),
  updateMarriage(OpRecord.marriage, versioned: true),

  /// A wife with no children (owner, 2026-12-26). `wife_name` names her here;
  /// `wife_id` is her own record, which goes with her when it was hers alone.
  deleteMarriage(OpRecord.marriage),

  /// A father above `child_id`, who has none.
  addFather(OpRecord.person, creates: true),

  /// With `known`: the branch as the user saw it when he decided.
  deletePerson(OpRecord.person),

  /// Folds the person into `target_id`.
  mergePerson(OpRecord.person),

  /// The proposal's own fields are in [PendingOp.fields], so that the tree
  /// shows the result however long the approval waits.
  approveAdd(OpRecord.person, creates: true),
  approveEdit(OpRecord.person),

  /// A member's wife: added to `husband_id`, or her `wife_name` corrected in
  /// the marriage [PendingOp.id] (owner, 2026-12-23).
  approveWifeAdd(OpRecord.marriage, creates: true),
  approveWifeEdit(OpRecord.marriage),
  rejectRequest(OpRecord.request),
  postEvent(OpRecord.event, creates: true),
  deleteEvent(OpRecord.event),
  createUser(OpRecord.user, creates: true),
  updateUser(OpRecord.user),

  /// Deletes the account (owner, 2026-12-23); `name` only names it here.
  deleteUser(OpRecord.user),
  setPrivacy(OpRecord.none),
  changePassword(OpRecord.none),
  uploadImage(OpRecord.image, creates: true, media: true),
  deleteImage(OpRecord.image, media: true),
  uploadNarration(OpRecord.person, media: true),
  deleteNarration(OpRecord.person, media: true),

  /// «مقترحاتي»: a title and a suggestion to the administration.
  sendSuggestion(OpRecord.suggestion, creates: true),

  /// The administration read it, followed it up (`status`) or answered (`reply`).
  markSuggestion(OpRecord.suggestion),

  /// «الوثائق والمصادر» (owner, 2026-12-24): a picture with `title`, `note`
  /// and the persons it names (`person_ids`). The edit and the deletion go
  /// with the pictures too, so that they follow the upload they may be about.
  uploadDocument(OpRecord.document, creates: true, media: true),
  updateDocument(OpRecord.document, media: true),
  deleteDocument(OpRecord.document, media: true);

  const OpKind(this.record, {this.creates = false, this.versioned = false, this.media = false});

  final OpRecord record;

  /// The write makes a record: [PendingOp.id] is its local id until it is sent.
  final bool creates;

  /// An edit made on a version the user saw; a newer one is a conflict.
  final bool versioned;

  /// Pictures and recordings leave on their own, after the rest: a large file
  /// on a bad line must not hold back the family's names.
  final bool media;

  bool get uploads => this == uploadImage || this == uploadNarration || this == uploadDocument;
  bool get isApproval => this == approveAdd || this == approveEdit || this == approveWifeAdd || this == approveWifeEdit;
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
    this.request,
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

  /// The change request an approval is about.
  final int? request;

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

  static const _references = {
    'father_id',
    'mother_id',
    'marriage_id',
    'wife_id',
    'husband_id',
    'child_id',
    'target_id',
    'person_id',
    'branch_root_person_id',
    'linked_person_id',
  };

  /// Never written to the plain file with the rest: they go to the device's
  /// secure storage (see [Outbox.toJson]).
  static const _private = {'phone', 'national_id', 'password', 'current_password', 'body', 'reply'};

  /// Fields that hold a list of person ids.
  static const _lists = {'known', 'person_ids'};

  /// Local ids this write needs and that are not its own. A deletion's
  /// `known` only describes what the user saw.
  Iterable<int> get needs => [
    if (!kind.creates && isLocalId(id)) id,
    for (final f in _references)
      if (fields[f] case final int v when isLocalId(v)) v,
    for (final v in fields['person_ids'] as List? ?? const [])
      if (v is int && isLocalId(v)) v,
  ];

  /// The person it is about, for the kinds whose [id] is something else.
  int? get personId => kind.record == OpRecord.person ? id : fields['person_id'] as int?;

  PendingOp copyWith({
    Map<String, dynamic>? fields,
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
    fields: fields ?? this.fields,
    createdAt: createdAt,
    before: before ?? this.before,
    version: version ?? this.version,
    request: request,
    review: review ?? this.review,
    attempted: attempted ?? this.attempted,
    error: error == null ? this.error : error(),
    current: current == null ? this.current : current(),
  );

  /// The same write after the server gave [local] its [real] id.
  PendingOp renumbered(int local, int real) {
    Map<String, dynamic> map(Map<String, dynamic> m) => {
      for (final e in m.entries)
        e.key: switch (e.value) {
          final int v when v == local && _references.contains(e.key) => real,
          final List<dynamic> ids when _lists.contains(e.key) => [for (final v in ids) v == local ? real : v],
          _ => e.value,
        },
    };
    return PendingOp(
      key: key,
      kind: kind,
      id: id == local ? real : id,
      fields: map(fields),
      createdAt: createdAt,
      before: map(before),
      version: version,
      request: request,
      review: review,
      attempted: attempted,
      error: error,
      current: current,
    );
  }

  Map<String, Map<String, dynamic>> get _maps => {'fields': fields, 'before': before, 'current': ?current};

  /// The private values, by the map that holds them; what [toJson] leaves out.
  Map<String, dynamic> get secrets => {
    for (final e in _maps.entries)
      if (e.value.keys.any(_private.contains))
        e.key: {
          for (final f in e.value.entries)
            if (_private.contains(f.key)) f.key: f.value,
        },
  };

  Map<String, dynamic> toJson() {
    Map<String, dynamic>? open(Map<String, dynamic>? m) => m == null
        ? null
        : {
            for (final e in m.entries)
              if (!_private.contains(e.key)) e.key: e.value,
          };
    final sealed = {for (final e in secrets.entries) e.key: (e.value as Map).keys.toList()};
    return {
      'key': key,
      'kind': kind.name,
      'id': id,
      'fields': open(fields),
      'before': open(before),
      'version': version,
      'request': ?request,
      'review': review,
      'attempted': attempted,
      'error': error,
      'current': open(current),
      // Names only, so that a value lost with the secure storage is noticed.
      if (sealed.isNotEmpty) 'sealed': sealed,
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }

  static const lostSecret = 'تعذرت قراءة الحقول الخاصة المحفوظة على الجهاز. احذف هذا التعديل وأعد إدخاله.';

  /// [secrets]: what [PendingOp.secrets] gave for this write. A file written
  /// before they were kept apart has none, and holds the values itself.
  factory PendingOp.fromJson(Map<String, dynamic> j, [Map<String, dynamic>? secrets]) {
    Map<String, dynamic> whole(String name) => {
      ...(j[name] as Map? ?? const {}).cast<String, dynamic>(),
      ...(secrets?[name] as Map? ?? const {}).cast<String, dynamic>(),
    };
    final sealed = (j['sealed'] as Map? ?? const {}).cast<String, dynamic>();
    final lost = sealed.entries.any((e) {
      final found = secrets?[e.key] as Map? ?? const {};
      return (e.value as List).any((f) => !found.containsKey(f));
    });
    return PendingOp(
      key: j['key'] as String,
      kind: OpKind.values.byName(j['kind'] as String),
      id: j['id'] as int,
      fields: whole('fields'),
      before: whole('before'),
      version: j['version'] as int? ?? 1,
      request: j['request'] as int?,
      review: j['review'] == true,
      attempted: j['attempted'] == true,
      error: lost ? lostSecret : j['error'] as String?,
      current: j['current'] == null ? null : whole('current'),
      createdAt: DateTime.parse(j['created_at'] as String).toLocal(),
    );
  }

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
/// display (`FamilyView.apply`), so a sync never mixes the two.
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

  Iterable<PendingOp> get _sendable => _ops.where((o) => !o.refused && o.needs.isEmpty);

  /// The next write that can be sent. One that needs a record the server
  /// refused stays behind until the user settles that record.
  PendingOp? get next => _sendable.where((o) => !o.kind.media).firstOrNull;

  /// The next picture or recording to send or to delete.
  PendingOp? get nextMedia => _sendable.where((o) => o.kind.media).firstOrNull;

  void replace(PendingOp op) {
    final i = _ops.indexWhere((o) => o.key == op.key);
    if (i >= 0) _ops[i] = op;
  }

  /// [op] is on the server now, as [id]: later writes to the same record follow
  /// it to its new id, and edits of it to its new [version] when it has one.
  void sent(PendingOp op, {required int id, int? version}) {
    _ops.removeWhere((o) => o.key == op.key);
    for (var i = 0; i < _ops.length; i++) {
      var o = _ops[i];
      if (op.id != id) o = o.renumbered(op.id, id);
      if (version != null && o.kind.versioned && o.kind.record == op.kind.record && o.id == id) {
        o = o.copyWith(version: version);
      }
      _ops[i] = o;
    }
  }

  /// [op] went to central review instead of the tree, so what was added under
  /// a record it creates has nothing to stand on yet.
  void sentForReview(PendingOp op) =>
      dropStranding(op, 'أُرسل السجل الأصل للمراجعة المركزية. أعد الإضافة بعد اعتماده.');

  /// [op] is over without the record it was to create. What hangs on it goes
  /// back to the user, with [why].
  void dropStranding(PendingOp op, String why) {
    final stranded = op.kind.creates ? _dependents(op.id) : const <String>{};
    _ops.removeWhere((o) => o.key == op.key);
    for (final key in stranded) {
      replace(byKey(key)!.copyWith(error: () => why));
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
        if (o.kind.creates) ids.add(o.id);
        grew = true;
      }
    }
    return keys;
  }

  /// The writes that go with [key] when it is dropped (itself included).
  Set<String> withDependents(String key) {
    final op = byKey(key);
    if (op == null) return const {};
    return {key, if (op.kind.creates) ..._dependents(op.id)};
  }

  /// Drops [key] with what hangs on it, and returns what was dropped.
  List<PendingOp> discard(String key) {
    final keys = withDependents(key);
    return discardWhere((o) => keys.contains(o.key));
  }

  List<PendingOp> discardWhere(bool Function(PendingOp) test) {
    final dropped = _ops.where(test).toList();
    _ops.removeWhere(dropped.contains);
    return dropped;
  }

  /// The write that makes the local record [id], if it is still here.
  PendingOp? creationOf(int id) => _ops.where((o) => o.kind.creates && o.id == id).firstOrNull;

  /// Whether person [id] carries changes that are not in the tree yet.
  bool touchesPerson(int id) =>
      _ops.any((o) => !o.refused && !o.review && (o.personId == id || o.fields['target_id'] == id));

  /// Whether the file [j] holds private values itself: an app older than their
  /// own place wrote it.
  static bool holdsPrivate(Map<String, dynamic>? j) => (j?['ops'] as List? ?? const []).whereType<Map>().any(
    (o) => ['fields', 'before', 'current'].any((m) => (o[m] as Map? ?? const {}).keys.any(PendingOp._private.contains)),
  );

  /// The plain part, for the file beside the tree.
  Map<String, dynamic> toJson() => {
    'next_local': _nextLocal,
    'ops': [for (final o in _ops) o.toJson()],
  };

  /// The private part, by the key of the write, for the secure storage.
  Map<String, dynamic> secrets() => {
    for (final o in _ops)
      if (o.secrets.isNotEmpty) o.key: o.secrets,
  };

  void restore(Map<String, dynamic>? j, [Map<String, dynamic>? secrets]) {
    _ops.clear();
    for (final o in (j?['ops'] as List? ?? const [])) {
      try {
        final op = (o as Map).cast<String, dynamic>();
        _ops.add(PendingOp.fromJson(op, (secrets?[op['key']] as Map?)?.cast<String, dynamic>()));
      } catch (_) {
        // One unreadable entry must not keep the app, or the others, closed.
      }
    }
    _nextLocal = max(j?['next_local'] as int? ?? kLocalIdBase, kLocalIdBase);
  }
}
