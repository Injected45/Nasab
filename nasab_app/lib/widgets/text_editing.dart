import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoTextSelectionToolbarButton;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'web_text_input.dart';

/// The menu of every text of the app (owner, 2026-12-26: «نفس ما يتم في
/// محادثات واتساب»): «قص»، «نسخ»، «لصق» and «تحديد الكل», and «تحديد» for the
/// word at the cursor. Flutter's own on an iPhone leaves «تحديد الكل» out once a
/// word is chosen, and adds buttons that do nothing in a browser.
/// `test/latin_digits_test.dart` checks that every field has it.
Widget editMenu(BuildContext context, EditableTextState field) {
  final value = field.textEditingValue;
  final chosen = value.selection;
  final all = chosen.start == 0 && chosen.end == value.text.length;
  final buttons = [
    for (final b in field.contextMenuButtonItems)
      if (b.type == ContextMenuButtonType.cut || b.type == ContextMenuButtonType.copy) b,
    if (chosen.isCollapsed && value.text.trim().isNotEmpty)
      ContextMenuButtonItem(label: 'تحديد', onPressed: () => _selectWordAtCursor(field)),
    if (field.pasteEnabled)
      ContextMenuButtonItem(
        type: ContextMenuButtonType.paste,
        // A browser may refuse, or its own «لصق» be passed over.
        onPressed: () => unawaited(field.pasteText(SelectionChangedCause.toolbar).catchError((Object _) {})),
      ),
    if (value.text.isNotEmpty && !all && !field.widget.obscureText)
      ContextMenuButtonItem(label: 'تحديد الكل', onPressed: () => field.selectAll(SelectionChangedCause.toolbar)),
  ];
  if (buttons.isEmpty || Theme.of(context).platform != TargetPlatform.iOS) {
    return AdaptiveTextSelectionToolbar.buttonItems(anchors: field.contextMenuAnchors, buttonItems: buttons);
  }
  // In the app's own font: a browser fetches Flutter's from the internet when
  // the menu first opens, and drew it cut in half.
  return AdaptiveTextSelectionToolbar(
    anchors: field.contextMenuAnchors,
    children: [
      for (final b in buttons)
        CupertinoTextSelectionToolbarButton(
          onPressed: b.onPressed,
          child: Text(
            AdaptiveTextSelectionToolbar.getButtonLabel(context, b),
            style: AppTheme.naskh(size: 17, color: AppColors.ink900, height: 1.2),
          ),
        ),
    ],
  );
}

void _selectWordAtCursor(EditableTextState field) {
  final value = field.textEditingValue;
  // At the end of the text the word is the one before the cursor.
  var at = math.min(value.selection.extentOffset, value.text.length - 1);
  while (at > 0 && value.text[at].trim().isEmpty) {
    at--;
  }
  final word = field.renderEditable.getWordBoundary(TextPosition(offset: at));
  field.userUpdateTextEditingValue(
    value.copyWith(selection: TextSelection(baseOffset: word.start, extentOffset: word.end)),
    SelectionChangedCause.toolbar,
  );
}

/// Touch in the text fields of an iPhone (owner, 2026-12-26: «تحدد المؤشر
/// بمجرد الضغط في أي مقطع وعند أي حرف»), for the whole app at once. Flutter does
/// there as Apple's fields did: a tap goes to the edge of the word, and holding
/// a field in use moves a grey cursor and selects nothing. Here, as on Android:
///
/// - a tap puts the cursor on the letter; a tap on the cursor opens the menu;
/// - holding selects the word, moving on selects more, lifting opens the menu;
/// - holding an end of what is selected moves that end.
///
/// Two taps for a word, and three for all, stay Flutter's. On other systems this does nothing.
class TouchTextEditing extends StatefulWidget {
  const TouchTextEditing({super.key, required this.child});
  final Widget child;

  @override
  State<TouchTextEditing> createState() => _TouchTextEditingState();
}

class _TouchTextEditingState extends State<TouchTextEditing> {
  /// Before Flutter's own (500 ms), which then gives way.
  static const _hold = Duration(milliseconds: 400);

  RenderEditable? _held;
  Offset _from = Offset.zero;

  /// The end of what is selected that is under the finger: the end that stays
  /// while it moves, and how far the finger is from it.
  ({RenderEditable field, int fixed, Offset grab})? _grip;

