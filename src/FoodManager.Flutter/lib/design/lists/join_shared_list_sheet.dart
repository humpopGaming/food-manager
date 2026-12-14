// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s "JOIN
// SHEET" block (`joinSheetOpenState`/`joinBackdropStyle`/`joinSheetStyle`)
// and its `openJoinSheet`/`closeJoinSheet`/`onJoinDigitChange`/
// `onJoinDigitKeyDown`/`onJoinDigitPaste`/`submitJoinCode` handlers plus the
// `joinBoxes`/`joinBtnStyle` render-prop builders. No `components/`
// `.prompt.md` entry exists for this element — same "no inventory entry"
// fallback `ConfirmDialogs.md`/`CollaboratorsSheet.md` used. Full extraction
// at `specs/008-design-system-component-library/extractions/
// JoinSharedListSheet.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell but leaves its `onDone` null
//   (same reasoning as every other sheet built so far): this sheet's header
//   needs a title *and* a Done link on one row, which the shell's fixed
//   Done-only slot doesn't offer (extraction §8).
// - Five `TextEditingController`s + five `FocusNode`s (one pair per box)
//   are used instead of a single hidden input, so Flutter's native
//   per-field focus/keyboard semantics do the auto-advance/backspace/paste
//   work the prototype does by hand via
//   `document.getElementById('joinbox-'+i).focus()` (extraction
//   translation decision 1).
// - Flutter's `TextField` has no native paste event. Paste is detected
//   heuristically via a per-box `_DigitBoxFormatter` (`TextInputFormatter`,
//   not `onChanged`, so it sees the *old* value too): typing a replacement
//   digit into an already-filled box (old length 1 -> new length 2) is a
//   correction, not a paste — the formatter keeps only the newly-typed
//   character. Only new length >= 3, or new length == 2 starting from an
//   *empty* box, reads as a genuine multi-character paste and is passed
//   through to `_onDigitChanged`/`_distributePaste` unmodified — matching
//   `onJoinDigitPaste`'s `d = ['','','','','']` reset. (2026-08-15 critic
//   review: an earlier version treated *any* 2-character `onChanged` as a
//   paste, which meant retyping over an already-filled box — the single
//   most natural correction gesture — silently wiped the other four boxes.
//   Fixed by moving the length check into a formatter that can see the old
//   value, per the above.) No `maxLength`/`LengthLimitingTextInputFormatter`
//   is applied, since that would truncate genuine pastes down to a single
//   character before this logic ever saw the rest.
// - The error text region is reused for the real service's three distinct
//   failure reasons (not-found/already-used/expired), not just the
//   prototype's single local "Enter all 5 digits" validation message — the
//   prototype's `submitJoinCode` never actually calls a server, so it has
//   no observed rendering for a server-rejected code at all (extraction §2
//   Gap). [errorMessage] lets the caller format a thrown error into that
//   text, mirroring `FmShareListSheet.generateCode`'s and
//   `FmCollaboratorsSheet.onRemovePerson`'s caller-owned-service-semantics
//   precedent — this widget knows nothing about `RedeemException`.
// - No per-box red/error border exists in the prototype to port — the
//   error is text-only, exactly matching the one error state the prototype
//   shows (extraction §2/§6).
// - A loading state (spinner in the Join button, boxes disabled) is added
//   because the real join is an async network call, unlike the prototype's
//   synchronous fake one (extraction §2).
// - The success state is a brief in-sheet confirmation message (matching
//   the pre-existing ad hoc `lib/pages/join_household_sheet.dart` this
//   component replaces) rather than the prototype's instant close-then-
//   toast — closing the sheet and showing a toast remain the caller's job
//   (extraction §2/§7), consistent with every other sheet in this library
//   not performing its own navigation.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../tokens/colors.dart';
import '../tokens/typography.dart';

/// The "Accept shared list" sheet (Settings > "Join via code"): a 5-digit
/// segmented code entry with real auto-advance/backspace-to-previous/paste-
/// fills-all-boxes handling, gated Join button, and an error slot for the
/// real service's distinct failure reasons. See
/// `specs/008-design-system-component-library/extractions/
/// JoinSharedListSheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmJoinSharedListSheet extends StatefulWidget {
  const FmJoinSharedListSheet({
    required this.onSubmit,
    this.errorMessage,
    this.title = 'Accept shared list',
    this.helperText =
        'Enter the 5-digit code someone sent you to add their list to your account.',
    this.successMessage = "You've joined the shared list.",
    this.initialCode,
    super.key,
  });

  /// A code to show already filled in — the sheet is opened from an invite link. Anything that
  /// is not exactly five digits is ignored. Joining still needs the person's tap.
  final String? initialCode;

  /// Redeems the assembled 5-digit [code]. Awaited before this widget shows
  /// its success state; a thrown error surfaces [errorMessage]'s formatting
  /// of it (or a generic fallback) in the error slot instead.
  final Future<void> Function(String code) onSubmit;

  /// Formats a thrown [onSubmit] error into the text shown in the error
  /// slot. Left `null`, a generic connection-failure message is shown for
  /// every error — the caller supplies this to distinguish real service
  /// failure reasons (e.g. `RedeemException`'s not-found/already-used/
  /// expired).
  final String Function(Object error)? errorMessage;

  final String title;
  final String helperText;
  final String successMessage;

  @override
  State<FmJoinSharedListSheet> createState() => _FmJoinSharedListSheetState();
}

