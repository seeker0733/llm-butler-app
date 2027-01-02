/// llm-butler 品牌标记：深墨绿底 + 白色 b 形竖笔与对话弧 + 本机节点圆点。
///
/// 与桌面图标同源几何，颜色随当前主题主色自适应，不依赖外部图片资源。
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        key: const Key('brand-mark'),
        painter: _BrandMarkPainter(
          bg: cs.primary,
          fg: cs.onPrimary,
          dot: Color.alphaBlend(
            Colors.white.withValues(alpha: 0.38),
            cs.primary,
          ),
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter({required this.bg, required this.fg, required this.dot});

  final Color bg;
  final Color fg;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100;
    final fill = Paint()..style = PaintingStyle.fill;

    // 圆角底板（1024 图标等比缩放到 100 坐标）
    fill.color = bg;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(22 * s)),
      fill,
    );

    // 竖笔
    fill.color = fg;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(24.8 * s, 22.8 * s, 37.0 * s, 79.6 * s),
        Radius.circular(6.1 * s),
      ),
      fill,
    );

    // b 形对话弧（填充环带 + 圆头）
    const cx = 54.5;
    const cy = 50.0;
    const r = 19.0;
    const w = 11.2;
    final outer = <Offset>[];
    final inner = <Offset>[];
    for (var deg = -128; deg <= 128; deg += 2) {
      final a = deg * math.pi / 180;
      outer.add(
        Offset(
          (cx + (r + w / 2) * math.cos(a)) * s,
          (cy + (r + w / 2) * math.sin(a)) * s,
        ),
      );
      inner.add(
        Offset(
          (cx + (r - w / 2) * math.cos(a)) * s,
          (cy + (r - w / 2) * math.sin(a)) * s,
        ),
      );
    }
    final path = Path()..moveTo(outer.first.dx, outer.first.dy);
    for (final o in outer.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    for (final i in inner.reversed) {
      path.lineTo(i.dx, i.dy);
    }
    path.close();
    canvas.drawPath(path, fill);
    for (final deg in [-128, 128]) {
      final a = deg * math.pi / 180;
      canvas.drawCircle(
        Offset((cx + r * math.cos(a)) * s, (cy + r * math.sin(a)) * s),
        w / 2 * s,
        fill,
      );
    }

    // 本地主机节点
    fill.color = dot;
    canvas.drawCircle(Offset(74.3 * s, 74.9 * s), 5.7 * s, fill);
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter old) =>
      old.bg != bg || old.fg != fg || old.dot != dot;
}
