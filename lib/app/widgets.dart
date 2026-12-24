import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

bool reduceMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context);

/// Any tappable thing: shrinks slightly under the finger and springs back.
class Press extends StatefulWidget {
  const Press({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.selected,
    this.shrink = true,
  });

  final VoidCallback? onTap;
  final Widget child;

  /// Replaces the child's text for screen readers.
  final String? label;
  final bool? selected;
  final bool shrink;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _down = false;
  void _set(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      selected: widget.selected,
      excludeSemantics: widget.label != null,
      onTap: widget.label == null ? null : widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: on ? (_) => _set(true) : null,
        onTapUp: on ? (_) => _set(false) : null,
        onTapCancel: on ? () => _set(false) : null,
        child: AnimatedScale(
          scale: _down && widget.shrink ? .96 : 1,
          duration: Duration(
            milliseconds: reduceMotion(context) ? 0 : (_down ? 90 : 350),
          ),
          curve: _down ? Curves.easeOut : Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: _down && !widget.shrink ? .5 : 1,
            duration: const Duration(milliseconds: 120),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// The main action of a screen.
class PillButton extends StatelessWidget {
  const PillButton(
    this.text, {
    super.key,
    required this.onTap,
    this.color = Palette.black,
    this.textColor = Colors.white,
  });

  final String text;
  final VoidCallback? onTap;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: onTap == null ? Palette.fill : color,
        shape: const StadiumBorder(),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: inter(
          18,
          weight: 600,
          color: onTap == null ? Palette.gray : textColor,
        ),
      ),
    ),
  );
}

/// A plain underlined action.
class LinkButton extends StatelessWidget {
  const LinkButton(
    this.text, {
    super.key,
    required this.onTap,
    this.color = Palette.black,
  });

  final String text;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Press(
    onTap: onTap,
    shrink: false,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: inter(17, weight: 600, color: color).copyWith(
            decoration: TextDecoration.underline,
            decorationColor: color,
          ),
        ),
      ),
    ),
  );
}

class LargeTitle extends StatelessWidget {
  const LargeTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 14),
    child: Semantics(
      header: true,
      child: Text(text, style: inter(34, weight: 700, height: 1.12)),
    ),
  );
}

class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
    child: Semantics(
      container: true,
      header: true,
      child: Text(text, style: inter(15, weight: 600, color: Palette.gray)),
    ),
  );
}

/// White rounded group with a line between its rows.
class Group extends StatelessWidget {
  const Group({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0)
            const Divider(
              height: 1,
              thickness: 1,
              indent: 16,
              endIndent: 16,
              color: Palette.line,
            ),
          child,
        ],
      ],
    ),
  );
}

class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    required this.title,
    this.detail,
    this.trailing,
    this.onTap,
    this.titleColor = Palette.black,
    this.opens = true,
  });

  final String title;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color titleColor;

  /// Whether a tap leads somewhere, rather than choosing this row.
  final bool opens;

  @override
  Widget build(BuildContext context) {
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: inter(17, weight: 600, color: titleColor)),
                  if (detail != null)
                    Text(detail!, style: inter(15, color: Palette.gray)),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            if (onTap != null && opens && trailing is! IconButton) ...[
              const SizedBox(width: 8),
              const Icon(
                CupertinoIcons.chevron_forward,
                size: 18,
                color: Color(0xFF8E8E93),
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Press(onTap: onTap, shrink: false, child: row),
    );
  }
}

class BackBar extends StatelessWidget {
  const BackBar({super.key, this.action});
  final Widget? action;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Press(
        label: 'Back',
        onTap: () => Navigator.maybePop(context),
        child: const SizedBox.square(
          dimension: 48,
          child: Icon(CupertinoIcons.chevron_back, size: 28),
        ),
      ),
      ?action,
    ],
  );
}

/// Green tick that draws itself in.
class Tick extends StatelessWidget {
  const Tick({
    super.key,
    this.size = 22,
    this.color = Palette.green,
    this.animate = false,
  });
  final double size;
  final Color color;
  final bool animate;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(begin: animate ? 0 : 1, end: 1),
    duration: Duration(milliseconds: reduceMotion(context) ? 0 : 450),
    curve: appCurve,
    builder: (_, t, _) =>
        CustomPaint(size: Size.square(size), painter: _TickPainter(t, color)),
  );
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final path = Path()
      ..moveTo(5 * s, 12.5 * s)
      ..lineTo(9.5 * s, 17 * s)
      ..lineTo(19 * s, 7.5 * s);
    final line = path.computeMetrics().first;
    canvas.drawPath(
      line.extractPath(0, line.length * t),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * s
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.t != t || old.color != color;
}

