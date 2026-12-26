import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/page_header.dart';
import 'chat_models.dart';
import 'chat_picture.dart';
import 'chat_store.dart';
import 'chat_widgets.dart';
import 'voice_recorder.dart';

/// Lets the shell's back button close an open conversation first.
class ChatBackController {
  bool Function()? _handler;

  /// True when it closed something.
  bool handle() => _handler?.call() ?? false;
}

/// المحادثات, ported from the العدايل app: المجلس for everyone, and the
/// private side: a subscriber's conversations (the administration, and the
/// other subscribers, which the administration never reads), or for the
/// administration the inbox of every subscriber's thread.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.onBack, this.controller});
  final VoidCallback? onBack;
  final ChatBackController? controller;

  /// The device's picture picker: a file name and its bytes, or null when
  /// cancelled. Tests replace it (the system picker cannot run there).
  static Future<(String, Uint8List)?> Function() pickImage = _pickFromDevice;

  static Future<(String, Uint8List)?> _pickFromDevice() async {
    final file = (await FilePicker.pickFiles(type: FileType.image)).firstOrNull;
    return file == null ? null : (file.name, await file.readAsBytes());
  }

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

enum _Room { hall, private, direct }

class _ChatScreenState extends State<ChatScreen> {
  late final ChatStore _chat = context.read<ChatStore>();
  final _input = TextEditingController();
  final _scroll = ScrollController();
  _Room _room = _Room.hall;
  final Set<int> _selected = {};

  VoiceRecorder? _recorder;
  bool _recording = false;
  Duration _recFor = Duration.zero;
  Timer? _recTick;

  int? _peer;
  String _peerName = '';
  int? _thread;
  String _threadName = '';

  /// The room's read mark when it was opened: the «رسائل جديدة» line stays
  /// there while it is read.
  int _unreadFrom = 0;
  final Map<ChatRoomKey, int> _newestSeen = {};

  bool _shown = false;
  bool _missed = false;
  int _lastLength = 0;

  // An open room is read often while it talks, less once it is quiet.
  static const _live = Duration(milliseconds: 1500);
  static const _idle = Duration(seconds: 4);
  static const _liveFor = Duration(seconds: 60);
  static const _sweepEvery = 8;
  Timer? _poll;
  Duration _cadence = _live;
  int _quiet = 0;
  int _tick = 0;
  bool _polling = false;

  ChatRoomKey? get _key {
    if (_room == _Room.hall) return const ChatRoomKey.hall();
    if (_room == _Room.direct && _peer != null) return ChatRoomKey.direct(_peer!);
    if (_room == _Room.private && _thread != null) return ChatRoomKey.board(_thread);
    return null;
  }

