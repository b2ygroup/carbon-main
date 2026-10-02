// lib/screens/basa/basa_cockpit_screen.dart
import 'package:carbon/config/white_label_config.dart';
import 'package:carbon/screens/basa/basa_card_points_screen.dart';
import 'package:carbon/screens/basa/basa_extrato_carbono_screen.dart';
import 'package:carbon/screens/basa/basa_fno_lines_screen.dart';
import 'package:carbon/widgets/basa/basa_fusion_header.dart';
import 'package:carbon/widgets/basa/basa_wallet_card.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaCockpitScreen extends StatelessWidget {
  const BasaCockpitScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A140E),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A140E),
        elevation: 0,
        title: Text(
          'Cockpit',
          style: GoogleFonts.rajdhani(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _mockBanner(),
            const SizedBox(height: 16),
            const BasaFusionHeader(),
            const SizedBox(height: 16),
            const BasaWalletCard(),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _AnimatedGaugeCard(
                    label: 'CARBON SCORE',
                    value: 86,
                    color: WhiteLabelConfig.primaryColor,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: _AnimatedGaugeCard(
                    label: 'GREEN SCORE',
                    value: 87,
                    color: Color(0xFF7FFF9B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const _AnimatedGaugeCard(
              label: 'FROTA ELÉTRICA',
              value: 32,
              suffix: '%',
              color: Color(0xFFE7AE55),
            ),
            const SizedBox(height: 14),
            _impactCard(),
            const SizedBox(height: 14),
            _opportunityCard(),
            const SizedBox(height: 14),
            _cardPointsEntry(context),
            const SizedBox(height: 14),
            _navCard(
              context,
              '💳',
              'Extrato de Carbono',
              'Pegada por transação, compensação fracionada',
              () => const BasaExtratoCarbonoScreen(),
            ),
            const SizedBox(height: 14),
            _navCard(
              context,
              '🌱',
              'Linhas de Crédito FNO',
              '7 linhas reais conectadas a projetos de carbono',
              () => const BasaFnoLinesScreen(),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _mockBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: Colors.amber, size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Cockpit de conceito para avaliação do BASA — dados ilustrativos.',
              style: TextStyle(color: Colors.amber, fontSize: 11.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _impactCard() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF14241A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'IMPACTO ACUMULADO',
            style: GoogleFonts.rajdhani(
              color: WhiteLabelConfig.primaryColor,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _AnimatedCountText(
                target: 1284,
                style: GoogleFonts.orbitron(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(left: 8, bottom: 8),
                child: Text(
                  'kg CO2e',
                  style: TextStyle(color: Colors.white54, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Árvores equivalentes',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                    _AnimatedCountText(
                      target: 182,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Projetos apoiados',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                    Text(
                      '6',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _opportunityCard() {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: const Color(0xFF14241A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'GREEN OPPORTUNITY',
            style: GoogleFonts.rajdhani(
              color: WhiteLabelConfig.primaryColor,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Substituição parcial por elétricos',
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
          const SizedBox(height: 6),
          Text(
            '−61 tCO2e/ano',
            style: GoogleFonts.orbitron(
              color: WhiteLabelConfig.primaryColor,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: WhiteLabelConfig.primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'BASA pode financiar · linha FNO',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: WhiteLabelConfig.primaryColor,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardPointsEntry(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const BasaCardPointsScreen())),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF14241A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'Cartão BASA → BASA Carbon Coin',
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ),
            Icon(Icons.chevron_right, color: WhiteLabelConfig.primaryColor),
          ],
        ),
      ),
    );
  }

  Widget _navCard(
    BuildContext context,
    String icon,
    String title,
    String subtitle,
    Widget Function() builder,
  ) {
    return InkWell(
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => builder())),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF14241A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: WhiteLabelConfig.primaryColor),
          ],
        ),
      ),
    );
  }
}

class _AnimatedGaugeCard extends StatefulWidget {
  final String label;
  final double value;
  final String suffix;
  final Color color;
  const _AnimatedGaugeCard({
    required this.label,
    required this.value,
    required this.color,
    this.suffix = '',
  });

  @override
  State<_AnimatedGaugeCard> createState() => _AnimatedGaugeCardState();
}

class _AnimatedGaugeCardState extends State<_AnimatedGaugeCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _animation = Tween<double>(
      begin: 0,
      end: widget.value / 100,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF14241A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Text(
            widget.label,
            style: GoogleFonts.rajdhani(
              color: Colors.white54,
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 110,
            height: 110,
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(110, 110),
                      painter: _RingPainter(
                        progress: _animation.value,
                        color: widget.color,
                      ),
                    ),
                    Text(
                      '${(_animation.value * 100).round()}${widget.suffix}',
                      style: GoogleFonts.orbitron(
                        color: widget.color,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  _RingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;

    final bgPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, bgPaint);

    final fgPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;

    const startAngle = -1.5707963267948966;
    final sweepAngle = 6.283185307179586 * progress;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      fgPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _AnimatedCountText extends StatelessWidget {
  final int target;
  final TextStyle? style;
  const _AnimatedCountText({required this.target, this.style});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<int>(
      tween: IntTween(begin: 0, end: target),
      duration: const Duration(milliseconds: 1400),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Text(value.toString(), style: style);
      },
    );
  }
}
