// lib/screens/basa/basa_splash_screen.dart
import 'dart:math' as math;
import 'package:carbon/widgets/basa/basa_logo.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaSplashScreen extends StatefulWidget {
  final Widget nextScreen;
  const BasaSplashScreen({super.key, required this.nextScreen});

  @override
  State<BasaSplashScreen> createState() => _BasaSplashScreenState();
}

class _BasaSplashScreenState extends State<BasaSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final AnimationController _spinController;
  late final AnimationController _loadController;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700))
      ..forward();
    _spinController =
        AnimationController(vsync: this, duration: const Duration(seconds: 18))
          ..repeat();
    _loadController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 2800))
      ..forward();

    Future.delayed(const Duration(milliseconds: 3100), () {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          PageRouteBuilder(
            transitionDuration: const Duration(milliseconds: 500),
            pageBuilder: (_, anim, __) =>
                FadeTransition(opacity: anim, child: widget.nextScreen),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _spinController.dispose();
    _loadController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A140E),
      body: Center(
        child: FadeTransition(
          opacity: _fadeController,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _spinController,
                builder: (context, child) {
                  return SizedBox(
                    width: 220,
                    height: 220,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(220, 220),
                          painter: _DashedRingPainter(
                              rotation: _spinController.value * 2 * math.pi,
                              color: const Color(0xFF00E12D)),
                        ),
                        const BasaLogo(size: 120, glow: true),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 28),
              Text('Amazônia Carbon',
                  style: GoogleFonts.rajdhani(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              const Text('Sonhar. Impactar.',
                  style: TextStyle(
                      color: Colors.white54,
                      fontSize: 14,
                      fontStyle: FontStyle.italic)),
              const SizedBox(height: 36),
              SizedBox(
                width: 240,
                height: 3,
                child: AnimatedBuilder(
                  animation: _loadController,
                  builder: (context, child) {
                    return Stack(
                      children: [
                        Container(
                            decoration: BoxDecoration(
                                color: Colors.white12,
                                borderRadius: BorderRadius.circular(3))),
                        FractionallySizedBox(
                          widthFactor: _loadController.value,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF00E12D),
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: [
                                BoxShadow(
                                    color: const Color(0xFF00E12D)
                                        .withValues(alpha: 0.7),
                                    blurRadius: 10),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 40),
              const Text('Powered by B2Y Carbon',
                  style: TextStyle(color: Colors.white38, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  final double rotation;
  final Color color;
  _DashedRingPainter({required this.rotation, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    const dashCount = 36;
    for (int i = 0; i < dashCount; i++) {
      final angle = rotation + (i * 2 * math.pi / dashCount);
      if (i.isEven) {
        const gapAngle = 2 * math.pi / dashCount * 0.5;
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          angle,
          gapAngle,
          false,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRingPainter oldDelegate) =>
      oldDelegate.rotation != rotation;
}
