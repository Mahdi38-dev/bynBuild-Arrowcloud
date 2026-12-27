import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'store.dart';

class WorldTheme {
  const WorldTheme(this.name, this.top, this.bottom, this.a, this.b);
  final String name;
  final Color top, bottom, a, b;
}

const worlds = [
  WorldTheme('البداية', Color(0xff0d1540), Color(0xff02030c), Color(0xff4d7cff), Color(0xff22e0ff)),
  WorldTheme('العالم المتجمد', Color(0xff07334a), Color(0xff01080f), Color(0xff38bdf8), Color(0xffb6f4ff)),
  WorldTheme('مدينة النيون', Color(0xff26083f), Color(0xff06010e), Color(0xffff3fc8), Color(0xff8b5cff)),
  WorldTheme('البعد المظلم', Color(0xff1d0716), Color(0xff020103), Color(0xffd1286b), Color(0xff6d38e0)),
  WorldTheme('اللانهاية', Color(0xff2a1804), Color(0xff050201), Color(0xffffb020), Color(0xffff5a3c)),
];

/// ألوان الأسهم العادية لكل مظهر.
const skinPalettes = [
  [Color(0xff35e6ff), Color(0xff4f9dff), Color(0xff6ff7e0)],
  [Color(0xff3ee6a0), Color(0xff9df25a), Color(0xff22d3c5)],
  [Color(0xffff6fb5), Color(0xffff8a7a), Color(0xffe879f9)],
  [Color(0xfff2f4ff), Color(0xffaebcff), Color(0xffd9d2ff)],
];

/// يرسم سهماً كشعاع طاقة متوهج. [runs] أجزاء المسار (تنقطع عند البوابات).
void drawBeam(Canvas c, List<List<Offset>> runs, Color color, double cell, {double alpha = 1, double? pulse}) {
  runs = [for (final r in runs) if (r.length > 1) r];
  if (runs.isEmpty) return;
  final path = Path();
  var total = 0.0;
  for (final run in runs) {
    path.moveTo(run.first.dx, run.first.dy);
    for (var i = 1; i < run.length; i++) {
      total += (run[i] - run[i - 1]).distance;
      if (i == run.length - 1) {
        path.lineTo(run[i].dx, run[i].dy);
        break;
      }
      final back = run[i - 1] - run[i], next = run[i + 1] - run[i];
      final r = min(cell * .42, min(back.distance, next.distance) / 2);
      final p = run[i] + back / max(back.distance, .001) * r, q = run[i] + next / max(next.distance, .001) * r;
      path.lineTo(p.dx, p.dy);
      path.quadraticBezierTo(run[i].dx, run[i].dy, q.dx, q.dy);
    }
  }
  final tail = runs.first.first, end = runs.last.last;
  var dir = end - runs.last[runs.last.length - 2];
  dir /= max(dir.distance, .001);
  final side = Offset(-dir.dy, dir.dx);

  Paint stroke(double width, Color col) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = col;

  c.drawPath(path, stroke(cell * .46, color.withValues(alpha: .09 * alpha)));
  c.drawPath(path, stroke(cell * .27, color.withValues(alpha: .2 * alpha)));
  final body = stroke(cell * .15, color.withValues(alpha: alpha));
  if ((end - tail).distance > 1) {
    body.shader =
        ui.Gradient.linear(tail, end, [color.withValues(alpha: .5 * alpha), color.withValues(alpha: alpha)]);
  }
  c.drawPath(path, body);
  c.drawPath(path, stroke(cell * .045, Colors.white.withValues(alpha: .65 * alpha)));
  c.drawCircle(tail, cell * .11, Paint()..color = color.withValues(alpha: .8 * alpha));

  final tip = end + dir * cell * .4;
  final head = Path()
    ..addPolygon([
      tip,
      end - dir * cell * .1 + side * cell * .27,
      end + dir * cell * .04,
      end - dir * cell * .1 - side * cell * .27,
    ], true);
  c.drawPath(head, stroke(cell * .2, color.withValues(alpha: .22 * alpha)));
  c.drawPath(head, Paint()..color = Color.lerp(color, Colors.white, .25)!.withValues(alpha: alpha));

  if (pulse == null) return;
  var at = pulse * total;
  for (final run in runs) {
    for (var i = 1; i < run.length; i++) {
      final v = run[i] - run[i - 1];
      if (at <= v.distance) {
        final o = run[i - 1] + v * (at / max(v.distance, .001));
        c.drawCircle(o, cell * .17, Paint()..color = color.withValues(alpha: .35 * alpha));
        c.drawCircle(o, cell * .07, Paint()..color = Colors.white.withValues(alpha: alpha));
        return;
      }
      at -= v.distance;
    }
  }
}

class Cosmos extends StatefulWidget {
  const Cosmos({super.key, this.world = 0});
  final int world;

  @override
  State<Cosmos> createState() => _CosmosState();
}

class _CosmosState extends State<Cosmos> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 60))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _CosmosPainter(_c, worlds[widget.world])));
}

class _CosmosPainter extends CustomPainter {
  _CosmosPainter(this.t, this.theme) : super(repaint: t);
  final Animation<double> t;
  final WorldTheme theme;