/// Distinguishes "retyped a digit into an already-filled box" (a
/// correction — keep only the new keystroke) from "pasted a multi-digit
/// code" (keep the whole string, let `_onDigitChanged` hand it to
/// `_distributePaste`). Only possible as a [TextInputFormatter] rather than
/// in `onChanged`, since only the formatter sees [oldValue] — see this
/// file's header for why an earlier `onChanged`-only heuristic broke on
/// this exact correction gesture.
class _DigitBoxFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (oldValue.text.length == 1 && newValue.text.length == 2) {
      final String kept = newValue.text.substring(newValue.text.length - 1);
      return TextEditingValue(
        text: kept,
        selection: TextSelection.collapsed(offset: kept.length),
      );
    }
    return newValue;
  }
}

class _FmJoinSharedListSheetState extends State<FmJoinSharedListSheet> {
  late final List<TextEditingController> _controllers;
  late final List<FocusNode> _focusNodes;
  bool _distributing = false;
  bool _loading = false;
  bool _joined = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final String? initial = widget.initialCode;
    final bool prefill = initial != null && RegExp(r'^\d{5}$').hasMatch(initial);
    _controllers = List<TextEditingController>.generate(
      5,
      (int i) => TextEditingController(text: prefill ? initial[i] : ''),
    );
    _focusNodes = List<FocusNode>.generate(
      5,
      (int i) => FocusNode(onKeyEvent: (FocusNode node, KeyEvent event) => _handleKeyEvent(i, event)),
    );
  }

  @override
  void dispose() {
    for (final TextEditingController c in _controllers) {
      c.dispose();
    }
    for (final FocusNode f in _focusNodes) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _allFilled => _controllers.every((TextEditingController c) => c.text.length == 1);

  KeyEventResult _handleKeyEvent(int i, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      if (_controllers[i].text.isEmpty && i > 0) {
        setState(() {
          _controllers[i - 1].clear();
          _errorText = null;
        });
        _focusNodes[i - 1].requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft && i > 0) {
      _focusNodes[i - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight && i < 4) {
      _focusNodes[i + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _submit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onDigitChanged(int i, String value) {
    if (_distributing) {
      return;
    }
    if (value.length > 1) {
      _distributePaste(value);
      return;
    }
    setState(() => _errorText = null);
    if (value.isNotEmpty && i < 4) {
      FocusScope.of(context).requestFocus(_focusNodes[i + 1]);
    }
  }

  void _distributePaste(String raw) {
    final List<String> digits = raw.split('').take(5).toList();
    if (digits.isEmpty) {
      return;
    }
    _distributing = true;
    for (int idx = 0; idx < 5; idx++) {
      _controllers[idx].text = idx < digits.length ? digits[idx] : '';
    }
    _distributing = false;
    setState(() => _errorText = null);
    final int lastIdx = (digits.length - 1).clamp(0, 4);
    FocusScope.of(context).requestFocus(_focusNodes[lastIdx]);
  }

  Future<void> _submit() async {
    if (_loading || _joined || !_allFilled) {
      return;
    }
    final String code = _controllers.map((TextEditingController c) => c.text).join();
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      await widget.onSubmit(code);
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _joined = true;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _loading = false;
        _errorText = widget.errorMessage?.call(e) ??
            'Could not join. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FmBottomSheet(
      key: const Key('fm-join-shared-list-sheet'),
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: colors.textHi,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                key: const Key('fm-join-shared-list-done'),
                onTap: () => Navigator.of(context).maybePop(),
                child: Text(
                  'Done',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.green,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Text(
            widget.helperText,
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 13,
              height: 1.5,
              color: colors.textMuted,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: _joined ? <Widget>[_successState(colors)] : _entryState(colors),
          ),
        ),
      ],
    );
  }

  Widget _successState(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        widget.successMessage,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: FmTypography.bodyFontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colors.green,
        ),
      ),
    );
  }

  List<Widget> _entryState(FmColorScheme colors) {
    return <Widget>[
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          for (int i = 0; i < 5; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            _digitBox(colors, i),
          ],
        ],
      ),
      if (_errorText != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            _errorText!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 12,
              color: colors.red,
            ),
          ),
        ),
      const SizedBox(height: 16),
      Center(child: _joinButton(colors)),
    ];
  }

  Widget _digitBox(FmColorScheme colors, int i) {
    final bool filled = _controllers[i].text.isNotEmpty;
    return Container(
      key: Key('fm-join-shared-list-box-$i'),
      width: 48,
      height: 56,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border.all(color: filled ? colors.yellow : colors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Center(
        child: TextField(
          key: Key('fm-join-shared-list-field-$i'),
          controller: _controllers[i],
          focusNode: _focusNodes[i],
          enabled: !_loading && !_joined,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
            _DigitBoxFormatter(),
          ],
          onChanged: (String value) => _onDigitChanged(i, value),
          onSubmitted: (_) => _submit(),
          style: TextStyle(
            fontFamily: FmTypography.numberFontFamily,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: colors.textHi,
          ),
          decoration: const InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            counterText: '',
          ),
        ),
      ),
    );
  }

  Widget _joinButton(FmColorScheme colors) {
    final bool enabled = _allFilled && !_loading;
    final Color bg = _allFilled ? colors.yellow : colors.greenMuted;
    // `textOnAccent`, not `checkGlyph`: running-text button label needs
    // WCAG's 4.5:1 small-text bar, not checkGlyph's icon-tuned 3:1 —
    // checkGlyph's light-theme value measured ~3.25:1 against light-theme
    // `colors.yellow` and failed it (critic finding, 2026-08-15, surfaced
    // via the voice-assistant toggle button but equally present here —
    // see `FmColorScheme.textOnAccent`'s doc comment).
    final Color fg = _allFilled ? colors.textOnAccent : colors.textFaint;
    return Material(
      key: const Key('fm-join-shared-list-button'),
      color: bg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: enabled ? _submit : null,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          alignment: Alignment.center,
          child: _loading
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg),
                )
              : Text(
                  'Join list',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
        ),
      ),
    );
  }
}