/// The last moments of real sound, newest in the middle. Flat when [levels]
/// are zero, and always flat when the phone asks for reduced motion.
class SoundBars extends StatelessWidget {
  const SoundBars({
    super.key,
    required this.levels,
    required this.color,
    this.height = 110,
  });

  /// 0 to 1, newest first.
  final List<double> levels;
  final Color color;
  final double height;
  static const count = 27;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: 5,
                height: _height(i, still),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
          ],
        ),
      ),
    );
  }

  double _height(int i, bool still) {
    final age = (i - count ~/ 2).abs();
    final level = still || age >= levels.length ? 0.0 : levels[age];
    return 5 + (height - 5) * level;
  }
}

/// Bottom sheet in the app's style.
Future<T?> showAppSheet<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<Widget> children,
  bool centered = false,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  barrierColor: const Color(0x66000000),
  barrierLabel: 'Close',
  sheetAnimationStyle: AnimationStyle(
    duration: Duration(milliseconds: reduceMotion(context) ? 0 : 500),
    reverseDuration: Duration(milliseconds: reduceMotion(context) ? 0 : 300),
    curve: appCurve,
  ),
  builder: (context) => AppSheet(
    title: title,
    message: message,
    centered: centered,
    children: children,
  ),
);

class AppSheet extends StatelessWidget {
  const AppSheet({
    super.key,
    required this.title,
    this.message,
    required this.children,
    this.centered = false,
  });
  final String title;
  final String? message;
  final List<Widget> children;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final align = centered ? TextAlign.center : TextAlign.start;
    return SafeArea(
      child: Container(
        margin: EdgeInsets.fromLTRB(
          8,
          8,
          8,
          8 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        decoration: BoxDecoration(
          color: Palette.background,
          borderRadius: BorderRadius.circular(36),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: const ShapeDecoration(
                    color: Color(0xFFC4C4C9),
                    shape: StadiumBorder(),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    textAlign: align,
                    style: inter(22, weight: 700, height: 1.2),
                  ),
                ),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Text(
                    message!,
                    textAlign: align,
                    style: inter(17, color: Palette.gray),
                  ),
                ),
              const SizedBox(height: 16),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Fills the screen with the new page from [origin] outwards.
Route<T> growFrom<T>(BuildContext context, Offset origin, Widget page) {
  final still = reduceMotion(context);
  return PageRouteBuilder<T>(
    transitionDuration: Duration(milliseconds: still ? 0 : 680),
    reverseTransitionDuration: Duration(milliseconds: still ? 0 : 240),
    pageBuilder: (_, _, _) => page,
    transitionsBuilder: (_, animation, _, child) {
      if (animation.status == AnimationStatus.reverse) {
        return FadeTransition(opacity: animation, child: child);
      }
      return ClipPath(
        clipper: _Circle(
          origin,
          CurvedAnimation(parent: animation, curve: appCurve),
        ),
        child: child,
      );
    },
  );
}

class _Circle extends CustomClipper<Path> {
  _Circle(this.origin, this.growth) : super(reclip: growth);
  final Offset origin;
  final Animation<double> growth;

  @override
  Path getClip(Size size) => Path()
    ..addOval(
      Rect.fromCircle(
        center: origin,
        radius: 28 + (size.longestSide * 1.2 - 28) * growth.value,
      ),
    );

  @override
  bool shouldReclip(_Circle old) => old.origin != origin;
}

/// Asks for text, starting from [text]. Null if closed without saving.
Future<String?> showTextSheet(
  BuildContext context, {
  required String title,
  required String text,
  bool isName = false,
}) => showAppSheet<String>(
  context,
  title: title,
  children: [_TextForm(text, isName: isName)],
);

class _TextForm extends StatefulWidget {
  const _TextForm(this.text, {required this.isName});
  final String text;
  final bool isName;
  @override
  State<_TextForm> createState() => _TextFormState();
}

class _TextFormState extends State<_TextForm> {
  late final _text = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.text,
      selection: widget.isName
          ? TextSelection(baseOffset: 0, extentOffset: widget.text.length)
          : TextSelection.collapsed(offset: widget.text.length),
    ),
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _text,
        autofocus: true,
        minLines: widget.isName ? 1 : 2,
        maxLines: widget.isName ? 1 : 8,
        maxLength: widget.isName ? 40 : null,
        textCapitalization: widget.isName
            ? TextCapitalization.words
            : TextCapitalization.sentences,
        style: inter(18, height: 1.45),
        decoration: InputDecoration(
          counterText: '',
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(width: 2),
          ),
        ),
      ),
      const SizedBox(height: 12),
      ListenableBuilder(
        listenable: _text,
        builder: (context, _) {
          final text = _text.text.trim();
          return PillButton(
            'Save',
            onTap: text.isEmpty ? null : () => Navigator.pop(context, text),
          );
        },
      ),
    ],
  );
}