  @override
  void initState() {
    super.initState();
    _chat.addListener(_onChat);
    widget.controller?._handler = _back;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown == _shown) return;
    _shown = shown;
    _chat.screenOpen = shown;
    if (shown) {
      if (_missed) {
        _missed = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      }
      _open();
    } else {
      _stopPoll();
    }
  }

  @override
  void dispose() {
    if (_shown) _chat.screenOpen = false;
    _chat.removeListener(_onChat);
    if (widget.controller?._handler == _back) widget.controller?._handler = null;
    _stopPoll();
    _recTick?.cancel();
    unawaited(_recorder?.dispose());
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChat() {
    if (!mounted) return;
    if (!_shown) {
      _missed = true;
      return;
    }
    final key = _key;
    final length = key == null ? 0 : _chat.messagesOf(key).length;
    if (length > _lastLength) _toBottom();
    _lastLength = length;
    setState(() {});
  }

  bool _back() {
    if (_selected.isNotEmpty) {
      setState(_selected.clear);
      return true;
    }
    if (_room == _Room.direct) {
      _closeRoom(() {
        _room = _Room.private;
        _peer = null;
      });
      return true;
    }
    if (_room == _Room.private && _thread != null) {
      _closeRoom(() => _thread = null);
      return true;
    }
    return false;
  }

  /// Opens what the room selection now shows, and starts reading it.
  void _open() {
    _stopPoll();
    if (!_shown) return;
    final key = _key;
    if (key == null) {
      unawaited(_chat.loadLists());
      return;
    }
    _unreadFrom = _markOf(key);
    _lastLength = _chat.messagesOf(key).length;
    if (_chat.hasRoom(key)) {
      unawaited(_chat.pollRoom(key));
      _toBottom();
    } else {
      unawaited(_chat.loadRoom(key));
    }
    _quiet = 0;
    _restartAt(_live);
  }

  void _closeRoom(VoidCallback change) {
    setState(() {
      _selected.clear();
      change();
    });
    _open();
  }

  int _markOf(ChatRoomKey key) {
    final m = _chat.marks;
    return switch (key.room) {
      'hall' => m.hall,
      'board' => m.board[key.withId] ?? 0,
      _ => m.direct[key.withId] ?? 0,
    };
  }

  void _restartAt(Duration d) {
    if (_poll != null && _cadence == d) return;
    _cadence = d;
    _poll?.cancel();
    _poll = Timer.periodic(d, (_) => unawaited(_pollTick()));
  }

  void _stopPoll() {
    _poll?.cancel();
    _poll = null;
  }

  void _wake() {
    _quiet = 0;
    if (_shown && _key != null) _restartAt(_live);
  }

  Future<void> _pollTick() async {
    final key = _key;
    if (!_shown || key == null || _polling) return;
    // Behind another app the room rests; the next tick after a return reads it.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    _polling = true;
    try {
      _tick++;
      final changed = await _chat.pollRoom(key, sweep: _tick % _sweepEvery == 0);
      if (!mounted) return;
      if (changed) {
        _wake();
      } else {
        _quiet++;
        if (_quiet * _cadence.inMilliseconds >= _liveFor.inMilliseconds) _restartAt(_idle);
      }
    } finally {
      _polling = false;
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- Writing ----

  Future<void> _send() async {
    final key = _key;
    final body = _input.text.trim();
    if (key == null || body.isEmpty) return;
    _input.clear();
    _wake();
    final error = await _chat.send(key, body);
    if (!mounted) return;
    if (error != null) {
      if (_input.text.isEmpty) _input.text = body;
      _say(error);
    }
  }

  Future<void> _startRec() async {
    if (_recording) return;
    final recorder = _recorder ??= VoiceRecorder();
    final refused = await recorder.start();
    if (!mounted) return;
    if (refused != null) {
      _say(refused);
      return;
    }
    setState(() {
      _recording = true;
      _recFor = Duration.zero;
    });
    _recTick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      setState(() => _recFor = recorder.elapsed);
      if (_recFor >= VoiceRecorder.maxLength) unawaited(_stopRec());
    });
  }

  Future<void> _stopRec() async {
    if (!_recording) return;
    _recTick?.cancel();
    _recTick = null;
    setState(() => _recording = false);
    final clip = await _recorder?.stop();
    if (!mounted) return;
    final key = _key;
    if (clip == null || key == null) {
      _say('المقطع قصير جداً');
      return;
    }
    _wake();
    final error = await _chat.sendVoice(key, clip.bytes, clip.name, clip.ms);
    if (mounted && error != null) _say(error);
  }

  Future<void> _cancelRec() async {
    _recTick?.cancel();
    _recTick = null;
    if (mounted) setState(() => _recording = false);
    await _recorder?.cancel();
  }

  /// A picture from the device, with words under it if he wants (owner,
  /// 2026-12-25). What he had typed becomes its words.
  Future<void> _pickImage() async {
    final key = _key;
    if (key == null) return;
    final picked = await ChatScreen.pickImage();
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
    if (bytes.length > kMaxChatImageBytes) {
      _say('الصورة أكبر من 15 ميغابايت. اختر صورة أصغر.');
      return;
    }
    final typed = _input.text.trim();
    final caption = await showDialog<String>(
      context: context,
      builder: (_) => _ImageSendDialog(bytes: bytes, caption: typed),
    );
    if (caption == null || !mounted || _key != key) return;
    if (typed.isNotEmpty && _input.text.trim() == typed) _input.clear();
    _wake();
    final error = await _chat.sendImage(key, bytes, name, caption: caption.trim());
    if (mounted && error != null) _say(error);
  }

  // ---- Deleting ----

  Future<bool> _confirm(String title, String body, String confirm, {bool red = false}) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: red ? const Icon(Icons.delete_sweep_outlined, color: ChatColors.danger) : null,
        title: Text(title),
        content: Text(body, style: const TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: const Text('إلغاء')),
          FilledButton(
            style: red ? FilledButton.styleFrom(backgroundColor: ChatColors.danger) : null,
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    return sure == true && mounted;
  }

  Future<void> _delete(ChatMessage m) async {
    if (!await _confirm('حذف الرسالة؟', 'ستختفي الكلمات نهائياً ويبقى مكانها ظاهراً في المحادثة.', 'حذف')) return;
    final error = await _chat.delete(m);
    if (mounted && error != null) _say(error);
  }

  /// A long press on a message: copy its words, or choose a part of them
  /// (owner, 2026-12-25: «نسخ اي جمله في المحادثات»), choose several, and,
  /// where he may, delete it. A message that waits, or that the server
  /// refused, can also be sent again or dropped.
  Future<void> _messageMenu(ChatMessage m, bool canDelete) async {
    final words = m.body.isNotEmpty;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (words) ...[
                ListTile(
                  key: const Key('chat-copy'),
                  leading: const Icon(Icons.copy_rounded, color: ChatColors.brand),
                  title: const Text('نسخ'),
                  onTap: () => Navigator.of(sheet).pop('copy'),
                ),
                ListTile(
                  key: const Key('chat-select-text'),
                  leading: const Icon(Icons.text_fields_rounded, color: ChatColors.brand),
                  title: const Text('تحديد جزء من النص'),
                  onTap: () => Navigator.of(sheet).pop('part'),
                ),
              ],
              if (!m.pending)
                ListTile(
                  key: const Key('chat-select-many'),
                  leading: const Icon(Icons.checklist, color: ChatColors.brand),
                  title: const Text('تحديد رسائل'),
                  onTap: () => Navigator.of(sheet).pop('many'),
                ),
              if (m.refused != null)
                ListTile(
                  leading: const Icon(Icons.refresh_rounded, color: ChatColors.brand),
                  title: const Text('إعادة المحاولة'),
                  onTap: () => Navigator.of(sheet).pop('retry'),
                ),
              if (m.pending || canDelete)
                ListTile(
                  key: const Key('chat-delete-one'),
                  leading: const Icon(Icons.delete_outline, color: ChatColors.danger),
                  title: const Text('حذف هذه الرسالة'),
                  onTap: () => Navigator.of(sheet).pop('delete'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.body));
        if (mounted) _say('نُسخ النص');
      case 'part':
        await showDialog<void>(context: context, builder: (_) => _SelectTextDialog(text: m.body));
      case 'many':
        setState(
          () => _selected
            ..clear()
            ..add(m.id),
        );
      case 'retry':
        final error = await _chat.retry(m.pendingKey!);
        if (mounted && error != null) _say(error);
      case 'delete':
        if (m.pending) {
          await _chat.discard(m.pendingKey!);
        } else {
          await _delete(m);
        }
    }
  }

  void _toggle(ChatMessage m) => setState(() {
    if (!_selected.remove(m.id)) _selected.add(m.id);
  });

  bool _mayDelete(ChatMessage m, ChatRoomKey key) => !m.deleted && (m.mine || (_chat.isStaff && !key.isDirect));

  /// The words of the chosen messages, in their order: one alone as it is,
  /// several each under its author's name.
  Future<void> _copySelected() async {
    final key = _key;
    if (key == null) return;
    final chosen = [
      for (final m in _chat.messagesOf(key))
        if (_selected.contains(m.id) && !m.deleted && m.body.isNotEmpty) m,
    ];
    if (chosen.isEmpty) {
      _say('لا نص في الرسائل المحددة');
      return;
    }
    final text = chosen.length == 1
        ? chosen.single.body
        : chosen.map((m) => '${m.mine ? _chat.myName : m.authorName}: ${m.body}').join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(_selected.clear);
    _say(chosen.length == 1 ? 'نُسخ النص' : 'نُسخت ${chosen.length} رسالة');
  }

  void _selectAll() {
    final key = _key;
    if (key == null) return;
    setState(() {
      _selected
        ..clear()
        ..addAll([
          for (final m in _chat.messagesOf(key))
            if (!m.deleted && !m.pending) m.id,
        ]);
    });
  }

  Future<void> _deleteSelected() async {
    final key = _key;
    final ids = _selected.toSet();
    if (key == null || ids.isEmpty) return;
    if (!await _confirm('حذف ${ids.length} رسالة؟', 'ستختفي الكلمات نهائياً ويبقى مكانها ظاهراً في المحادثة.', 'حذف', red: true)) {
      return;
    }
    final error = await _chat.deleteMany([
      for (final m in _chat.messagesOf(key))
        if (ids.contains(m.id)) m,
    ]);
    if (!mounted) return;
    if (error != null) {
      _say(error);
      return;
    }
    setState(_selected.clear);
    _say('حُذفت ${ids.length} رسالة');
  }

  Future<void> _clearThread() async {
    final thread = _thread;
    if (thread == null) return;
    if (!await _confirm(
      'مسح المحادثة مع $_threadName؟',
      'ستُحذف كل الرسائل في هذه المحادثة نهائيًا، من عندك ومن عند المشترك، ولا يمكن التراجع عن ذلك.',
      'مسح',
      red: true,
    )) {
      return;
    }
    final (n, error) = await _chat.clearThread(thread);
    if (!mounted) return;
    if (error != null) {
      _say(error);
      return;
    }
    _closeRoom(() => _thread = null);
    _say('مُسحت المحادثة ($n رسالة)');
  }

  Future<void> _clearAll(int threads) async {
    if (!await _confirm(
      'مسح كل الرسائل الخاصة؟',
      'ستُحذف كل المحادثات بين الإدارة والمشتركين ($threads محادثة) نهائيًا، من عندك ومن عندهم، ولا يمكن التراجع عن ذلك. المحادثة الجماعية لا تتأثر.',
      'مسح',
      red: true,
    )) {
      return;
    }
    final (n, error) = await _chat.clearAll();
    if (mounted) _say(error ?? 'مُسحت كل الرسائل الخاصة ($n رسالة)');
  }

  // ---- Opening conversations ----

  void _openThread(int userId, String name) {
    setState(() {
      _selected.clear();
      _room = _Room.private;
      _thread = userId;
      _threadName = name;
    });
    _open();
  }

  void _openPeer(int userId, String name) {
    setState(() {
      _selected.clear();
      _room = _Room.direct;
      _peer = userId;
      _peerName = name;
    });
    _open();
  }

  // ---- Pictures ----

  /// On the web the pictures are links that last half an hour: one that
  /// fails reads the room again for new links, once per link, so a picture
  /// that is truly broken (its link the same after the re-read) is not asked
  /// for again and again; one re-read at a time per room.
  final Set<String> _triedLinks = {};
  final Set<ChatRoomKey> _relinking = {};

  void _relink(ChatRoomKey key, String link) {
    if (!_triedLinks.add(link) || !_relinking.add(key)) return;
    unawaited(_chat.loadRoom(key).whenComplete(() => _relinking.remove(key)));
  }

  void _openImage(ChatMessage m, ChatRoomKey key) {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ChatImageScreen(message: m, room: key, onLinkFailed: (link) => _relink(key, link)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final staff = _chat.isStaff;
    final me = _chat.account;
    final u = _chat.unread;
    final private = staff ? u.board.values.fold<int>(0, (a, b) => a + b) : u.private;
    final inbox = _room == _Room.private && _thread == null && _peer == null;
    final key = _key;

    // Open on the screen: whatever has come is seen, and the tab's circle goes.
    if (_shown && u.newestId > _chat.marks.read) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _shown) _chat.markSeen();
      });
    }

    if (key != null) {
      final rows = _chat.messagesOf(key);
      final newest = rows.lastWhere((m) => !m.pending, orElse: () => const ChatMessage(id: 0, room: '', authorName: '', body: '')).id;
      if (_shown && newest > (_newestSeen[key] ?? 0)) {
        _newestSeen[key] = newest;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _chat.markRoomRead(key, newest);
        });
      }
    }

    return Column(
      children: [
        PageHeader(title: 'المحادثات', onBack: widget.onBack),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
          child: SegmentedButton<_Room>(
            segments: [
              ButtonSegment(
                value: _Room.hall,
                icon: const Icon(Icons.forum_outlined, size: 18),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Flexible(child: Text('محادثة جماعية', maxLines: 1, overflow: TextOverflow.ellipsis)),
                    SegmentCount(count: u.hall),
                  ],
                ),
              ),
              ButtonSegment(
                value: _Room.private,
                icon: const Icon(Icons.lock_outline, size: 18),
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(staff ? 'الرسائل الخاصة' : 'محادثة خاصة', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    SegmentCount(count: private),
                  ],
                ),
              ),
            ],
            selected: {_room == _Room.direct ? _Room.private : _room},
            showSelectedIcon: false,
            onSelectionChanged: (v) {
              setState(() {
                _room = v.first;
                _selected.clear();
                if (staff && _room == _Room.private) _thread = null;
                if (_room != _Room.direct) _peer = null;
              });
              _open();
            },
          ),
        ),
        if (!_chat.enabled)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (inbox && !staff)
          Expanded(
            child: _Conversations(
              chat: _chat,
              onBoard: () => _openThread(me!, 'مراسلة الإدارة'),
              onPeer: _openPeer,
            ),
          )
        else if (inbox)
          Expanded(
            child: _Inbox(
              chat: _chat,
              onOpen: (t) => _openThread(t.userId, t.name),
              onWrite: _openThread,
              onClearAll: _clearAll,
            ),
          )
        else ...[
          if (_room == _Room.direct && _peer != null)
            _ThreadHeader(name: _peerName, onBack: _back)
          else if (_room == _Room.private && _thread != null)
            _ThreadHeader(
              name: staff ? _threadName : 'مراسلة الإدارة',
              onBack: _back,
              onClear: staff ? _clearThread : null,
            ),
          Expanded(child: _messages(key!, staff)),
          if (_selected.isNotEmpty)
            _SelectionBar(
              count: _selected.length,
              onCancel: () => setState(_selected.clear),
              onSelectAll: _selectAll,
              onCopy: _copySelected,
              onDelete: _chat.messagesOf(key).where((m) => _selected.contains(m.id)).every((m) => _mayDelete(m, key))
                  ? _deleteSelected
                  : null,
            )
          else
            _Composer(
              controller: _input,
              onSend: _send,
              onImage: _pickImage,
              recording: _recording,
              recordedFor: _recFor,
              onMic: _startRec,
              onStopRec: _stopRec,
              onCancelRec: _cancelRec,
            ),
        ],
      ],
    );
  }

  Widget _messages(ChatRoomKey key, bool staff) {
    final messages = _chat.messagesOf(key);
    if (messages.isEmpty) {
      if (!_chat.hasRoom(key)) {
        final error = _chat.roomError(key);
        if (error == null) return const Center(child: CircularProgressIndicator());
        return _Retry(message: error, onRetry: () => _chat.loadRoom(key));
      }
      return _Empty(
        icon: key.isHall ? Icons.forum_outlined : Icons.lock_outline,
        text: switch (key.room) {
          'hall' => 'لا رسائل بعد — كن أول من يتحدث',
          'direct' => 'هذه المحادثة بينكما وحدكما — لا تظهر للإدارة',
          _ when staff => 'لا رسائل خاصة بعد — اكتب له وتصله في «مراسلة الإدارة»',
          _ => 'لا رسائل خاصة بعد — اكتب للإدارة وسيصلك الرد هنا',
        },
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 12),
      itemCount: messages.length,
      itemBuilder: (context, i) {
        final m = messages[i];
        final prev = i == 0 ? null : messages[i - 1];
        final canDelete = _mayDelete(m, key);
        return ChatEntrance(
          key: ValueKey(m.pendingKey ?? m.id),
          child: _Bubble(
            message: m,
            showAuthor: prev == null || prev.authorName != m.authorName || prev.mine != m.mine,
            dayBreak: prev == null || chatDate(prev.createdAt) != chatDate(m.createdAt),
            firstUnread: _unreadFrom > 0 && !m.pending && m.id > _unreadFrom && (prev == null || prev.id <= _unreadFrom),
            onMenu: m.deleted ? null : () => _messageMenu(m, canDelete),
            onOpenImage: m.isImage && !m.deleted ? () => _openImage(m, key) : null,
            onLinkFailed: (link) => _relink(key, link),
            selected: _selected.contains(m.id),
            onToggle: _selected.isNotEmpty && !m.deleted && !m.pending ? () => _toggle(m) : null,
            onOpenThread: staff && key.isHall && m.authorId != null ? () => _openThread(m.authorId!, m.authorName) : null,
          ),
        );
      },
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.message,
    required this.showAuthor,
    required this.dayBreak,
    required this.firstUnread,
    this.onMenu,
    this.onOpenImage,
    this.onLinkFailed,
    this.onOpenThread,
    this.selected = false,
    this.onToggle,
  });

  final ChatMessage message;
  final bool showAuthor;
  final bool dayBreak;
  final bool firstUnread;
  final VoidCallback? onMenu;
  final VoidCallback? onOpenImage;
  final ValueChanged<String>? onLinkFailed;
  final VoidCallback? onOpenThread;
  final bool selected;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final row = _row(context);
    final toggle = onToggle;
    if (toggle == null) return row;
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: toggle,
        child: Container(
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsetsDirectional.only(start: 4),
          decoration: BoxDecoration(
            color: selected ? ChatColors.brand.withValues(alpha: 0.12) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? ChatColors.brand : ChatColors.muted,
              ),
              const SizedBox(width: 4),
              Expanded(child: AbsorbPointer(child: row)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final mine = message.mine;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dayBreak) _DayDivider(at: message.createdAt),
        if (firstUnread) const _UnreadDivider(),
        Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!mine) ...[
              SizedBox(
                width: 30,
                child: showAuthor
                    ? GestureDetector(onTap: onOpenThread, child: ChatAvatar(name: message.authorName))
                    : null,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
                child: Column(
                  crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    if (showAuthor && !mine)
                      GestureDetector(
                        onTap: onOpenThread,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8, bottom: 2, top: 4),
                          child: message.fromStaff
                              ? _StaffTag(label: message.authorName)
                              : Text(
                                  message.authorName,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: ChatAvatar.toneFor(message.authorName),
                                  ),
                                ),
                        ),
                      ),
                    _Body(
                      message: message,
                      mine: mine,
                      onMenu: onMenu,
                      onOpenImage: onOpenImage,
                      onLinkFailed: onLinkFailed,
                      onOpenThread: onOpenThread,
                    ),
                    if (message.refused != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 4, end: 4),
                        child: Text(
                          'لم تُرسل: ${message.refused}',
                          style: const TextStyle(fontSize: 11, color: ChatColors.danger, fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.message,
    required this.mine,
    this.onMenu,
    this.onOpenImage,
    this.onLinkFailed,
    this.onOpenThread,
  });

  final ChatMessage message;
  final bool mine;

  /// A long press: copy, choose, delete (every message but a deleted one).
  final VoidCallback? onMenu;
  final VoidCallback? onOpenImage;
  final ValueChanged<String>? onLinkFailed;
  final VoidCallback? onOpenThread;

  Widget _time({Color? tone}) {
    final color = tone ?? (mine ? ChatColors.onFill.withValues(alpha: 0.75) : ChatColors.muted);
    if (message.refused != null) return const Icon(Icons.error_outline, size: 13, color: ChatColors.danger);
    if (message.pending) return Icon(Icons.schedule_rounded, size: 12, color: color);
    return Text(chatTime(message.createdAt), style: TextStyle(fontSize: 10, color: color));
  }

  BoxDecoration _decoration(BuildContext context) => BoxDecoration(
    color: mine ? ChatColors.brand : ChatColors.surface,
    borderRadius: BorderRadiusDirectional.only(
      topStart: const Radius.circular(16),
      topEnd: const Radius.circular(16),
      bottomStart: Radius.circular(mine ? 16 : 4),
      bottomEnd: Radius.circular(mine ? 4 : 16),
    ).resolve(Directionality.of(context)),
    border: Border.all(color: message.refused != null ? ChatColors.danger : (mine ? ChatColors.brand : ChatColors.stroke)),
  );

  @override
  Widget build(BuildContext context) {
    final longPress = onMenu;
    if (message.deleted) {
      return Container(
        margin: const EdgeInsetsDirectional.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: ChatColors.well,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ChatColors.stroke),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.do_not_disturb_on_outlined, size: 14, color: ChatColors.muted),
            SizedBox(width: 4),
            Text('حُذفت الرسالة', style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: ChatColors.muted)),
          ],
        ),
      );
    }

    if (message.isImage) {
      final words = message.body.isNotEmpty;
      final tone = mine ? ChatColors.onFill : ChatColors.ink;
      return GestureDetector(
        onLongPress: longPress,
        child: Container(
          key: ValueKey('chat-image-${message.pendingKey ?? message.id}'),
          width: 240,
          margin: const EdgeInsetsDirectional.only(bottom: 4),
          padding: const EdgeInsets.all(3),
          decoration: _decoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: GestureDetector(
                  onTap: onOpenImage,
                  child: AspectRatio(
                    aspectRatio: message.imageRatio,
                    child: Semantics(
                      image: true,
                      label: 'صورة',
                      child: ChatPicture(
                        message: message,
                        thumb: true,
                        onLinkFailed: onLinkFailed,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 2),
                child: words
                    ? Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: message.body),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.bottom,
                              child: Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: _time()),
                            ),
                          ],
                        ),
                        style: TextStyle(fontSize: 14, height: 1.5, color: tone),
                      )
                    : Align(alignment: AlignmentDirectional.centerEnd, child: _time()),
              ),
            ],
          ),
        ),
      );
    }

    if (message.isVoice) {
      return GestureDetector(
        onLongPress: longPress,
        child: Container(
          margin: const EdgeInsetsDirectional.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: _decoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              VoiceBubble(message: message, tone: mine ? ChatColors.onFill : ChatColors.ink),
              _time(),
            ],
          ),
        ),
      );
    }

    if (isEmojiOnly(message.body)) {
      return GestureDetector(
        onTap: onOpenThread,
        onLongPress: longPress,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 4, top: 2),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message.body, style: const TextStyle(fontSize: 40)),
              _time(tone: ChatColors.muted),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: onOpenThread,
      onLongPress: longPress,
      child: Container(
        margin: const EdgeInsetsDirectional.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: _decoration(context),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: message.body),
              WidgetSpan(
                alignment: PlaceholderAlignment.bottom,
                child: Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: _time()),
              ),
            ],
          ),
          style: TextStyle(fontSize: 14, height: 1.5, color: mine ? ChatColors.onFill : ChatColors.ink),
        ),
      ),
    );
  }
}

