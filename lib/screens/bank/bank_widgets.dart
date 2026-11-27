// lib/screens/bank/bank_widgets.dart
//
// Componentes visuais e animados da jornada "Banco": cabeçalho com orbe e anel de meta,
// contador animado, botão com brilho, chip e explosão de comemoração.
// Tudo com valores fixos (sem Random no build), então nada pisca nem recomeça sozinho.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'bank_data.dart';

// ---------------------------------------------------------------------------
// Chip
// ---------------------------------------------------------------------------

class BankChip extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const BankChip({super.key, required this.text, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              style: GoogleFonts.poppins(
                  color: color, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Contador animado
// ---------------------------------------------------------------------------

class BankCountUp extends StatelessWidget {
  final double value;
  final String Function(double) fmt;
  final TextStyle style;
  final bool hidden;

  const BankCountUp({
    super.key,
    required this.value,
    required this.fmt,
    required this.style,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(hidden ? '••••' : fmt(v), style: style),
    );
  }
}

// ---------------------------------------------------------------------------
// Cabeçalho: fundo vivo + orbe + anel da meta + número
// ---------------------------------------------------------------------------

class BankHero extends StatefulWidget {
  final double? totalKg;
  final bool hidden;
  final bool hasBudget;
  final double percent;
  final Color accent;
  final String Function(double) fmt;
  final List<Widget> chips;

  const BankHero({
    super.key,
    required this.totalKg,
    required this.hidden,
    required this.hasBudget,
    required this.percent,
    required this.accent,
    required this.fmt,
    required this.chips,
  });

  @override
  State<BankHero> createState() => _BankHeroState();
}

class _BankHeroState extends State<BankHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop;

  @override
  void initState() {
    super.initState();
    _loop = AnimationController(vsync: this, duration: const Duration(seconds: 16))
      ..repeat();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double ringTarget = widget.hasBudget
        ? (widget.percent / 100).clamp(0.0, 1.0).toDouble()
        : 1.0;
    final total = widget.totalKg;

    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _loop,
              builder: (context, _) => CustomPaint(
                painter: _HeroBgPainter(_loop.value, widget.accent),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 22, 16, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 176,
                  height: 176,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: ringTarget),
                        duration: const Duration(milliseconds: 1600),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => AnimatedBuilder(
                          animation: _loop,
                          builder: (context, _) => CustomPaint(
                            size: const Size(176, 176),
                            painter: _OrbPainter(
                              t: _loop.value,
                              progress: v,
                              accent: widget.accent,
                              dimRing: !widget.hasBudget,
                            ),
                          ),
                        ),
                      ),
                      const Icon(Icons.eco_rounded, size: 46, color: Colors.white),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'PEGADA DE CARBONO DO MÊS',
                  style: GoogleFonts.poppins(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                if (total == null)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                else
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      BankCountUp(
                        value: total,
                        fmt: widget.fmt,
                        hidden: widget.hidden,
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 46,
                          fontWeight: FontWeight.w700,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'kg CO₂e',
                        style: GoogleFonts.poppins(
                          color: widget.accent,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.chips,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Particle {
  final double x;
  final double phase;
  final double size;
  final int speed;
  const _Particle(this.x, this.phase, this.size, this.speed);
}

final List<_Particle> _kParticles = _makeParticles();

List<_Particle> _makeParticles() {
  final r = math.Random(11);
  return List<_Particle>.generate(
    30,
    (i) => _Particle(
      r.nextDouble(),
      r.nextDouble(),
      0.7 + r.nextDouble() * 1.7,
      1 + r.nextInt(3),
    ),
  );
}

class _HeroBgPainter extends CustomPainter {
  final double t;
  final Color accent;
  _HeroBgPainter(this.t, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0A2A2C), Color(0xFF0B1722), Color(0xFF0B0F14)],
        ).createShader(rect),
    );

    // Auroras que se movem devagar (movimento contínuo, sem salto no fim do ciclo).
    final a1 = Offset(
      size.width * (0.25 + 0.12 * math.sin(t * 2 * math.pi)),
      size.height * (0.22 + 0.05 * math.cos(t * 2 * math.pi)),
    );
    final a2 = Offset(
      size.width * (0.78 + 0.1 * math.cos(t * 2 * math.pi)),
      size.height * (0.55 + 0.06 * math.sin(t * 2 * math.pi)),
    );
    _blob(canvas, a1, size.width * 0.6, accent.withValues(alpha: 0.22));
    _blob(canvas, a2, size.width * 0.5, kBankCyan.withValues(alpha: 0.14));

    // Partículas subindo, aparecendo e sumindo com suavidade.
    for (final p in _kParticles) {
      final prog = (t * p.speed + p.phase) % 1.0;
      final y = size.height * (1.0 - prog);
      final x = size.width * p.x + math.sin((prog + p.phase) * 2 * math.pi) * 10;
      final alpha = math.sin(math.pi * prog) * 0.55;
      canvas.drawCircle(
        Offset(x, y),
        p.size,
        Paint()..color = accent.withValues(alpha: alpha),
      );
    }
  }

  void _blob(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant _HeroBgPainter old) =>
      old.t != t || old.accent != accent;
}

class _OrbPainter extends CustomPainter {
  final double t;
  final double progress;
  final Color accent;
  final bool dimRing;

  _OrbPainter({
    required this.t,
    required this.progress,
    required this.accent,
    required this.dimRing,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 4);
    final r = 50.0 + 2.5 * pulse;

    // Halo que respira.
    final haloR = r + 30 + 8 * pulse;
    canvas.drawCircle(
      c,
      haloR,
      Paint()
        ..shader = RadialGradient(
          colors: [accent.withValues(alpha: 0.38), accent.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: c, radius: haloR)),
    );

    // Orbe.
    final deep = Color.lerp(accent, const Color(0xFF062B2A), 0.7) ?? accent;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [accent.withValues(alpha: 0.95), deep],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );

    // Anel da meta.
    const ringR = 76.0;
    final ringRect = Rect.fromCircle(center: c, radius: ringR);
    canvas.drawCircle(
      c,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..color = Colors.white.withValues(alpha: 0.10),
    );
    if (progress > 0.002) {
      final sweep = 2 * math.pi * progress;
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: sweep,
          colors: [
            accent.withValues(alpha: dimRing ? 0.25 : 0.5),
            accent.withValues(alpha: dimRing ? 0.45 : 1.0),
          ],
          transform: const GradientRotation(-math.pi / 2),
        ).createShader(ringRect);
      canvas.drawArc(ringRect, -math.pi / 2, sweep, false, arc);

      if (!dimRing) {
        final a = -math.pi / 2 + sweep;
        final tip = Offset(c.dx + ringR * math.cos(a), c.dy + ringR * math.sin(a));
        canvas.drawCircle(
            tip, 9, Paint()..color = accent.withValues(alpha: 0.30));
        canvas.drawCircle(tip, 4.5, Paint()..color = Colors.white);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OrbPainter old) =>
      old.t != t || old.progress != progress || old.accent != accent;
}

// ---------------------------------------------------------------------------
// Botão com brilho que passa de tempos em tempos
// ---------------------------------------------------------------------------

class BankSheenButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final List<Color> colors;
  final Color textColor;

  const BankSheenButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.colors = const [kBankMint, kBankCyan],
    this.textColor = const Color(0xFF04211A),
  });

  @override
  State<BankSheenButton> createState() => _BankSheenButtonState();
}

