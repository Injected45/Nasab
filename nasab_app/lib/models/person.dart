enum Verification {
  documented('موثق', 'documented'),
  oralTradition('متواتر', 'oral_tradition'),
  historicalSource('مصدر تاريخي', 'historical_source');

  const Verification(this.label, this.apiValue);
  final String label;
  final String apiValue;

  static Verification fromApi(String? v) => Verification.values.firstWhere(
    (e) => e.apiValue == v || e.name == v,
    orElse: () => Verification.documented,
  );
}

enum Gender { male, female }

/// Permissions the server computed for the viewer on one person.
class PersonCan {
  const PersonCan({
    required this.update,
    required this.direct,
    required this.addChild,
    this.reason,
  });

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
class Person {
  const Person({
    required this.id,
    required this.firstName,
    this.nickname,
    this.gender = Gender.male,
    this.isAlive = true,
    this.fatherId,
    this.motherId,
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
    this.nationalId,
    this.audioTitle,
    this.audioDuration,
    this.stage = 5,
    this.version = 1,
    this.hasNarration = false,
    this.narrationUrl,
    this.narrationPath,
    this.images = const [],
    this.masked = const [],
    this.can,
  });

  final int id;
  final String firstName;
  final String? nickname;
  final Gender gender;
  final bool isAlive;
  final int? fatherId;

  /// The mother's own record, for a child entered under his mother when the
  /// father is not recorded (otherwise the mother comes from the marriage).
  final int? motherId;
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

  /// الرقم الوطني (sensitive, like the phone: hidden from ordinary members).
  final String? nationalId;
  final String? audioTitle;
  final String? audioDuration;

  /// Documentation stage (1-5); see [kStages]. Existing records are stage 5.
  final int stage;

  /// Optimistic-lock version sent back on edit (server records).
  final int version;
  final bool hasNarration;

  /// Signed, expiring audio URL (person card only).
  final String? narrationUrl;

  /// The recording's copy on this device, when there is one.
  final String? narrationPath;

  /// Source pictures with signed, expiring URLs (person card only).
  final List<SourceImage> images;

  /// Fields the server withheld from this viewer (e.g. `phone`).
  final List<String> masked;

  /// The viewer's permissions on this person (person card only).
  final PersonCan? can;

  bool isMasked(String field) => masked.contains(field);

  /// «رحمه الله» / «رحمها الله».
  String get lifeLabel => isAlive
      ? 'على قيد الحياة'
      : (gender == Gender.female ? 'رحمها الله' : 'رحمه الله');

  String get displayName => nickname == null || nickname!.isEmpty
      ? firstName
      : '$firstName — $nickname';

  /// Name as it reads after the father link: «أبو بكر» becomes «أبي بكر» (genitive).
  String get asFather => firstName.startsWith('أبو ')
      ? 'أبي ${firstName.substring(4)}'
      : firstName;

  /// What joins this person to his father's name in a chain: a plain space for a
  /// male (the word «بن» is not written), « بنت » for a female.
  String get fatherLink => gender == Gender.female ? ' بنت ' : ' ';

  /// Human-friendly year, handling BCE values used for historical ancestors.
  static String formatYear(int? y) {
    if (y == null) return 'غير محدد';
    return y < 0 ? '${-y} ق.م' : '$y';
  }

  static const _unset = Object();

  Person copyWith({
    int? id,
    String? firstName,
    Object? nickname = _unset,
    Gender? gender,
    bool? isAlive,
    Object? fatherId = _unset,
    Object? motherId = _unset,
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
    Object? nationalId = _unset,
    Object? audioTitle = _unset,
    Object? audioDuration = _unset,
    int? stage,
    int? version,
    bool? hasNarration,
    String? narrationPath,
    List<SourceImage>? images,
    List<String>? masked,
    PersonCan? can,
  }) {
    T pick<T>(Object? v, T current) => identical(v, _unset) ? current : v as T;
    return Person(
      id: id ?? this.id,
      firstName: firstName ?? this.firstName,
      nickname: pick(nickname, this.nickname),
      gender: gender ?? this.gender,
      isAlive: isAlive ?? this.isAlive,
      fatherId: pick(fatherId, this.fatherId),
      motherId: pick(motherId, this.motherId),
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
      nationalId: pick(nationalId, this.nationalId),
      audioTitle: pick(audioTitle, this.audioTitle),
      audioDuration: pick(audioDuration, this.audioDuration),
      stage: stage ?? this.stage,
      version: version ?? this.version,
      hasNarration: hasNarration ?? this.hasNarration,
      narrationUrl: narrationUrl,
      narrationPath: narrationPath ?? this.narrationPath,
      images: images ?? this.images,
      masked: masked ?? this.masked,
      can: can ?? this.can,
    );
  }