class _StaffTag extends StatelessWidget {
  const _StaffTag({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: ChatColors.brandSoft, borderRadius: BorderRadius.circular(999)),
    child: Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: ChatColors.brandDeep)),
  );
}

class _DayDivider extends StatelessWidget {
  const _DayDivider({required this.at});
  final DateTime? at;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        const Expanded(child: Divider(color: ChatColors.stroke)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            chatDate(at),
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ChatColors.muted),
          ),
        ),
        const Expanded(child: Divider(color: ChatColors.stroke)),
      ],
    ),
  );
}

class _UnreadDivider extends StatelessWidget {
  const _UnreadDivider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      children: [
        const Expanded(child: Divider(color: ChatColors.danger, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: ChatColors.dangerSoft, borderRadius: BorderRadius.circular(999)),
            child: const Text(
              'رسائل جديدة',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ChatColors.danger),
            ),
          ),
        ),
        const Expanded(child: Divider(color: ChatColors.danger, height: 1)),
      ],
    ),
  );
}

class _Composer extends StatefulWidget {
  const _Composer({
    required this.controller,
    required this.onSend,
    required this.onImage,
    required this.recording,
    required this.recordedFor,
    required this.onMic,
    required this.onStopRec,
    required this.onCancelRec,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onImage;
  final bool recording;
  final Duration recordedFor;
  final VoidCallback onMic;
  final VoidCallback onStopRec;
  final VoidCallback onCancelRec;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  bool _emoji = false;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _insert(String emoji) {
    final v = widget.controller.value;
    if (v.text.characters.length + emoji.characters.length > 1000) return;
    final start = v.selection.start >= 0 ? v.selection.start : v.text.length;
    final end = v.selection.end >= 0 ? v.selection.end : v.text.length;
    widget.controller.value = TextEditingValue(
      text: v.text.replaceRange(start, end, emoji),
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  void _backspace() {
    final v = widget.controller.value;
    final end = v.selection.end >= 0 ? v.selection.end : v.text.length;
    if (end == 0) return;
    final start = v.selection.start >= 0 ? v.selection.start : end;
    if (start != end) {
      widget.controller.value = TextEditingValue(
        text: v.text.replaceRange(start, end, ''),
        selection: TextSelection.collapsed(offset: start),
      );
      return;
    }
    final before = v.text.substring(0, end);
    final cut = before.characters.isEmpty ? 0 : before.length - before.characters.last.length;
    widget.controller.value = TextEditingValue(
      text: v.text.replaceRange(cut, end, ''),
      selection: TextSelection.collapsed(offset: cut),
    );
  }

  void _toggleEmoji() {
    setState(() => _emoji = !_emoji);
    if (_emoji) {
      FocusManager.instance.primaryFocus?.unfocus();
    } else {
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
        child: widget.recording
            ? _RecordingStrip(elapsed: widget.recordedFor, onCancel: widget.onCancelRec, onSend: widget.onStopRec)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: _toggleEmoji,
                    icon: Icon(_emoji ? Icons.keyboard_alt_outlined : Icons.emoji_emotions_outlined),
                    tooltip: 'رموز',
                    color: ChatColors.muted,
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: TextField(
                      selectionWidthStyle: kTightSelection,
                      contextMenuBuilder: editMenu,
                      selectAllOnFocus: false,
                      controller: widget.controller,
                      focusNode: _focus,
                      onTap: () {
                        if (_emoji) setState(() => _emoji = false);
                      },
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      inputFormatters: kWesternDigits,
                      textInputAction: TextInputAction.newline,
                      keyboardType: TextInputType.multiline,
                      // The keyboard opens in Arabic (owner, 2026-12-23), where
                      // the phone has it: Android 7 and later; iOS and the
                      // browser keep the keyboard the user chose.
                      hintLocales: const [Locale('ar')],
                      decoration: const InputDecoration(hintText: 'اكتب رسالتك…', counterText: ''),
                    ),
                  ),
                  IconButton(
                    key: const Key('chat-attach-image'),
                    onPressed: widget.onImage,
                    icon: const Icon(Icons.image_outlined),
                    tooltip: 'إرسال صورة',
                    color: ChatColors.muted,
                    visualDensity: VisualDensity.compact,
                  ),
                  IconButton(
                    onPressed: widget.onMic,
                    icon: const Icon(Icons.mic_none_rounded),
                    tooltip: 'تسجيل صوتي',
                    color: ChatColors.muted,
                    visualDensity: VisualDensity.compact,
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    onPressed: widget.onSend,
                    icon: const Icon(Icons.send_rounded),
                    tooltip: 'إرسال',
                  ),
                ],
              ),
      ),
      if (_emoji) EmojiPanel(onPick: _insert, onBackspace: _backspace),
    ],
  );
}

