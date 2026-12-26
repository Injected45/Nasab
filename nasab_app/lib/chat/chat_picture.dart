import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import 'chat_models.dart';
import 'chat_store.dart';
import 'chat_widgets.dart';

/// The largest picture the server takes in a message (15 MB).
const kMaxChatImageBytes = 15 * 1024 * 1024;

/// The picture of a message (owner, 2026-12-25: «امكانية لاظافة ورفع صور
/// وارسالها في المحادثات»): with [thumb], the light thumbnail a bubble shows,
/// else the reading copy, with the thumbnail under it until it has come.
///
/// Read from the device when it is kept there (fetched once, so it shows
/// offline after), from memory while it waits to be sent, and on the web,
/// which keeps no files, by the message's links ([onLinkFailed], with the
/// link that failed: it may have expired).
class ChatPicture extends StatefulWidget {
  const ChatPicture({super.key, required this.message, this.thumb = false, this.fit = BoxFit.cover, this.onLinkFailed});
  final ChatMessage message;
  final bool thumb;
  final BoxFit fit;
  final ValueChanged<String>? onLinkFailed;

  @override
  State<ChatPicture> createState() => _ChatPictureState();
}

class _ChatPictureState extends State<ChatPicture> {
  String? _path;
  bool _failed = false;

  /// The link last said to have failed: said once per link.
  String? _reported;
  bool _wasOffline = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(ChatPicture old) {
    super.didUpdateWidget(old);
    final m = widget.message, was = old.message;
    if (m.id != was.id ||
        m.pendingKey != was.pendingKey ||
        m.localImage != was.localImage ||
        widget.thumb != old.thumb) {
      _resolve();
    }
  }

  void _resolve() {
    final chat = context.read<ChatStore>();
    _failed = false;
    _path = chat.imagePathOf(widget.message, thumb: widget.thumb);
    if (_path == null && chat.keepsImages && !widget.message.pending) _fetch();
  }

  Future<void> _fetch() async {
    final m = widget.message;
    final thumb = widget.thumb;
    final path = await context.read<ChatStore>().fetchImage(m, thumb: thumb);
    if (!mounted || widget.message.id != m.id || widget.thumb != thumb) return;
    setState(() {
      _path = path;
      _failed = path == null;
    });
  }

  Widget _waiting({String? under}) => Stack(
    fit: StackFit.expand,
    children: [
      if (under != null)
        Image.file(File(under), fit: widget.fit, errorBuilder: (_, _, _) => const SizedBox.shrink())
      else
        const ColoredBox(color: ChatColors.well),
      const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.5))),
    ],
  );

  Widget _broken() => const ColoredBox(
    color: ChatColors.well,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: ChatColors.muted, size: 32),
          SizedBox(height: 4),
          Text('تعذّر تحميل الصورة', style: TextStyle(fontSize: 11, color: ChatColors.muted)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final chat = context.read<ChatStore>();
    final m = widget.message;
    // Tried again when the line is back.
    final offline = context.select<ChatStore, bool>((c) => c.offline);
    if (_failed && _wasOffline && !offline) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _failed) setState(_resolve);
      });
    }
    _wasOffline = offline;

    final width = widget.thumb ? 720 : null;
    final path = _path;
    if (path != null) {
      return Image.file(
        File(path),
        fit: widget.fit,
        cacheWidth: width,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _broken(),
      );
    }
    if (m.pending) {
      final bytes = chat.unsentImage(m);
      return bytes == null ? _waiting() : Image.memory(bytes, fit: widget.fit, cacheWidth: width);
    }
    if (!chat.keepsImages) {
      final url = widget.thumb ? m.thumbUrl ?? m.imageUrl : m.imageUrl;
      if (url == null) return _broken();
      final small = widget.thumb ? null : m.thumbUrl;
      return Image.network(
        url,
        fit: widget.fit,
        cacheWidth: width,
        gaplessPlayback: true,
        frameBuilder: (_, child, frame, synchronous) => frame != null || synchronous
            ? child
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (small != null)
                    Image.network(small, fit: widget.fit, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                  if (small == null) const ColoredBox(color: ChatColors.well),
                  const Center(
                    child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  ),
                ],
              ),
        errorBuilder: (_, _, _) {
          if (_reported != url) {
            _reported = url;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onLinkFailed?.call(url);
            });
          }
          return _broken();
        },
      );
    }
    if (_failed) return _broken();
    return _waiting(under: widget.thumb ? null : chat.imagePathOf(m, thumb: true));
  }
}

/// One picture of المحادثات full screen: pinch to zoom in, with its words under it.
///
/// It follows the message in [room]: new links on the web, or the picture
/// gone when the message is deleted while it is open.
class ChatImageScreen extends StatelessWidget {
  const ChatImageScreen({super.key, required this.message, this.room, this.onLinkFailed});
  final ChatMessage message;
  final ChatRoomKey? room;
  final ValueChanged<String>? onLinkFailed;

  @override
  Widget build(BuildContext context) {
    final room = this.room;
    final message = room == null || this.message.pending
        ? this.message
        : context.select<ChatStore, ChatMessage>(
            (c) => c.messagesOf(room).where((m) => m.id == this.message.id).firstOrNull ?? this.message,
          );
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(message.authorName, style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
      body: Column(
        children: [
          Expanded(
            child: message.deleted
                ? const Center(
                    child: Text(
                      'حُذفت الرسالة',
                      style: TextStyle(color: Colors.white70, fontStyle: FontStyle.italic),
                    ),
                  )
                : InteractiveViewer(
                    key: const Key('chat-image-viewer'),
                    maxScale: 8,
                    child: SizedBox.expand(
                      child: ChatPicture(message: message, fit: BoxFit.contain, onLinkFailed: onLinkFailed),
                    ),
                  ),
          ),
          if (message.body.isNotEmpty)
            SafeArea(
              top: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                color: Colors.white10,
                child: SelectableText(
                  message.body,
                  selectionWidthStyle: kTightSelection,
                  contextMenuBuilder: editMenu,
                  style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