  static String duration(int? seconds) {
    if (seconds == null) return '00:00';
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// A person from the API (snapshot row or full card).
  factory Person.fromApi(Map<String, dynamic> j) {
    final narration = j['narration'] as Map?;
    return Person(
      id: j['id'] as int,
      firstName: j['first_name'] as String,
      nickname: j['nickname'] as String?,
      gender: j['gender'] == 'female' ? Gender.female : Gender.male,
      isAlive: j['is_alive'] as bool? ?? true,
      fatherId: j['father_id'] as int?,
      motherId: j['mother_id'] as int?,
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
      nationalId: j['national_id'] as String?,
      audioTitle: narration?['title'] as String?,
      audioDuration: narration == null ? null : duration(narration['duration_sec'] as int?),
      narrationUrl: narration?['url'] as String?,
      images: [
        for (final i in (j['images'] as List? ?? const [])) SourceImage.fromApi((i as Map).cast<String, dynamic>()),
      ],
      stage: j['stage'] as int? ?? 5,
      version: j['version'] as int? ?? 1,
      hasNarration: j['has_narration'] as bool? ?? narration != null,
      masked: [for (final m in (j['masked'] as List? ?? const [])) '$m'],
      can: j['can'] is Map ? PersonCan.fromApi((j['can'] as Map).cast<String, dynamic>()) : null,
    );
  }

  /// Snapshot-row form, used for the on-device cache: exactly what the server
  /// puts in `/tree/snapshot` and `/tree/changes` rows. That includes the
  /// biography, the places and the source (the Prophet's chart reads his foster
  /// brothers from the biography), and never the private card-only fields
  /// (phone, national id, narration). Dropping a field here makes it vanish
  /// from the app on the next warm start, so keep it in step with
  /// `PersonLiteResource` (backend).
  Map<String, dynamic> toApiLite() => {
    'id': id,
    'first_name': firstName,
    'nickname': nickname,
    'gender': gender.name,
    'is_alive': isAlive,
    'father_id': fatherId,
    'mother_id': motherId,
    'marriage_id': marriageId,
    'birth_year': birthYear,
    'death_year': deathYear,
    'birth_place': birthPlace,
    'current_place': currentPlace,
    'burial_place': burialPlace,
    'verification': verification.apiValue,
    'verification_source': verificationSource,
    'is_locked': isLocked,
    'bio': bio,
    'stage': stage,
    'has_narration': hasNarration,
    'version': version,
    'masked': masked,
  };

  /// Writable fields in API form, for create/update payloads.
  Map<String, dynamic> toApiFields() => {
    'first_name': firstName,
    'nickname': nickname,
    'gender': gender.name,
    'is_alive': isAlive,
    'father_id': fatherId,
    'mother_id': motherId,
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
    'national_id': nationalId,
    'stage': stage,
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

  Map<String, dynamic> toJson() => {
    'id': id,
    'firstName': firstName,
    'nickname': nickname,
    'gender': gender.name,
    'isAlive': isAlive,
    'fatherId': fatherId,
    'motherId': motherId,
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
    'nationalId': nationalId,
    'audioTitle': audioTitle,
    'audioDuration': audioDuration,
    'stage': stage,
  };

  factory Person.fromJson(Map<String, dynamic> j) => Person(
    id: j['id'] as int,
    firstName: j['firstName'] as String,
    nickname: j['nickname'] as String?,
    gender: Gender.values.byName((j['gender'] as String?) ?? 'male'),
    isAlive: (j['isAlive'] as bool?) ?? true,
    fatherId: j['fatherId'] as int?,
    motherId: j['motherId'] as int?,
    marriageId: j['marriageId'] as int?,
    birthYear: j['birthYear'] as int?,
    deathYear: j['deathYear'] as int?,
    birthPlace: j['birthPlace'] as String?,
    currentPlace: j['currentPlace'] as String?,
    burialPlace: j['burialPlace'] as String?,
    verification: Verification.values.byName(
      (j['verification'] as String?) ?? 'documented',
    ),
    verificationSource: j['verificationSource'] as String?,
    isLocked: (j['isLocked'] as bool?) ?? false,
    bio: j['bio'] as String?,
    phone: j['phone'] as String?,
    nationalId: j['nationalId'] as String?,
    audioTitle: j['audioTitle'] as String?,
    audioDuration: j['audioDuration'] as String?,
    stage: (j['stage'] as int?) ?? 5,
  );
}

/// A picture kept as a source for a person (a page of a book or magazine).
class SourceImage {
  const SourceImage({
    required this.id,
    required this.title,
    this.url,
    this.path,
    this.file,
    this.thumbUrl,
    this.thumbPath,
  });
  final int id;
  final String title;

  /// Signed and expiring (person card only): the server's reading copy, a
  /// light JPEG of the same pixels (owner, 2026-12-25: the pictures were slow).
  final String? url;

  /// The copy on this device, when there is one.
  final String? path;

  /// Waiting on this device to be sent: the name of its file there.
  final String? file;

  /// The thumbnail (400 px on its long side), for the cards and the lists, and
  /// shown under the large picture until it has come.
  final String? thumbUrl;
  final String? thumbPath;

  /// The name of the device's copy.
  String get fileName => 'img_$id';

  /// The name of the device's thumbnail.
  String get thumbName => 'img_${id}_t';

  SourceImage withPath(String? path, {String? thumbPath}) =>
      SourceImage(id: id, title: title, url: url, path: path, file: file, thumbUrl: thumbUrl, thumbPath: thumbPath);

  factory SourceImage.fromApi(Map<String, dynamic> j) => SourceImage(
    id: j['id'] as int,
    title: j['title'] as String,
    url: j['url'] as String?,
    thumbUrl: j['thumb_url'] as String?,
  );
}