class _BankSheenButtonState extends State<BankSheenButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 5))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            Container(
              height: 56,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: widget.colors),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, color: widget.textColor, size: 22),
                  const SizedBox(width: 10),
                  Text(
                    widget.label,
                    style: GoogleFonts.poppins(
                      color: widget.textColor,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) =>
                      CustomPaint(painter: _SheenPainter(_c.value)),
                ),
              ),
            ),
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(onTap: widget.onTap),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheenPainter extends CustomPainter {
  final double t;
  _SheenPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    if (t > 0.3) return;
    final p = t / 0.3;
    final bw = size.width * 0.26;
    final x = -bw + (size.width + bw * 2) * p;
    final rect = Rect.fromLTWH(0, 0, bw, size.height);
    canvas.save();
    canvas.translate(x, 0);
    canvas.transform(Matrix4.skewX(-0.35).storage);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0x00FFFFFF), Color(0x33FFFFFF), Color(0x00FFFFFF)],
        ).createShader(rect),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SheenPainter old) => old.t != t;
}

// ---------------------------------------------------------------------------
// Explosão de comemoração (ao compensar)
// ---------------------------------------------------------------------------

class BankBurst extends StatefulWidget {
  final VoidCallback onDone;
  const BankBurst({super.key, required this.onDone});

  @override
  State<BankBurst> createState() => _BankBurstState();
}

class _BankBurstState extends State<BankBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          size: Size.infinite,
          painter: _BurstPainter(_c.value),
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  final double t;
  _BurstPainter(this.t);

  static const List<Color> _colors = [kBankMint, kBankCyan, kBankAmber, Colors.white];

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, size.height * 0.34);
    final e = Curves.easeOutCubic.transform(t);
    final fade = (1 - t * t).clamp(0.0, 1.0).toDouble();
    for (int i = 0; i < 48; i++) {
      final angle = i * 2.399963 + 0.4;
      final speed = 120.0 + ((i * 37) % 180);
      final dx = math.cos(angle) * speed * e;
      final dy = math.sin(angle) * speed * e + 240 * t * t;
      final pos = origin + Offset(dx, dy);
      final color = _colors[i % _colors.length].withValues(alpha: fade);
      final s = 3.0 + (i % 4);
      final paint = Paint()..color = color;
      if (i.isEven) {
        canvas.drawCircle(pos, s, paint);
      } else {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(angle + t * 6);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: s * 3.2, height: s * 1.6),
            Radius.circular(s),
          ),
          paint,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => old.t != t;
}