  ({RenderEditable field, int pointer, Offset at, Duration time, bool focused, TextSelection before, bool menu})? _tap;

  static EditableTextState? _stateOf(RenderEditable field) {
    final owner = field.textSelectionDelegate;
    return field.attached && owner is EditableTextState && owner.mounted ? owner : null;
  }

  static RenderEditable? _under(RenderObject box) {
    if (box is RenderEditable) return box;
    RenderEditable? found;
    box.visitChildren((c) => found ??= _under(c));
    return found;
  }

  /// The text under the finger, or beside it in the padding of its field.
  static RenderEditable? _fieldAt(PointerDownEvent e) {
    final hits = HitTestResult();
    RendererBinding.instance.hitTestInView(hits, e.position, e.viewId);
    for (final hit in hits.path) {
      final box = hit.target;
      if (box is RenderEditable) return box;
      if (box is RenderTapRegion && box.groupId == EditableText) {
        final field = _under(box);
        if (field == null) return null; // the menu, or a handle
        final x = field.globalToLocal(e.position).dx;
        return x > -16 && x < field.size.width + 16 ? field : null; // else a button of the field
      }
    }
    return null;
  }

  /// The menu stands close over what is selected, and its buttons come first. It
  /// is a region of the field without a text in it, wider than a handle.
  static bool _onMenu(PointerDownEvent e) {
    final hits = HitTestResult();
    RendererBinding.instance.hitTestInView(hits, e.position, e.viewId);
    return hits.path.any((hit) {
      final box = hit.target;
      return box is RenderTapRegion && box.groupId == EditableText && box.size.width > 80 && _under(box) == null;
    });
  }

  /// The field in use, when the finger is on an end of what is selected in it.
  bool _takeEnd(PointerDownEvent e) {
    _grip = null;
    if (e.kind != PointerDeviceKind.touch) return false;
    final at = e.position;
    final owner = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    if (owner == null || !owner.textEditingValue.selection.isValid || owner.textEditingValue.selection.isCollapsed) {
      return false;
    }
    final field = owner.renderEditable;
    final s = owner.textEditingValue.selection;
    double? nearest;
    for (final (end, other) in [(s.start, s.end), (s.end, s.start)]) {
      final caret = field.getLocalRectForCaret(TextPosition(offset: end));
      final middle = field.localToGlobal(caret.center);
      final d = at - middle;
      if (d.dx.abs() > 22 || d.dy.abs() > caret.height / 2 + 22) continue;
      if (nearest != null && nearest <= d.distance) continue;
      nearest = d.distance;
      _grip = (field: field, fixed: other, grab: d);
    }
    if (_grip != null && _onMenu(e)) _grip = null;
    return _grip != null;
  }

  bool _allows(PointerDownEvent e) {
    _held = null;
    if (e.kind != PointerDeviceKind.touch) return false;
    if (_takeEnd(e)) {
      _held = _grip!.field;
      return true;
    }
    final field = _fieldAt(e);
    final owner = field == null ? null : _stateOf(field);
    if (owner == null || !owner.widget.selectionEnabled) return false;
    _held = field;
    return true;
  }

  void _holdStart(LongPressStartDetails d) {
    final field = _held;
    final owner = field == null ? null : _stateOf(field);
    if (field == null || owner == null) return;
    _tap = null;
    _from = d.globalPosition;
    owner.hideToolbar(false);
    if (_grip == null) field.selectWordsInRange(from: _from, cause: SelectionChangedCause.longPress);
    HapticFeedback.selectionClick();
    owner.showMagnifier(d.globalPosition);
  }

  void _holdMove(LongPressMoveUpdateDetails d) {
    final field = _held;
    final owner = field == null ? null : _stateOf(field);
    if (field == null || owner == null) return;
    if (_grip != null) return _moveEnd(d.globalPosition);
    field.selectWordsInRange(from: _from, to: d.globalPosition, cause: SelectionChangedCause.longPress);
    owner.showMagnifier(d.globalPosition);
  }