  static final _rand = Random(7);
  static final _stars = List.generate(130, (_) => List.generate(4, (_) => _rand.nextDouble()));

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s, a = t.value * 2 * pi;
    canvas.drawRect(
        rect, Paint()..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [theme.top, theme.bottom]));

    void nebula(Offset o, double r, Color col, double alpha) => canvas.drawCircle(
        o, r, Paint()..shader = ui.Gradient.radial(o, r, [col.withValues(alpha: alpha), col.withValues(alpha: 0)]));
    nebula(Offset(s.width * (.15 + .12 * sin(a)), s.height * (.2 + .05 * cos(a * 2))), s.width * .8, theme.a, .28);
    nebula(Offset(s.width * (.9 + .1 * cos(a)), s.height * (.62 + .07 * sin(a))), s.width * .75, theme.b, .2);
    nebula(Offset(s.width * (.3 + .2 * cos(a)), s.height * 1.0), s.width * .7, theme.a, .16);

    for (final p in _stars) {
      final twinkle = (sin(a * (8 + (p[3] * 20).floor()) + p[2] * 7) + 1) / 2;
      canvas.drawCircle(Offset(p[0] * s.width, p[1] * s.height), .4 + p[2] * p[2] * 1.5,
          Paint()..color = Colors.white.withValues(alpha: .15 + .6 * twinkle * p[3]));
    }

    // شهاب على هيئة سهم
    final k = (t.value * 9) % 1;
    if (k < .18) {
      final n = (t.value * 9).floor();
      final from = Offset(s.width * ((n * .37) % 1), s.height * ((n * .23) % .6));
      final head = from + const Offset(1, .7) * (k / .18) * s.width * .6;
      canvas.drawLine(
          head - const Offset(70, 49),
          head,
          Paint()
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..shader = ui.Gradient.linear(
                head - const Offset(70, 49), head, [theme.b.withValues(alpha: 0), Colors.white]));
    }
  }

  @override
  bool shouldRepaint(_CosmosPainter old) => old.theme != theme;
}

/// خلفية كونية مع محتوى الصفحة.
class Shell extends StatelessWidget {
  const Shell({super.key, this.world = 0, required this.child});
  final int world;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Cosmos(world: world),
        Scaffold(backgroundColor: Colors.transparent, body: SafeArea(child: child)),
      ]);
}

Route<void> fadeRoute(Widget page) => PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) {
        final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
            opacity: curve, child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(curve), child: child));
      },
    );

/// ينكمش عند اللمس.
class Tappable extends StatefulWidget {
  const Tappable({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Tappable> createState() => _TappableState();
}

class _TappableState extends State<Tappable> {
  var _down = false;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = widget.onTap != null),
          onTapUp: (_) => setState(() => _down = false),
          onTapCancel: () => setState(() => _down = false),
          onTap: widget.onTap == null
              ? null
              : () {
                  Sfx.buzz();
                  widget.onTap!();
                },
          child: AnimatedScale(
              scale: _down ? .93 : 1, duration: const Duration(milliseconds: 110), child: widget.child),
        ),
      );
}

/// بطاقة زجاجية بحدود متوهجة.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.color = Colors.white, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [color.withValues(alpha: .16), Colors.white.withValues(alpha: .03)]),
          border: Border.all(color: color.withValues(alpha: .3)),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 8))],
        ),
        child: child,
      );
}

/// أيقونة داخل كرة متدرجة.
class Orb extends StatelessWidget {
  const Orb(this.icon, this.color, {super.key, this.size = 48});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
              center: const Alignment(-.4, -.5),
              colors: [Color.lerp(color, Colors.white, .6)!, color, Color.lerp(color, Colors.black, .65)!]),
          boxShadow: [BoxShadow(color: color.withValues(alpha: .5), blurRadius: size * .35)],
        ),
        child: Icon(icon, color: Colors.white, size: size * .52),
      );
}

class RoundButton extends StatelessWidget {
  const RoundButton(this.icon, this.label, this.onTap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Tappable(
          onTap: onTap,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .08),
              border: Border.all(color: Colors.white24),
            ),
            child: Icon(icon, size: 22),
          ),
        ),
      );
}

class CoinChip extends StatelessWidget {
  const CoinChip({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (_, __) => Glass(
          color: Colors.amber,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.stars_rounded, color: Colors.amber, size: 20),
            const SizedBox(width: 6),
            Text('${store.coins}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          ]),
        ),
      );
}

/// زر رئيسي متدرج ومتوهج.
class GlowButton extends StatelessWidget {
  const GlowButton({super.key, required this.label, required this.onTap, this.sub, this.glow = 0});
  final String label;
  final String? sub;
  final VoidCallback onTap;
  final double glow;

  @override
  Widget build(BuildContext context) => Tappable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(40),
            gradient: const LinearGradient(colors: [Color(0xff16c8ff), Color(0xff6c4dff), Color(0xffe64bd0)]),
            border: Border.all(color: Colors.white54, width: 1.5),
            boxShadow: [
              BoxShadow(
                  color: const Color(0xff6c4dff).withValues(alpha: .55 + .3 * glow),
                  blurRadius: 18 + 18 * glow,
                  spreadRadius: 3 * glow),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
            if (sub != null) Text(sub!, style: const TextStyle(color: Colors.white70)),
          ]),
        ),
      );
}

/// قيمة تنبض بين 0 و1.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.builder});
  final Widget Function(double) builder;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _c, builder: (_, __) => widget.builder(Curves.easeInOut.transform(_c.value)));
}
