/// Where a suggestion stands, as the administration and its author call it.
enum SuggestionStatus {
  fresh('new', 'جديد', 'أُرسل'),
  read('read', 'مقروء', 'قرأته الإدارة'),
  done('done', 'تمت المتابعة', 'تمت متابعته');

  const SuggestionStatus(this.apiValue, this.adminLabel, this.authorLabel);
  final String apiValue;

  /// In «مقترحات الأعضاء».
  final String adminLabel;

  /// In «مقترحاتي».
  final String authorLabel;

  static SuggestionStatus fromApi(String? v) => values.firstWhere((s) => s.apiValue == v, orElse: () => fresh);
}

/// A subscriber's suggestion to the administration (owner, 2026-12-23):
/// «مقترحاتي» for him, «مقترحات الأعضاء» for a super admin, who marks it and
/// may answer in writing.
class Suggestion {
  const Suggestion({
    required this.id,
    required this.title,
    required this.body,
    this.status = SuggestionStatus.fresh,
    this.reply,
    this.repliedAt,
    this.createdAt,
    this.authorId,
    this.authorName,
  });

  /// Its most: the server counts the same way ([letters]).
  static const maxTitle = 30;
  static const maxBody = 400;
  static const maxReply = 400;

  /// Letters as the server counts them (code points; a mark is one more).
  static int letters(String s) => s.runes.length;

  final int id;
  final String title;
  final String body;
  final SuggestionStatus status;
  final String? reply;
  final DateTime? repliedAt;
  final DateTime? createdAt;
  final int? authorId;

  /// The account's name as the administration typed it.
  final String? authorName;

  factory Suggestion.fromApi(Map<String, dynamic> j) {
    final author = (j['author'] as Map?)?.cast<String, dynamic>();
    DateTime? at(String k) => j[k] == null ? null : DateTime.parse(j[k] as String).toLocal();
    return Suggestion(
      id: j['id'] as int,
      title: j['title'] as String? ?? '',
      body: j['body'] as String? ?? '',
      status: SuggestionStatus.fromApi(j['status'] as String?),
      reply: j['reply'] as String?,
      repliedAt: at('replied_at'),
      createdAt: at('created_at'),
      authorId: author?['id'] as int?,
      authorName: author?['name'] as String?,
    );
  }

  /// What a write of the administration makes of it (SuggestionController::update).
  Suggestion marked({String? status, bool replies = false, String? reply, DateTime? at}) {
    var now = this.status == SuggestionStatus.fresh ? SuggestionStatus.read : this.status;
    if (status == SuggestionStatus.done.apiValue) now = SuggestionStatus.done;
    final text = (reply ?? '').trim();
    return Suggestion(
      id: id,
      title: title,
      body: body,
      status: now,
      reply: replies ? (text.isEmpty ? null : text) : this.reply,
      repliedAt: replies ? (text.isEmpty ? null : (text == this.reply ? repliedAt : at)) : repliedAt,
      createdAt: createdAt,
      authorId: authorId,
      authorName: authorName,
    );
  }
}
