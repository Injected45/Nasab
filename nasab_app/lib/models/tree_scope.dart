/// The part of the tree an account sees, as the server sends it beside the
/// rows (backend `TreeScope`, owner 2026-12-21): its own line up to a chosen
/// ancestor and its own descendants. The rows hold nothing beyond it; this
/// says what the app needs about the names above the ceiling, ids only: how
/// many generations lie between كعب and the ceiling, and who they are, so that
/// generations are counted and the living lines known as on the whole tree.
class TreeScopeInfo {
  const TreeScopeInfo({
    required this.hash,
    required this.topId,
    required this.topDepth,
    required this.throughKaab,
    this.above = const [],
  });

  /// Sent back with every delta: the server answers 410 when the part changed.
  final String hash;

  /// The ceiling: the first of the line on this device.
  final int? topId;

  /// Generations from كعب (or from the first of a line that does not pass
  /// through him) down to the ceiling.
  final int topDepth;
  final bool throughKaab;

  /// The ids above the ceiling, nearest first, up to كعب.
  final List<int> above;

  factory TreeScopeInfo.fromApi(Map<String, dynamic> j) => TreeScopeInfo(
    hash: j['hash'] as String,
    topId: j['top_id'] as int?,
    topDepth: j['top_depth'] as int? ?? 0,
    throughKaab: j['through_kaab'] == true,
    above: [for (final id in (j['above'] as List? ?? const [])) id as int],
  );

  static TreeScopeInfo? maybe(Object? j) => j is Map ? TreeScopeInfo.fromApi(j.cast<String, dynamic>()) : null;

  Map<String, dynamic> toApi() => {
    'hash': hash,
    'top_id': topId,
    'top_depth': topDepth,
    'through_kaab': throughKaab,
    'above': above,
  };
}
