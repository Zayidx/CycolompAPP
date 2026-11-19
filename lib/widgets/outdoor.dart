import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

const background = Color(0xff090d16),
    panel = Color(0xff131a29),
    outline = Color(0xff1e293b);
const green = Color(0xff10b981),
    cyan = Color(0xff06b6d4),
    red = Color(0xffef4444),
    amber = Color(0xfff59e0b),
    orange = Color(0xfffc4c02),
    muted = Color(0xffa7b5c9);

TextStyle digits(double size, [Color color = Colors.white]) =>
    GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: color,
      height: 1.05,
    );
String decimal(double value, [int digits = 1]) => value.toStringAsFixed(digits);

class Panel extends StatelessWidget {
  final Widget child;
  final Color border;
  final EdgeInsetsGeometry padding;
  const Panel({
    super.key,
    required this.child,
    this.border = outline,
    this.padding = const EdgeInsets.all(14),
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: panel,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: child,
  );
}

class Tag extends StatelessWidget {
  final String text;
  final Color color;
  const Tag(this.text, this.color, {super.key});
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: .13),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
  );
}

class Metric extends StatelessWidget {
  final String label, value, unit;
  final IconData icon;
  final Color accent;
  final double size;
  final Widget? detail;
  const Metric(
    this.label,
    this.value,
    this.unit,
    this.icon, {
    super.key,
    this.accent = cyan,
    this.size = 34,
    this.detail,
  });
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  color: muted,
                  letterSpacing: 1,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: size * 1.13,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(value, style: digits(size)),
                if (unit.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 5, bottom: 3),
                    child: Text(
                      unit,
                      style: const TextStyle(
                        color: muted,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (detail != null) ...[const SizedBox(height: 7), detail!],
      ],
    ),
  );
}

String errorText(Object e) =>
    e.toString().replaceFirst(RegExp(r'^(Bad state|FormatException): '), '');
Future<void> perform(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }
}
