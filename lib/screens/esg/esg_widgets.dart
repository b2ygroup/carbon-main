// lib/screens/esg/esg_widgets.dart
//
// Peças visuais do cockpit ESG: contador animado, anel de progresso,
// entrada escalonada, cartão de vidro e faixa de notícias em movimento.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

const Color kEsgBg1 = Color(0xFF070B10);
const Color kEsgBg2 = Color(0xFF0B1A16);
const Color kEsgCard = Color(0xFF111820);
const Color kEsgGreen = Color(0xFF00E676);
const Color kEsgCyan = Color(0xFF18FFFF);
const Color kEsgAmber = Color(0xFFFFC107);
const Color kEsgScope1 = Color(0xFFFF6E40);
const Color kEsgScope2 = Color(0xFFFFD740);
const Color kEsgScope3 = Color(0xFF40C4FF);

final NumberFormat esgNum1 = NumberFormat('#,##0.0', 'pt_BR');
final NumberFormat esgNum0 = NumberFormat('#,##0', 'pt_BR');

String esgTons(double t) {
  if (t >= 1000) return '${esgNum0.format(t)} t';
  if (t >= 10) return '${esgNum1.format(t)} t';
  return '${NumberFormat('#,##0.00', 'pt_BR').format(t)} t';
}

class EsgCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? borderColor;
  const EsgCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: kEsgCard,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor ?? Colors.white10),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8)),
        ],
      ),
      child: child,
    );
  }
}

class EsgSectionTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  const EsgSectionTitle(this.title, {super.key, this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Entrada com fade + deslocamento; o atraso cria o efeito escalonado.
class EsgReveal extends StatelessWidget {
  final int index;
  final Widget child;
  const EsgReveal({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 450 + index * 140),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - v) * 24), child: c),
      ),
      child: child,
    );
  }
}

class EsgCounter extends StatelessWidget {
  final double value;
  final String Function(double) format;
  final TextStyle style;
  const EsgCounter({
    super.key,
    required this.value,
    required this.format,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 1300),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color c1;
  final Color c2;
  _RingPainter(this.progress, this.c1, this.c2);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.085;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = Colors.white10;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    final sweep = math.pi * 2 * progress.clamp(0.0, 1.0);
    if (sweep <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [c1, c2],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, paint);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress;
}

class EsgRing extends StatelessWidget {
  final double progress;
  final double size;
  final Widget center;
  const EsgRing({super.key, required this.progress, required this.center, this.size = 150});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress),
      duration: const Duration(milliseconds: 1500),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(v, kEsgGreen, kEsgCyan),
          child: Center(child: center),
        ),
      ),
    );
  }
}

/// Barra horizontal animada com rótulo e valor.
class EsgBarRow extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double fraction;
  final Color color;
  const EsgBarRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.fraction,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5))),
            const SizedBox(width: 8),
            Text(valueLabel,
                style: const TextStyle(
                    color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 5),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 1000),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: v,
                minHeight: 8,
                backgroundColor: Colors.white10,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class EsgNewsItem {
  final String title;
  final String source;
  final String url;
  final DateTime? publishedAt;
  const EsgNewsItem(this.title, this.source, this.url, this.publishedAt);
}

/// Faixa de manchetes que corre da direita para a esquerda. Toque abre o link.
class EsgTicker extends StatefulWidget {
  final List<EsgNewsItem> items;
  final void Function(EsgNewsItem) onTap;
  const EsgTicker({super.key, required this.items, required this.onTap});

  @override
  State<EsgTicker> createState() => _EsgTickerState();
}

class _EsgTickerState extends State<EsgTicker> {
  final ScrollController _c = ScrollController();
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!_c.hasClients || !_c.position.hasContentDimensions) return;
      final max = _c.position.maxScrollExtent;
      if (max <= 0) return;
      var next = _c.offset + 1.1;
      if (next >= max / 2) next -= max / 2;
      _c.jumpTo(next);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final doubled = [...widget.items, ...widget.items];
    return Container(
      height: 40,
      decoration: const BoxDecoration(
        color: Color(0xFF0A1210),
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          color: kEsgGreen,
          child: Text('NOTÍCIAS',
              style: GoogleFonts.rajdhani(
                  color: Colors.black, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _c,
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                for (final n in doubled)
                  InkWell(
                    onTap: () => widget.onTap(n),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      child: Row(children: [
                        const Icon(Icons.circle, size: 6, color: kEsgGreen),
                        const SizedBox(width: 8),
                        Text(n.title,
                            style: const TextStyle(color: Colors.white, fontSize: 12.5)),
                        if (n.source.isNotEmpty)
                          Text('  ·  ${n.source}',
                              style: const TextStyle(color: Colors.white38, fontSize: 11.5)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}
