enum Verification {
  documented('موثق', 'documented'),
  oralTradition('متواتر', 'oral_tradition'),
  historicalSource('مصدر تاريخي', 'historical_source');

  const Verification(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static Verification fromApi(String? v) =>
      Verification.values.firstWhere((e) => e.apiValue == v || e.name == v, orElse: () => Verification.documented);
}

enum Gender {
  male('ذكر'),
  female('أنثى');

  const Gender(this.label);
  final String label;
}

/// Permissions the server computed for the viewer on one person.
class PersonCan {
  const PersonCan({required this.update, required this.direct, required this.addChild, this.reason});

  final bool update;
  final bool direct;
  final bool addChild;
  final String? reason;

  factory PersonCan.fromApi(Map<String, dynamic> j) => PersonCan(
        update: j['update'] == true,
        direct: j['direct'] == true,
        addChild: j['add_child'] == true,
        reason: j['reason'] as String?,
      );
}

/// A single individual in the patrilineal tree.
///
/// From the tree snapshot only the "lite" fields are filled; the person
/// card (`GET /persons/{id}`) fills the rest, including `can`.
class Person {
  const Person({
    required this.id,
    required this.firstName,
    this.nickname,
    this.gender = Gender.male,
    this.isAlive = true,
    this.fatherId,
    this.marriageId,
    this.birthYear,
    this.deathYear,
    this.birthPlace,
    this.currentPlace,
    this.burialPlace,
    this.verification = Verification.documented,
    this.verificationSource,
    this.isLocked = false,
    this.bio,
    this.phone,
    this.audioTitle,
    this.audioDuration,
    this.version = 1,
    this.hasNarration = false,
    this.narrationUrl,
    this.masked = const [],
    this.can,
  });

  final int id;
  final String firstName;
  final String? nickname;
  final Gender gender;
  final bool isAlive;
  final int? fatherId;
  final int? marriageId;
  final int? birthYear;
  final int? deathYear;
  final String? birthPlace;
  final String? currentPlace;
  final String? burialPlace;
  final Verification verification;
  final String? verificationSource;
  final bool isLocked;
  final String? bio;
  final String? phone;
  final String? audioTitle;
  final String? audioDuration;

  /// Optimistic-lock version sent back on edit.
  final int version;
  final bool hasNarration;

  /// Signed, expiring URL (person card only).
  final String? narrationUrl;

  /// Fields the server withheld from this viewer (e.g. `phone`).
  final List<String> masked;
  final PersonCan? can;

  bool isMasked(String field) => masked.contains(field);

  String get displayName =>
      nickname == null || nickname!.isEmpty ? firstName : '$firstName — $nickname';

  /// «رحمه الله» / «رحمها الله».
  String get lifeLabel => isAlive ? 'على قيد الحياة' : (gender == Gender.female ? 'رحمها الله' : 'رحمه الله');

  /// Human-friendly year, handling BCE values used for historical ancestors.
  static String formatYear(int? y) {
    if (y == null) return 'غير محدد';
    return y < 0 ? '${-y} ق.م' : '$y';
  }

