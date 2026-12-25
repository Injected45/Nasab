import 'person.dart';

/// One of «الوثائق والمصادر» (owner, 2026-12-24): a picture of a document of
/// the family, such as a family tree written by hand, that every member reads,
/// with the persons it tells of. Only the super admin adds, edits and deletes.
class FamilyDocument {
  const FamilyDocument({
    required this.id,
    required this.title,
    this.note,
    this.personIds = const [],
    this.ext = '',
    this.createdAt,
    this.url,
    this.path,
    this.file,
    this.thumbUrl,
    this.thumbPath,
  });

  final int id;
  final String title;

  /// Who wrote it, when, where it was found.
  final String? note;

  /// The persons it names that this account sees.
  final List<int> personIds;
  final String ext;
  final DateTime? createdAt;

  /// Signed and expiring (`GET /documents`, for the web).
  final String? url;

  /// The copy on this device, when there is one.
  final String? path;

  /// Waiting on this device to be sent: the name of its file there.
  final String? file;

  /// The thumbnail, by link (the web) or on this device ([SourceImage.thumbUrl]).
  final String? thumbUrl;
  final String? thumbPath;

  static const maxTitle = 150;
  static const maxNote = 2000;

  /// The largest picture the server accepts (20 MB).
  static const maxBytes = 20 * 1024 * 1024;

  /// The name of the device's copy. Its own prefix: a document's id may also
  /// be a source picture's.
  String get fileName => 'doc_$id';

  /// The name of the device's thumbnail.
  String get thumbName => 'doc_${id}_t';

  /// What the picture widgets read.
  SourceImage get picture =>
      SourceImage(id: id, title: title, url: url, path: path, thumbUrl: thumbUrl, thumbPath: thumbPath);

  FamilyDocument copyWith({
    String? title,
    String? Function()? note,
    List<int>? personIds,
    String? Function()? url,
    String? Function()? path,
    String? Function()? thumbUrl,
    String? Function()? thumbPath,
  }) =>
      FamilyDocument(
        id: id,
        title: title ?? this.title,
        note: note == null ? this.note : note(),
        personIds: personIds ?? this.personIds,
        ext: ext,
        createdAt: createdAt,
        url: url == null ? this.url : url(),
        path: path == null ? this.path : path(),
        file: file,
        thumbUrl: thumbUrl == null ? this.thumbUrl : thumbUrl(),
        thumbPath: thumbPath == null ? this.thumbPath : thumbPath(),
      );

  /// [f]: the fields of an edit, as sent (`title`, `note`, `person_ids`).
  FamilyDocument edited(Map<String, dynamic> f) => copyWith(
    title: f['title'] as String?,
    note: f.containsKey('note') ? () => f['note'] as String? : null,
    personIds: f.containsKey('person_ids') ? idsOf(f['person_ids']) : null,
  );

  static List<int> idsOf(Object? v) => [for (final i in (v as List? ?? const [])) i as int];

  factory FamilyDocument.fromApi(Map<String, dynamic> j) => FamilyDocument(
    id: j['id'] as int,
    title: j['title'] as String? ?? '',
    note: j['note'] as String?,
    personIds: idsOf(j['person_ids']),
    ext: j['ext'] as String? ?? '',
    createdAt: DateTime.tryParse(j['created_at'] as String? ?? '')?.toLocal(),
    url: j['url'] as String?,
    thumbUrl: j['thumb_url'] as String?,
  );
}
