// lib/screens/basa/basa_fusion_screen.dart
//
// Demo da fusão: B2Y Carbon de um lado, BASA do outro, se unindo no
// centro num flash de luz, revelando a identidade unificada. Primeira
// tela depois do splash — é o "pitch visual" da parceria em si.

import 'dart:async';
import 'package:carbon/widgets/basa/basa_logo.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaFusionScreen extends StatefulWidget {
  final Widget nextScreen;
  const BasaFusionScreen({super.key, required this.nextScreen});

  @override
  State<BasaFusionScreen> createState() => _BasaFusionScreenState();
}

class _BasaFusionScreenState extends State<BasaFusionScreen>
    with TickerProviderStateMixin {
  late final AnimationController _slideController;
  late final AnimationController _flashController;
  late final AnimationController _revealController;

  late final Animation<double> _b2ySlide;
  late final Animation<double> _basaSlide;
  late final Animation<double> _flashOpacity;
  late final Animation<double> _revealOpacity;

  @override
  void initState() {
    super.initState();

    _slideController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1100));
    _flashController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));
    _revealController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700));

    _b2ySlide = Tween<double>(begin: -1.0, end: 0.0).animate(CurvedAnimation(
        parent: _slideController, curve: Curves.easeInOutCubic));
    _basaSlide = Tween<double>(begin: 1.0, end: 0.0).animate(CurvedAnimation(
        parent: _slideController, curve: Curves.easeInOutCubic));
    _flashOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _flashController, curve: Curves.easeOut));
    _revealOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _revealController, curve: Curves.easeIn));

    _runSequence();
  }

  Future<void> _runSequence() async {
    await _slideController.forward();
    await _flashController.forward();
    await _flashController.reverse();
    await _revealController.forward();
    await Future.delayed(const Duration(milliseconds: 2200));
    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 500),
          pageBuilder: (_, anim, __) =>
              FadeTransition(opacity: anim, child: widget.nextScreen),
        ),
      );
    }
  }

  @override
  void dispose() {
    _slideController.dispose();
    _flashController.dispose();
    _revealController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    return Scaffold(
      backgroundColor: const Color(0xFF060C08),
      body: Stack(
        children: [
          Center(
            child: AnimatedBuilder(
              animation: Listenable.merge([_slideController]),
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.translate(
                      offset: Offset(_b2ySlide.value * screenWidth * 0.32, 0),
                      child: _b2yBadge(),
                    ),
                    Transform.translate(
                      offset: Offset(_basaSlide.value * screenWidth * 0.32, 0),
                      child: const BasaLogo(size: 96),
                    ),
                  ],
                );
              },
            ),
          ),

          // Flash de fusão
          AnimatedBuilder(
            animation: _flashController,
            builder: (context, child) => IgnorePointer(
              child: Opacity(
                opacity: _flashOpacity.value,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF00E12D).withValues(alpha: 0.9),
                        const Color(0xFF00E12D).withValues(alpha: 0.0),
                      ],
                      radius: 0.5,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Revelação do texto
          AnimatedBuilder(
            animation: _revealController,
            builder: (context, child) => Opacity(
              opacity: _revealOpacity.value,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(height: 140),
                    Text('BASA Amazônia Carbon',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.fraunces(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    const Text('B2Y Carbon × Banco da Amazônia',
                        style: TextStyle(
                            color: Color(0xFF00E12D),
                            fontSize: 14,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    const Text('A tecnologia encontra o território.',
                        style: TextStyle(
                            color: Colors.white54,
                            fontSize: 13,
                            fontStyle: FontStyle.italic)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _b2yBadge() {
    return Container(
      width: 96,
      height: 96,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF00BFFF), width: 2.5),
        boxShadow: [
          BoxShadow(
              color: const Color(0xFF00BFFF).withValues(alpha: 0.5),
              blurRadius: 20,
              spreadRadius: 2),
        ],
      ),
      child: Center(
        child: Text('B2Y',
            style: GoogleFonts.rajdhani(
                color: const Color(0xFF00BFFF),
                fontSize: 24,
                fontWeight: FontWeight.bold)),
      ),
    );
  }
}