class _RecordingStrip extends StatelessWidget {
  const _RecordingStrip({required this.elapsed, required this.onCancel, required this.onSend});
  final Duration elapsed;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final s = elapsed.inSeconds;
    return Row(
      children: [
        IconButton(
          onPressed: onCancel,
          icon: const Icon(Icons.close_rounded),
          tooltip: 'إلغاء',
          color: ChatColors.danger,
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 4),
        const Icon(Icons.fiber_manual_record, size: 12, color: ChatColors.danger),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'جارٍ التسجيل…',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ChatColors.ink),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ChatColors.muted,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 8),
        IconButton.filled(onPressed: onSend, icon: const Icon(Icons.send_rounded), tooltip: 'إرسال'),
      ],
    );
  }
}

class _ThreadHeader extends StatelessWidget {
  const _ThreadHeader({required this.name, required this.onBack, this.onClear});
  final String name;
  final VoidCallback onBack;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 4),
    child: Row(
      children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_forward, size: 18),
          tooltip: 'رجوع',
          visualDensity: VisualDensity.compact,
        ),
        Expanded(
          child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
        if (onClear != null)
          TextButton.icon(
            onPressed: onClear,
            style: TextButton.styleFrom(foregroundColor: ChatColors.danger),
            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
            label: const Text('مسح المحادثة'),
          ),
      ],
    ),
  );
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.onCancel,
    required this.onSelectAll,
    required this.onCopy,
    this.onDelete,
  });
  final int count;
  final VoidCallback onCancel;
  final VoidCallback onSelectAll;
  final VoidCallback onCopy;

  /// Null when one of them is not his to delete.
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 8),
      child: _Card(
        padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 8, 4),
        child: Row(
          children: [
            IconButton(onPressed: onCancel, tooltip: 'إلغاء التحديد', icon: const Icon(Icons.close)),
            Expanded(
              child: Text(
                '$count محددة',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(onPressed: onSelectAll, tooltip: 'تحديد الكل', icon: const Icon(Icons.select_all)),
            IconButton(
              key: const Key('chat-copy-selected'),
              onPressed: onCopy,
              tooltip: 'نسخ',
              icon: const Icon(Icons.copy_rounded),
            ),
            if (onDelete != null) ...[
              const SizedBox(width: 4),
              SizedBox(
                width: 104,
                child: FilledButton.icon(
                  onPressed: onDelete,
                style: FilledButton.styleFrom(
                  backgroundColor: ChatColors.danger,
                  foregroundColor: ChatColors.onFill,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('حذف'),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// The administration's inbox: every subscriber's thread, newest first, the
/// ones waiting for an answer in bold; then every other subscriber by name, to
/// write to first (owner, 2026-12-21). He reads it in «مراسلة الإدارة».
class _Inbox extends StatelessWidget {
  const _Inbox({required this.chat, required this.onOpen, required this.onWrite, required this.onClearAll});
  final ChatStore chat;
  final void Function(BoardThread) onOpen;
  final void Function(int userId, String name) onWrite;
  final void Function(int threads) onClearAll;

  @override
  Widget build(BuildContext context) {
    final threads = chat.board;
    if (threads == null) {
      final error = chat.listsError;
      if (error == null) return const Center(child: CircularProgressIndicator());
      return _Retry(message: error, onRetry: chat.loadLists);
    }
    final talked = {for (final t in threads) t.userId};
    final others = [
      for (final p in chat.peers ?? const <ChatPeer>[])
        if (!talked.contains(p.id)) p,
    ];
    if (threads.isEmpty && others.isEmpty) {
      return const _Empty(icon: Icons.mark_email_read_outlined, text: 'لا رسائل خاصة من المشتركين');
    }
    final unread = chat.unread.board;
    final top = threads.isEmpty ? 0 : 1; // «مسح كل الرسائل الخاصة», when there is something to clear
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: top + threads.length + (others.isEmpty ? 0 : 1 + others.length),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        if (index < top) {
          return FilledButton.icon(
            onPressed: () => onClearAll(threads.length),
            style: FilledButton.styleFrom(backgroundColor: ChatColors.danger, foregroundColor: ChatColors.onFill),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('مسح كل الرسائل الخاصة'),
          );
        }
        if (index >= top + threads.length) {
          final at = index - top - threads.length;
          if (at == 0) {
            return const Padding(
              padding: EdgeInsetsDirectional.fromSTEB(4, 8, 4, 0),
              child: Text(
                'مراسلة مشترك: تصله رسالتك في «مراسلة الإدارة»',
                style: TextStyle(fontSize: 12, color: ChatColors.muted),
              ),
            );
          }
          final p = others[at - 1];
          return _Card(
            child: ListTile(
              onTap: () => onWrite(p.id, p.name),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              leading: ChatAvatar(name: p.name, size: 40),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          );
        }
        final t = threads[index - top];
        final waiting = !t.lastFromStaff;
        return _Card(
          child: ListTile(
            onTap: () => onOpen(t),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: Icon(
              waiting ? Icons.mark_email_unread_outlined : Icons.mark_email_read_outlined,
              color: waiting ? ChatColors.brand : ChatColors.muted,
            ),
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    t.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: waiting ? FontWeight.w900 : FontWeight.w700),
                  ),
                ),
                ThreadUnreadBadge(count: unread[t.userId] ?? 0),
              ],
            ),
            subtitle: _LastLine(body: t.lastBody, voice: t.lastVoice, image: t.lastImage, deleted: t.lastDeleted),
            trailing: Text(
              chatDayStamp(t.lastAt),
              style: TextStyle(
                fontSize: 11,
                fontWeight: waiting ? FontWeight.w800 : FontWeight.w400,
                color: waiting ? ChatColors.brand : ChatColors.muted,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A subscriber's private side: the administration first, then the other
/// subscribers, each a conversation of the two alone.
class _Conversations extends StatelessWidget {
  const _Conversations({required this.chat, required this.onBoard, required this.onPeer});
  final ChatStore chat;
  final VoidCallback onBoard;
  final void Function(int userId, String name) onPeer;

  @override
  Widget build(BuildContext context) {
    final me = chat.account;
    final threads = chat.direct ?? const <DirectThread>[];
    final peers = chat.peers;
    final byId = {for (final t in threads) t.userId: t};
    // Talked to first, newest on top; then everyone else by name. One who can
    // no longer be written to keeps his conversation.
    final people = <({int id, String name})>[
      for (final t in threads) (id: t.userId, name: t.name),
      for (final p in peers ?? const <ChatPeer>[])
        if (!byId.containsKey(p.id)) (id: p.id, name: p.name),
    ];
    final board = chat.board?.where((t) => t.userId == me).firstOrNull;
    return ListView(
      children: [
        _Card(
          margin: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 8),
          child: ListTile(
            onTap: onBoard,
            leading: const CircleAvatar(
              backgroundColor: ChatColors.brand,
              child: Icon(Icons.shield_outlined, color: ChatColors.onFill),
            ),
            title: Row(
              children: [
                const Flexible(child: Text('مراسلة الإدارة')),
                ThreadUnreadBadge(count: chat.unread.board[me] ?? 0),
              ],
            ),
            subtitle: board == null
                ? const Text(
                    'اسأل عن حسابك أو أي أمرٍ يخصّ الشجرة',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: ChatColors.muted),
                  )
                : _LastLine(body: board.lastBody, voice: board.lastVoice, image: board.lastImage, deleted: board.lastDeleted),
          ),
        ),
        if (peers == null && chat.listsError == null)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (people.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 14, color: ChatColors.muted),
                SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'هذه المحادثة بينكما وحدكما — لا تظهر للإدارة',
                    style: TextStyle(fontSize: 11, color: ChatColors.muted),
                  ),
                ),
              ],
            ),
          ),
          for (final p in people)
            _Card(
              margin: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
              child: ListTile(
                onTap: () => onPeer(p.id, p.name),
                leading: ChatAvatar(name: p.name, size: 40),
                title: Row(
                  children: [
                    Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ThreadUnreadBadge(count: chat.unread.direct[p.id] ?? 0),
                  ],
                ),
                subtitle: byId[p.id] == null
                    ? null
                    : _LastLine(
                        body: byId[p.id]!.lastBody,
                        voice: byId[p.id]!.lastVoice,
                        image: byId[p.id]!.lastImage,
                        deleted: byId[p.id]!.lastDeleted,
                      ),
                trailing: byId[p.id] == null
                    ? null
                    : Text(chatDayStamp(byId[p.id]!.lastAt), style: const TextStyle(fontSize: 11, color: ChatColors.muted)),
              ),
            ),
        ],
      ],
    );
  }
}

/// The last thing said in a conversation, for its row.
class _LastLine extends StatelessWidget {
  const _LastLine({required this.body, required this.voice, required this.deleted, this.image = false});
  final String body;
  final bool voice;
  final bool image;
  final bool deleted;

  @override
  Widget build(BuildContext context) {
    final gone = deleted || (body.isEmpty && !voice && !image);
    return Row(
      children: [
        if (voice && !gone) const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.mic_none_rounded, size: 14, color: ChatColors.muted)),
        if (image && !gone) const Padding(padding: EdgeInsetsDirectional.only(end: 4), child: Icon(Icons.image_outlined, size: 14, color: ChatColors.muted)),
        Expanded(
          child: Text(
            gone ? 'حُذفت الرسالة' : (body.isNotEmpty ? body : (image ? 'صورة' : 'تسجيل صوتي')),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: ChatColors.muted, fontStyle: gone ? FontStyle.italic : FontStyle.normal),
          ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.margin, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    padding: padding,
    decoration: BoxDecoration(
      color: ChatColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: ChatColors.stroke),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: ChatColors.muted),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: ChatColors.muted, fontWeight: FontWeight.w700)),
        ],
      ),
    ),
  );
}

