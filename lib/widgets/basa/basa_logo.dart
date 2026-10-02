// lib/widgets/basa/basa_logo.dart
//
// Logo real do BASA (assets/icon/basa_icon_1024.png), com glow pulsante opcional.

import 'package:flutter/material.dart';

class BasaLogo extends StatefulWidget {
  final double size;
  final bool glow;
  const BasaLogo({super.key, this.size = 64, this.glow = false});

  @override
  State<BasaLogo> createState() => _BasaLogoState();
}

class _BasaLogoState extends State<BasaLogo>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseController;

  @override
  void initState() {
    super.initState();
    if (widget.glow) {
      _pulseController = AnimationController(
          vsync: this, duration: const Duration(milliseconds: 1600))
        ..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulseController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = Image.asset('assets/icon/basa_icon_1024.png',
        width: widget.size, height: widget.size, fit: BoxFit.contain);

    if (!widget.glow) return image;

    return AnimatedBuilder(
      animation: _pulseController!,
      builder: (context, child) {
        final glowStrength = 18 + (_pulseController!.value * 24);
        return Container(
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF00E12D).withValues(alpha: 0.5),
                blurRadius: glowStrength,
                spreadRadius: glowStrength / 8,
              ),
            ],
          ),
          child: image,
        );
      },
    );
  }
}
