import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../theme/app_theme.dart';
import 'chat_models.dart';
import 'chat_store.dart';

/// The chat's own shades, from the app's palette.
abstract final class ChatColors {
  static const brand = AppColors.emerald700;
  static const brandDeep = AppColors.emerald900;
  static const brandSoft = AppColors.emerald100;
  static const onFill = Colors.white;
  static const ink = AppColors.ink900;
  static const muted = AppColors.ink500;
  static const surface = Colors.white;
  static const stroke = AppColors.border;
  static const well = AppColors.sand100;
  static const success = Color(0xFF15803D);
  static const danger = AppColors.danger;
  static const dangerSoft = AppColors.dangerBg;

  /// Six tones a name is given one of, always the same one.
  static const tones = [
    AppColors.emerald700,
    Color(0xFF15803D),
    Color(0xFF1D6FA3),
    AppColors.gold600,
    AppColors.danger,
    AppColors.emerald900,
  ];
}

const _months = [
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', //
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

String chatTime(DateTime? t) =>
    t == null ? '' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String chatDate(DateTime? t) => t == null ? '' : '${t.day} ${_months[t.month - 1]} ${t.year}';

/// The time today, «أمس» yesterday, else the date.
String chatDayStamp(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final days = today.difference(DateUtils.dateOnly(t)).inDays;
  if (days == 0) return chatTime(t);
  if (days == 1) return 'أمس';
  return chatDate(t);
}

String chatCount(int n) => n > 99 ? '٩٩+' : '$n';

/// «رسالة جديدة» / «رسالتان جديدتان» / «٣ رسائل جديدة» / «١١ رسالة جديدة».
String chatUnreadLabel(int n) => switch (n) {
  1 => 'رسالة جديدة',
  2 => 'رسالتان جديدتان',
  >= 3 && <= 10 => '$n رسائل جديدة',
  _ => '$n رسالة جديدة',
};

/// The first letter of a name in a circle of its own tone.
class ChatAvatar extends StatelessWidget {
  const ChatAvatar({super.key, required this.name, this.size = 30});

  final String name;
  final double size;

  static Color toneFor(String name) {
    var h = 0;
    for (final c in name.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return ChatColors.tones[h % ChatColors.tones.length];
  }

  static String initialFor(String name) {
    for (final part in name.trim().split(RegExp(r'\s+'))) {
      if (part.isNotEmpty) return part.characters.first;
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: name,
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: toneFor(name), shape: BoxShape.circle),
      child: Text(
        initialFor(name),
        style: TextStyle(fontSize: size * 0.44, fontWeight: FontWeight.w900, color: ChatColors.onFill, height: 1),
      ),
    ),
  );
}

/// A message of up to three emoji and nothing else is shown large.
bool isEmojiOnly(String body) {
  final s = body.trim();
  if (s.isEmpty) return false;
  var glyphs = 0;
  for (final ch in s.characters) {
    if (ch.trim().isEmpty) continue;
    if (!_looksEmoji(ch)) return false;
    glyphs++;
    if (glyphs > 3) return false;
  }
  return glyphs > 0;
}

bool _looksEmoji(String ch) {
  final r = ch.runes.first;
  return (r >= 0x1F300 && r <= 0x1FAFF) ||
      (r >= 0x2600 && r <= 0x27BF) ||
      (r >= 0x1F000 && r <= 0x1F0FF) ||
      r == 0x2764 ||
      (r >= 0xFE00 && r <= 0xFE0F) ||
      (r >= 0x1F1E6 && r <= 0x1F1FF);
}

/// A new bubble rises into place.
class ChatEntrance extends StatefulWidget {
  const ChatEntrance({super.key, required this.child});
  final Widget child;

  @override
  State<ChatEntrance> createState() => _ChatEntranceState();
}

class _ChatEntranceState extends State<ChatEntrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) _c.duration = Duration.zero;
      _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: t,
      child: AnimatedBuilder(
        animation: t,
        builder: (context, child) => Transform.translate(offset: Offset(0, 8 * (1 - t.value)), child: child),
        child: widget.child,
      ),
    );
  }
}

/// A small red count beside a room's name.
class SegmentCount extends StatelessWidget {
  const SegmentCount({super.key, required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 6),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      constraints: const BoxConstraints(minWidth: 18),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: ChatColors.danger, borderRadius: BorderRadius.circular(999)),
      child: Text(
        chatCount(count),
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: ChatColors.onFill, height: 1.2),
      ),
    );
  }
}

/// The green count of a conversation in a list.
class ThreadUnreadBadge extends StatelessWidget {
  const ThreadUnreadBadge({super.key, required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Semantics(
      label: chatUnreadLabel(count),
      child: Container(
        margin: const EdgeInsetsDirectional.only(start: 4),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        constraints: const BoxConstraints(minWidth: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: ChatColors.success, borderRadius: BorderRadius.circular(999)),
        child: Text(
          chatCount(count),
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: ChatColors.onFill, height: 1.2),
        ),
      ),
    );
  }
}