  static String _duration(int? seconds) {
    if (seconds == null) return '00:00';
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  factory Person.fromApi(Map<String, dynamic> j) {
    final narration = j['narration'] as Map?;
    return Person(
      id: j['id'] as int,
      firstName: j['first_name'] as String,
      nickname: j['nickname'] as String?,
      gender: j['gender'] == 'female' ? Gender.female : Gender.male,
      isAlive: j['is_alive'] as bool? ?? true,
      fatherId: j['father_id'] as int?,
      marriageId: j['marriage_id'] as int?,
      birthYear: j['birth_year'] as int?,
      deathYear: j['death_year'] as int?,
      birthPlace: j['birth_place'] as String?,
      currentPlace: j['current_place'] as String?,
      burialPlace: j['burial_place'] as String?,
      verification: Verification.fromApi(j['verification'] as String?),
      verificationSource: j['verification_source'] as String?,
      isLocked: j['is_locked'] as bool? ?? false,
      bio: j['bio'] as String?,
      phone: j['phone'] as String?,
      audioTitle: narration?['title'] as String?,
      audioDuration: narration == null ? null : _duration(narration['duration_sec'] as int?),
      narrationUrl: narration?['url'] as String?,
      version: j['version'] as int? ?? 1,
      hasNarration: j['has_narration'] as bool? ?? narration != null,
      masked: [for (final m in (j['masked'] as List? ?? const [])) '$m'],
      can: j['can'] is Map ? PersonCan.fromApi((j['can'] as Map).cast<String, dynamic>()) : null,
    );
  }

  /// Snapshot ("lite") form, used for the on-device cache; read back with [Person.fromApi].
  Map<String, dynamic> toApiLite() => {
        'id': id,
        'first_name': firstName,
        'nickname': nickname,
        'gender': gender.name,
        'is_alive': isAlive,
        'father_id': fatherId,
        'marriage_id': marriageId,
        'birth_year': birthYear,
        'death_year': deathYear,
        'current_place': currentPlace,
        'verification': verification.apiValue,
        'is_locked': isLocked,
        'has_narration': hasNarration,
        'version': version,
        'masked': masked,
      };

  /// Writable fields in API form (snake_case), for create/update payloads.
  Map<String, dynamic> toApiFields() => {
        'first_name': firstName,
        'nickname': nickname,
        'gender': gender.name,
        'is_alive': isAlive,
        'father_id': fatherId,
        'marriage_id': marriageId,
        'birth_year': birthYear,
        'death_year': deathYear,
        'birth_place': birthPlace,
        'current_place': currentPlace,
        'burial_place': burialPlace,
        'verification': verification.apiValue,
        'verification_source': verificationSource,
        'bio': bio,
        'phone': phone,
      };

  /// Fields of [edited] that differ from this record, never including
  /// fields the server masked (sending them would erase the real value).
  Map<String, dynamic> changedFields(Person edited) {
    final before = toApiFields();
    final after = edited.toApiFields();
    return {
      for (final k in after.keys)
        if (after[k] != before[k] && !masked.contains(k)) k: after[k],
    };
  }

  static const _unset = Object();

  Person copyWith({
    int? id,
    String? firstName,
    Object? nickname = _unset,
    Gender? gender,
    bool? isAlive,
    Object? fatherId = _unset,
    Object? marriageId = _unset,
    Object? birthYear = _unset,
    Object? deathYear = _unset,
    Object? birthPlace = _unset,
    Object? currentPlace = _unset,
    Object? burialPlace = _unset,
    Verification? verification,
    Object? verificationSource = _unset,
    bool? isLocked,
    Object? bio = _unset,
    Object? phone = _unset,
    Object? audioTitle = _unset,
    Object? audioDuration = _unset,
    int? version,
    bool? hasNarration,
    List<String>? masked,
  }) {
    T pick<T>(Object? v, T current) => identical(v, _unset) ? current : v as T;
    return Person(
      id: id ?? this.id,
      firstName: firstName ?? this.firstName,
      nickname: pick(nickname, this.nickname),
      gender: gender ?? this.gender,
      isAlive: isAlive ?? this.isAlive,
      fatherId: pick(fatherId, this.fatherId),
      marriageId: pick(marriageId, this.marriageId),
      birthYear: pick(birthYear, this.birthYear),
      deathYear: pick(deathYear, this.deathYear),
      birthPlace: pick(birthPlace, this.birthPlace),
      currentPlace: pick(currentPlace, this.currentPlace),
      burialPlace: pick(burialPlace, this.burialPlace),
      verification: verification ?? this.verification,
      verificationSource: pick(verificationSource, this.verificationSource),
      isLocked: isLocked ?? this.isLocked,
      bio: pick(bio, this.bio),
      phone: pick(phone, this.phone),
      audioTitle: pick(audioTitle, this.audioTitle),
      audioDuration: pick(audioDuration, this.audioDuration),
      version: version ?? this.version,
      hasNarration: hasNarration ?? this.hasNarration,
      narrationUrl: narrationUrl,
      masked: masked ?? this.masked,
      can: can,
    );
  }

  /// Local test/fixture format (camelCase).
  Map<String, dynamic> toJson() => {
        'id': id,
        'firstName': firstName,
        'nickname': nickname,
        'gender': gender.name,
        'isAlive': isAlive,
        'fatherId': fatherId,
        'marriageId': marriageId,
        'birthYear': birthYear,
        'deathYear': deathYear,
        'birthPlace': birthPlace,
        'currentPlace': currentPlace,
        'burialPlace': burialPlace,
        'verification': verification.name,
        'verificationSource': verificationSource,
        'isLocked': isLocked,
        'bio': bio,
        'phone': phone,
        'audioTitle': audioTitle,
        'audioDuration': audioDuration,
      };

  factory Person.fromJson(Map<String, dynamic> j) => Person(
        id: j['id'] as int,
        firstName: j['firstName'] as String,
        nickname: j['nickname'] as String?,
        gender: Gender.values.byName((j['gender'] as String?) ?? 'male'),
        isAlive: (j['isAlive'] as bool?) ?? true,
        fatherId: j['fatherId'] as int?,
        marriageId: j['marriageId'] as int?,
        birthYear: j['birthYear'] as int?,
        deathYear: j['deathYear'] as int?,
        birthPlace: j['birthPlace'] as String?,
        currentPlace: j['currentPlace'] as String?,
        burialPlace: j['burialPlace'] as String?,
        verification: Verification.values.byName((j['verification'] as String?) ?? 'documented'),
        verificationSource: j['verificationSource'] as String?,
        isLocked: (j['isLocked'] as bool?) ?? false,
        bio: j['bio'] as String?,
        phone: j['phone'] as String?,
        audioTitle: j['audioTitle'] as String?,
        audioDuration: j['audioDuration'] as String?,
      );
}
