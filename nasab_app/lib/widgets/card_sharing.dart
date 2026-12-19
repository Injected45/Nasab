import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../theme/app_theme.dart';
import 'common.dart';
import 'family_card_view.dart';

/// A card ([FamilyCardView], [AncestryCardView] or [KinshipCardView]) as PNG
/// bytes at its fixed size (1320 × 2868), whatever shape the screen gave it:
/// drawn once, off screen, from the same widget.
Future<Uint8List> cardPng(BuildContext context, Widget card) async {
  final key = GlobalKey();
  final entry = OverlayEntry(
    builder: (_) => Positioned(
      left: -10000,
      top: 0,
      child: RepaintBoundary(key: key, child: card),
    ),
  );
  Overlay.of(context).insert(entry);
  try {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: FamilyCardView.pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    entry.remove();
  }
}

/// Hands a card's image to the phone's share sheet. [button] is where the
/// sheet opens from on a tablet.
Future<void> shareCard(
  BuildContext context, {
  required Future<Uint8List> Function() png,
  required String fileName,
  required GlobalKey button,
}) async {
  try {
    final bytes = await png();
    final box = button.currentContext?.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'image/png', name: fileName)],
        fileNameOverrides: [fileName],
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (_) {
    if (context.mounted) showToast(context, 'تعذّرت مشاركة الصورة. حاول مرة أخرى.');
  }
}

/// The room of a card on its screen. The card takes the screen's proportions,
/// so its frame reaches the edges of the phone and the tree uses the room (any
/// phone width); [builder] is given the height to draw it at.
class CardStage extends StatelessWidget {
  const CardStage({super.key, required this.builder});
  final Widget Function(double height) builder;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 4, 0, 6),
    child: LayoutBuilder(
      builder: (context, box) {
        final height = (FamilyCardView.size.width * box.maxHeight / box.maxWidth)
            .clamp(FamilyCardView.minHeight, FamilyCardView.maxHeight);
        return Center(
          child: FittedBox(fit: BoxFit.contain, child: builder(height)),
        );
      },
    ),
  );
}

/// What stands under every card: that its names open, and «مشاركة الصورة».
class CardShareBar extends StatelessWidget {
  const CardShareBar({super.key, required this.button, required this.busy, required this.onShare});
  final GlobalKey button;
  final bool busy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'اضغط أي اسم في البطاقة لتفتح بطاقته',
        style: TextStyle(fontSize: 12, color: AppColors.gold400),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: button,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.gold500,
              foregroundColor: AppColors.emerald950,
            ),
            onPressed: busy ? null : onShare,
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.share_rounded),
            label: const Text('مشاركة الصورة'),
          ),
        ),
      ),
    ],
  );
}