/// A recording in a bubble: play/stop and its length. It is played from the
/// device's copy (kept once heard, so it plays offline after), or from a
/// link in a browser.
class VoiceBubble extends StatefulWidget {
  const VoiceBubble({super.key, required this.message, required this.tone});
  final ChatMessage message;
  final Color tone;

  @override
  State<VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<VoiceBubble> {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _state;
  bool _busy = false;
  bool _playing = false;

  @override
  void dispose() {
    _state?.cancel();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_busy) return;
    if (_playing) {
      await _player?.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final from = await context.read<ChatStore>().voiceOf(widget.message);
      if (!mounted) return;
      if (from.path == null && from.url == null) return;
      final p = _player ??= AudioPlayer();
      _state ??= p.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed && mounted) setState(() => _playing = false);
      });
      await (from.path != null ? p.setFilePath(from.path!) : p.setUrl(from.url!));
      unawaited(p.play());
      if (mounted) setState(() => _playing = true);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _playing = false);
    } catch (_) {
      if (mounted) setState(() => _playing = false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _length {
    final s = ((widget.message.voiceMs ?? 0) / 1000).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.tone;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: _playing ? 'إيقاف' : 'تشغيل',
          child: InkResponse(
            onTap: _toggle,
            radius: 22,
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: _busy
                  ? SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: tone))
                  : Icon(_playing ? Icons.stop_circle_outlined : Icons.play_circle_outline, size: 26, color: tone),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(Icons.graphic_eq, size: 16, color: tone),
        const SizedBox(width: 4),
        Text(_length, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tone)),
      ],
    );
  }
}

/// رموز: a panel of emoji in four groups, and a key that deletes one.
class EmojiPanel extends StatefulWidget {
  const EmojiPanel({super.key, required this.onPick, required this.onBackspace, this.maxHeight = 250});

  final void Function(String emoji) onPick;
  final VoidCallback onBackspace;
  final double maxHeight;

  @override
  State<EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends State<EmojiPanel> {
  int _group = 0;

  static const _tabs = ['وجوه', 'إيماءات ودعاء', 'قلوب', 'مناسبات'];

  static const _groups = [
    ['😀', '😃', '😄', '😁', '😊', '🙂', '😉', '😍', '🥰', '😘', '😂', '🤣', '🙃', '😌', '😔', //
      '😢', '😭', '😡', '🤔', '😴', '🤗', '😇', '🥺', '😎', '🤩', '😅', '😳', '🙄', '😏', '🤨'],
    ['👍', '👎', '👌', '✌️', '🤲', '🙏', '🤝', '👏', '💪', '👋', '☝️', '✋', '🖐️', '🤞', '🫶', //
      '🫡', '🙌', '🤦', '🤷', '💐'],
    ['❤️', '🩷', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '🤎', '💔', '❣️', '💕', '💞', '💓', //
      '💗', '💖', '💘', '💝', '💟'],
    ['🎉', '🎊', '🎁', '🌹', '🕌', '📿', '☪️', '🌙', '⭐', '✨', '🔥', '💯', '✅', '❌', '⚠️', //
      '📌', '📞', '🏠', '🚗', '☕', '🍰', '🌴', '🕋', '📅', '💰', '📄', '🔔', '👨‍👩‍👦', '🧒', '👴'],
  ];

  @override
  Widget build(BuildContext context) {
    final group = _groups[_group];
    return Container(
      height: widget.maxHeight,
      decoration: const BoxDecoration(
        color: ChatColors.well,
        border: Border(top: BorderSide(color: ChatColors.stroke)),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsetsDirectional.symmetric(horizontal: 12, vertical: 4),
              itemCount: _tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (context, i) {
                final on = i == _group;
                return ChoiceChip(
                  label: Text(_tabs[i]),
                  selected: on,
                  onSelected: (_) => setState(() => _group = i),
                  visualDensity: VisualDensity.compact,
                  labelStyle: TextStyle(fontSize: 12, fontWeight: on ? FontWeight.w800 : FontWeight.w600),
                );
              },
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 48,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: group.length,
              itemBuilder: (context, i) => InkWell(
                onTap: () => widget.onPick(group[i]),
                borderRadius: BorderRadius.circular(10),
                child: Center(child: Text(group[i], style: const TextStyle(fontSize: 24))),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 12, bottom: 4),
              child: IconButton(
                onPressed: widget.onBackspace,
                icon: const Icon(Icons.backspace_outlined, size: 20),
                tooltip: 'حذف حرف',
                visualDensity: VisualDensity.compact,
                color: ChatColors.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