  void _moveEnd(Offset finger) {
    final grip = _grip;
    final owner = grip == null ? null : _stateOf(grip.field);
    if (grip == null || owner == null) return;
    final to = grip.field.getPositionForPoint(finger - grip.grab).offset;
    if (to != grip.fixed) {
      owner.userUpdateTextEditingValue(
        owner.textEditingValue.copyWith(
          selection: TextSelection(baseOffset: math.min(grip.fixed, to), extentOffset: math.max(grip.fixed, to)),
        ),
        SelectionChangedCause.longPress,
      );
    }
    owner.showMagnifier(finger);
  }

  void _dragStart(DragStartDetails d) {
    _held = _grip?.field;
    _tap = null;
    if (_held != null) _stateOf(_held!)?.hideToolbar(false);
  }

  void _holdEnd() {
    final owner = _held == null ? null : _stateOf(_held!);
    _held = null;
    if (owner == null) return;
    owner.hideMagnifier();
    owner.showToolbar();
    if (!owner.widget.readOnly) refocusWebTextInput();
  }

  void _holdCancel() {
    final owner = _held == null ? null : _stateOf(_held!);
    _held = null;
    owner?.hideMagnifier();
  }

  void _down(PointerDownEvent e) {
    _tap = null;
    if (e.kind != PointerDeviceKind.touch) return;
    final field = _fieldAt(e);
    final owner = field == null ? null : _stateOf(field);
    if (field == null || owner == null || owner.widget.readOnly || !owner.widget.selectionEnabled) return;
    _tap = (
      field: field,
      pointer: e.pointer,
      at: e.position,
      time: e.timeStamp,
      focused: field.hasFocus,
      before: owner.textEditingValue.selection,
      // ignore: invalid_use_of_visible_for_testing_member
      menu: owner.selectionOverlay?.toolbarIsVisible ?? false,
    );
  }

  void _up(PointerUpEvent e) {
    final tap = _tap;
    _tap = null;
    if (tap == null || tap.pointer != e.pointer) return;
    if ((e.position - tap.at).distance > kTouchSlop || e.timeStamp - tap.time >= _hold) return;
    // Once Flutter has answered the tap itself.
    scheduleMicrotask(() {
      final field = tap.field;
      final owner = _stateOf(field);
      if (owner == null) return;
      refocusWebTextInput();
      // The second tap of two, or a tap inside what is selected.
      if (!owner.textEditingValue.selection.isCollapsed) return;
      final letter = field.getPositionForPoint(tap.at).offset;
      if (owner.textEditingValue.selection.baseOffset != letter) {
        field.selectPositionAt(from: tap.at, cause: SelectionChangedCause.tap);
      }
      owner.hideToolbar(false);
      if (tap.focused && tap.before.isCollapsed && tap.before.baseOffset == letter && !tap.menu) owner.showToolbar();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return widget.child;
    return Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      child: RawGestureDetector(
        gestures: {
          _HoldRecognizer: GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
            () => _HoldRecognizer(allows: _allows, duration: _hold),
            (r) => r
              ..onLongPressStart = _holdStart
              ..onLongPressMoveUpdate = _holdMove
              ..onLongPressEnd = ((_) => _holdEnd())
              ..onLongPressCancel = _holdCancel,
          ),
          // An end moves with the finger at once; Flutter's handles wait for
          // 18 points, which is three letters.
          _EndRecognizer: GestureRecognizerFactoryWithHandlers<_EndRecognizer>(
            () => _EndRecognizer(allows: _takeEnd),
            (r) => r
              ..dragStartBehavior = DragStartBehavior.down
              ..gestureSettings = const DeviceGestureSettings(touchSlop: 2)
              ..onStart = _dragStart
              ..onUpdate = ((d) => _moveEnd(d.globalPosition))
              ..onEnd = ((_) => _holdEnd())
          ),
        },
        child: widget.child,
      ),
    );
  }
}

class _HoldRecognizer extends LongPressGestureRecognizer {
  _HoldRecognizer({required this.allows, super.duration});
  final bool Function(PointerDownEvent) allows;

  @override
  bool isPointerAllowed(PointerDownEvent event) => super.isPointerAllowed(event) && allows(event);
}

class _EndRecognizer extends PanGestureRecognizer {
  _EndRecognizer({required this.allows});
  final bool Function(PointerDownEvent) allows;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event is PointerDownEvent && super.isPointerAllowed(event) && allows(event);
}