class _Retry extends StatelessWidget {
  const _Retry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 36, color: ChatColors.muted),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('إعادة المحاولة')),
        ],
      ),
    ),
  );
}

/// The picture about to be sent, with a field for words under it.
class _ImageSendDialog extends StatefulWidget {
  const _ImageSendDialog({required this.bytes, required this.caption});
  final Uint8List bytes;
  final String caption;

  @override
  State<_ImageSendDialog> createState() => _ImageSendDialogState();
}

class _ImageSendDialogState extends State<_ImageSendDialog> {
  late final _caption = TextEditingController(text: widget.caption);

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('إرسال صورة'),
    contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(
                widget.bytes,
                key: const Key('chat-image-preview'),
                fit: BoxFit.contain,
                cacheWidth: 900,
                errorBuilder: (_, _, _) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Icon(Icons.broken_image_outlined, size: 40, color: ChatColors.muted),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('chat-image-caption'),
            selectionWidthStyle: kTightSelection,
            contextMenuBuilder: editMenu,
            selectAllOnFocus: false,
            controller: _caption,
            minLines: 1,
            maxLines: 3,
            maxLength: 1000,
            inputFormatters: kWesternDigits,
            keyboardType: TextInputType.multiline,
            hintLocales: const [Locale('ar')],
            decoration: const InputDecoration(hintText: 'تعليق على الصورة (اختياري)', counterText: ''),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
      FilledButton.icon(
        key: const Key('chat-image-send'),
        onPressed: () => Navigator.of(context).pop(_caption.text),
        icon: const Icon(Icons.send_rounded, size: 18),
        label: const Text('إرسال'),
      ),
    ],
  );
}

/// A message's words, to choose any part of them and copy it.
class _SelectTextDialog extends StatelessWidget {
  const _SelectTextDialog({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('تحديد جزء من النص'),
    content: SingleChildScrollView(
      child: SelectableText(
        text,
        key: const Key('chat-selectable-text'),
        selectionWidthStyle: kTightSelection,
        contextMenuBuilder: editMenu,
        style: const TextStyle(fontSize: 16, height: 1.6),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) Navigator.of(context).pop();
        },
        child: const Text('نسخ الكل'),
      ),
      FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('تم')),
    ],
  );
}
