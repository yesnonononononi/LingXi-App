import 'package:material_ui/material_ui.dart';
import '../theme/lx_theme.dart';

/// PC 端 Loading 扫光文字体系（1:1 对齐 `loading-sweep.css .lx-sweep-text`）：
/// 使用当前主题的 `textMuted -> textPrimary -> textMuted` 三段渐变在 1.8s 内横向线性扫过。
class LxSweepText extends StatefulWidget {
  const LxSweepText(
    this.text, {
    super.key,
    this.active = true,
    this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
  });

  final String text;
  final bool active;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<LxSweepText> createState() => _LxSweepTextState();
}

class _LxSweepTextState extends State<LxSweepText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(LxSweepText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.lx;
    final baseStyle = widget.style ??
        TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: colors.textMuted,
        );

    if (!widget.active) {
      return Text(
        widget.text,
        style: baseStyle,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // 对应 CSS background-position: 100% -> -100%，中心高光带宽度约 10%。
        final center = 1.15 - t * 2.3;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            return LinearGradient(
              colors: [
                colors.textMuted,
                colors.textMuted,
                colors.textPrimary,
                colors.textMuted,
                colors.textMuted,
              ],
              stops: [
                (center - 0.35).clamp(0.0, 1.0),
                (center - 0.12).clamp(0.0, 1.0),
                center.clamp(0.0, 1.0),
                (center + 0.12).clamp(0.0, 1.0),
                (center + 0.35).clamp(0.0, 1.0),
              ],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: Text(
        widget.text,
        style: baseStyle.copyWith(color: Colors.white),
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      ),
    );
  }
}
