import '../models/family_document.dart';
import '../models/person.dart';
import '../models/suggestion.dart';
import 'repositories/family_repository.dart';

/// Pictures and the recording of one person, without links: the device keeps
/// the files themselves (`MediaStore`).
class PersonMedia {
  const PersonMedia({this.narration, this.images = const []});
  final NarrationInfo? narration;
  final List<SourceImage> images;

  PersonMedia copyWith({NarrationInfo? Function()? narration, List<SourceImage>? images}) =>
      PersonMedia(narration: narration == null ? this.narration : narration(), images: images ?? this.images);

  factory PersonMedia.fromApi(Map<String, dynamic> j) => PersonMedia(
    narration: j['narration'] == null ? null : NarrationInfo.fromApi((j['narration'] as Map).cast<String, dynamic>()),
    images: [for (final i in (j['images'] as List? ?? const [])) SourceImage.fromApi((i as Map).cast<String, dynamic>())],
  );

  bool get isEmpty => narration == null && images.isEmpty;
}

class NarrationInfo {
  const NarrationInfo({required this.title, this.key = '', this.ext = '', this.durationSec, this.file});
  final String title;

  /// Changes when the recording is replaced.
  final String key;
  final String ext;
  final int? durationSec;

  /// Waiting on this device to be sent: the name of its file there.
  final String? file;

  factory NarrationInfo.fromApi(Map<String, dynamic> j) => NarrationInfo(
    title: j['title'] as String? ?? '',
    key: j['key'] as String? ?? '',
    ext: j['ext'] as String? ?? '',
    durationSec: j['duration_sec'] as int?,
  );

  /// The name of the device's copy for person [personId].
  String fileName(int personId) => 'nar_${personId}_$key${ext.isEmpty ? '' : '.$ext'}';
}

/// What the app shows that is not in the tree rows (`GET /offline`), kept on
/// the device as the server sent it. Every section is already filtered for this
/// account; one it may not see is absent.
class OfflinePack {
  OfflinePack(this._sections);

  /// name → {hash, data}
  final Map<String, dynamic> _sections;

  static const _secret = {'private', 'requests', 'users', 'suggestions'};

  Iterable<Map<String, dynamic>> _rows(String name) =>
      [for (final e in ((_sections[name] as Map?)?['data'] as List? ?? const [])) (e as Map).cast<String, dynamic>()];

  /// What the device holds, so that the server sends only what changed.
  Map<String, String> get hashes => {for (final e in _sections.entries) e.key: (e.value as Map)['hash'] as String};

  /// Whether the phones and national ids are here. Without them an unknown
  /// phone is not the same as no phone.
  bool get hasPrivate => _sections.containsKey('private');
  bool get hasUsers => _sections.containsKey('users');

  /// Person id → `phone` and `national_id`.
  late final Map<int, Map<String, dynamic>> private = {
    for (final r in _rows('private')) r['id'] as int: {'phone': r['phone'], 'national_id': r['national_id']},
  };

  late final Map<int, PersonMedia> media = {for (final r in _rows('media')) r['id'] as int: PersonMedia.fromApi(r)};

  /// An approver: what waits for a decision. Anyone else: his own proposals.
  late final List<ChangeRequestItem> requests = _rows('requests').map(ChangeRequestItem.fromApi).toList();

  late final List<UserAccount> users = _rows('users').map(UserAccount.fromApi).toList();

  /// A super admin: every suggestion. Anyone else: his own. Newest first.
  late final List<Suggestion> suggestions = _rows('suggestions').map(Suggestion.fromApi).toList();

  /// «الوثائق والمصادر»: every account has them all. Newest first.
  late final List<FamilyDocument> documents = _rows('documents').map(FamilyDocument.fromApi).toList();

  late final Map<int, UserActivity> activity = {
    for (final r in _rows('activity')) r['user_id'] as int: UserActivity.fromApi(r),
  };

  late final Map<int, List<AuditEntry>> history = {
    for (final r in _rows('history'))
      r['person_id'] as int: [
        for (final e in (r['data'] as List? ?? const [])) AuditEntry.fromApi((e as Map).cast<String, dynamic>()),
      ],
  };

  /// The names of the files that belong on the device, in the order they are
  /// fetched: the light thumbnails first, so that every list shows its
  /// pictures at once, then the pictures to read, then the recordings.
  Map<String, MediaFile> get files {
    final images = [for (final m in media.values) ...m.images];
    return {
      for (final d in documents) d.thumbName: MediaFile.document(d.id, thumb: true),
      for (final i in images) i.thumbName: MediaFile.image(i.id, thumb: true),
      for (final d in documents) d.fileName: MediaFile.document(d.id),
      for (final i in images) i.fileName: MediaFile.image(i.id),
      for (final e in media.entries)
        if (e.value.narration case final n?) n.fileName(e.key): MediaFile.narration(e.key),
    };
  }

  /// [answer]: the server's sections; one without data has not changed, and
  /// one that is missing is not for this account any more.
  OfflinePack updatedWith(Map<String, dynamic> answer) => OfflinePack({
    for (final e in answer.entries)
      if ((e.value as Map).containsKey('data'))
        e.key: e.value
      else if (_sections.containsKey(e.key))
        e.key: _sections[e.key],
  });

  /// [secret]: the part with phones, kept in the device's secure storage.
  Map<String, dynamic> toJson({required bool secret}) => {
    for (final e in _sections.entries)
      if (_secret.contains(e.key) == secret) e.key: e.value,
  };
}

enum MediaKind { image, narration, document }

/// A file of the server the device wants a copy of.
class MediaFile {
  const MediaFile.image(this.id, {this.thumb = false}) : kind = MediaKind.image;
  const MediaFile.narration(this.id) : kind = MediaKind.narration, thumb = false;
  const MediaFile.document(this.id, {this.thumb = false}) : kind = MediaKind.document;

  /// The picture's or the document's id, or the id of the person who has the recording.
  final int id;
  final MediaKind kind;

  /// The picture's thumbnail (`?size=thumb`), not the picture to read.
  final bool thumb;

  bool get isImage => kind == MediaKind.image;
}
