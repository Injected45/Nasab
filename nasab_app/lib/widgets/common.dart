import 'package:flutter/material.dart';

import '../models/person.dart';
import '../theme/app_theme.dart';

void showToast(BuildContext context, String message) => showToastOn(ScaffoldMessenger.of(context), message);

/// For a message about something whose own widget may be gone by then.
void showToastOn(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(milliseconds: 2600),
      ),
    );
}

/// White rounded card with an optional header row.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.icon,
    this.trailing,
    this.onTitleTap,
    this.titleOpen = false,
    required this.child,
    this.padding,
  });
  final String? title;
  final IconData? icon;
  final Widget? trailing;

  /// Makes the title a switch for something [child] hides: an arrow beside it
  /// tells whether that is shown now ([titleOpen]).
  final VoidCallback? onTitleTap;
  final bool titleOpen;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) _SectionTitle(title!, icon: icon, trailing: trailing, onTap: onTitleTap, open: titleOpen),
            child,
          ],
        ),
      ),
    );
  }
}

/// The header row of a [SectionCard], with the space under it.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.icon, this.trailing, this.onTap, this.open = false});
  final String title;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w800,
        color: AppColors.emerald900,
      ),
    );
    final head = Row(
      children: [
        if (icon != null) ...[
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.gold100,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: AppColors.gold600),
          ),
          const SizedBox(width: 10),
        ],
        if (onTap == null)
          Expanded(child: text)
        else ...[
          Flexible(child: text),
          const SizedBox(width: 4),
          Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: AppColors.gold600),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Expanded(
            child: onTap == null
                ? head
                : Semantics(
                    button: true,
                    expanded: open,
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(10),
                      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: head),
                    ),
                  ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A [SectionCard] with a long list in it, for a page made of slivers: only
/// the rows on the screen are built.
class SliverSectionCard extends StatelessWidget {
  const SliverSectionCard({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    required this.itemCount,
    required this.itemBuilder,
  });
  final String title;
  final IconData? icon;
  final Widget? trailing;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final card = Theme.of(context).cardTheme;
    return DecoratedSliver(
      decoration: ShapeDecoration(color: card.color, shape: card.shape!),
      sliver: SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: _SectionTitle(title, icon: icon, trailing: trailing)),
            SliverList.builder(
              itemCount: itemCount,
              // A pressed row shows its ripple on this, above the card's white.
              itemBuilder: (context, i) => Material(type: MaterialType.transparency, child: itemBuilder(context, i)),
            ),
          ],
        ),
      ),
    );
  }
}

enum BadgeTone { gold, green, danger, neutral }

class PillBadge extends StatelessWidget {
  const PillBadge(
    this.label, {
    super.key,
    this.tone = BadgeTone.gold,
    this.icon,
  });
  final String label;
  final BadgeTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      BadgeTone.gold => (AppColors.gold100, AppColors.gold600),
      BadgeTone.green => (AppColors.emerald100, AppColors.emerald800),
      BadgeTone.danger => (AppColors.dangerBg, AppColors.danger),
      BadgeTone.neutral => (AppColors.sand100, AppColors.ink700),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: fg,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class VerificationBadge extends StatelessWidget {
  const VerificationBadge(this.v, {super.key});
  final Verification v;

  @override
  Widget build(BuildContext context) => switch (v) {
    Verification.documented => PillBadge(
      v.label,
      tone: BadgeTone.green,
      icon: Icons.verified_rounded,
    ),
    Verification.oralTradition => PillBadge(
      v.label,
      tone: BadgeTone.gold,
      icon: Icons.record_voice_over_rounded,
    ),
    Verification.historicalSource => PillBadge(
      v.label,
      tone: BadgeTone.neutral,
      icon: Icons.menu_book_rounded,
    ),
  };
}

/// Monogram avatar; deceased persons get a gold ring, living a green one.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar(
    this.person, {
    super.key,
    this.size = 44,
    this.highlighted = false,
  });
  final Person person;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final ring = person.isAlive ? AppColors.emerald700 : AppColors.gold500;
    var name = person.firstName.trim();
    if (name.startsWith('ال') && name.length > 2) name = name.substring(2);
    final initial = name.isEmpty ? '؟' : name.characters.first;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: highlighted ? 3 : 2),
      ),
      child: CircleAvatar(
        backgroundColor: highlighted
            ? AppColors.emerald800
            : AppColors.emerald100,
        child: Text(
          initial,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w800,
            color: highlighted ? AppColors.gold400 : AppColors.emerald900,
          ),
        ),
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.masked = false,
  });
  final IconData icon;
  final String label;
  final String value;
  final bool masked;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.emerald700),
          const SizedBox(width: 10),
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: const TextStyle(color: AppColors.ink500, fontSize: 13),
            ),
          ),
          Expanded(
            child: masked
                ? const Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: AppColors.ink500,
                      ),
                      SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          'محجوب حسب الصلاحية',
                          style: TextStyle(
                            color: AppColors.ink500,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  )
                : Text(
                    value,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class EmptyHint extends StatelessWidget {
  const EmptyHint(
    this.text, {
    super.key,
    this.icon = Icons.info_outline_rounded,
  });
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        Icon(icon, color: AppColors.ink500, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: AppColors.ink500, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}
