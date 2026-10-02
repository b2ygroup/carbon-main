// lib/widgets/ad_banner_placeholder.dart
//
// Lê os anúncios ativos do Firestore (criados pelo admin), com suporte a
// cor de fundo, cor de texto e imagem de fundo customizadas. Quando há
// imagem, aplica uma camada escura gradiente por cima (mesma prática de
// bancos de imagem tipo hero banner) pra garantir legibilidade do texto.
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class _AdContent {
  final String title;
  final String subtitle;
  final String badge;
  final IconData icon;
  final Color backgroundColor;
  final Color textColor;
  final String? backgroundImageUrl;

  const _AdContent({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.icon,
    required this.backgroundColor,
    this.textColor = Colors.white,
    this.backgroundImageUrl,
  });
}

Color _hexToColor(String? hex, {Color fallback = const Color(0xFF0F6E56)}) {
  if (hex == null || hex.isEmpty) return fallback;
  final cleaned = hex.replaceFirst('#', '');
  final value = int.tryParse(cleaned, radix: 16);
  if (value == null) return fallback;
  return Color(0xFF000000 | value);
}

Color _darken(Color color, [double amount = 0.25]) {
  final hsl = HSLColor.fromColor(color);
  final darkened = hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0));
  return darkened.toColor();
}

const List<_AdContent> _defaultAds = [
  _AdContent(
    title: 'Compense seu CO₂ e ganhe recompensas',
    subtitle: 'B2Y Carbon',
    badge: 'OFICIAL',
    icon: Icons.eco_outlined,
    backgroundColor: Color(0xFF0F6E56),
  ),
  _AdContent(
    title: 'Postos parceiros com até 15% de desconto',
    subtitle: 'Rede de Parceiros',
    badge: 'OFERTA',
    icon: Icons.local_gas_station_outlined,
    backgroundColor: Color(0xFF0C447C),
  ),
  _AdContent(
    title: 'Seguro automotivo verde — condições exclusivas',
    subtitle: 'Parceiro B2Y',
    badge: 'PARCEIRO',
    icon: Icons.shield_outlined,
    backgroundColor: Color(0xFF534AB7),
  ),
  _AdContent(
    title: 'Viaje verde e seja recompensado em cada trajeto',
    subtitle: 'B2Y Carbon',
    badge: 'NOVIDADE',
    icon: Icons.card_travel_outlined,
    backgroundColor: Color(0xFF993C1D),
  ),
];

class AdBannerPlaceholder extends StatefulWidget {
  final double height;
  const AdBannerPlaceholder({super.key, this.height = 190.0});

  @override
  State<AdBannerPlaceholder> createState() => _AdBannerPlaceholderState();
}

class _AdBannerPlaceholderState extends State<AdBannerPlaceholder>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  Timer? _timer;
  late final AnimationController _pulseController;
  StreamSubscription<QuerySnapshot>? _adsSubscription;
  List<_AdContent> _ads = _defaultAds;

  @override
  void initState() {
    super.initState();
    _startTimer();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _adsSubscription = FirebaseFirestore.instance
        .collection('ads')
        .where('isActive', isEqualTo: true)
        .orderBy('order')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      if (snapshot.docs.isEmpty) {
        setState(() {
          _ads = _defaultAds;
          _currentIndex = 0;
        });
        return;
      }
      final loaded = <_AdContent>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final imageUrl = (data['backgroundImageUrl'] as String?)?.trim();
        loaded.add(_AdContent(
          title: data['title'] ?? '',
          subtitle: data['subtitle'] ?? '',
          badge: data['badge'] ?? 'OFERTA',
          icon: Icons.campaign_outlined,
          backgroundColor: _hexToColor(data['backgroundColorHex'] as String?),
          textColor: (data['textColorHex'] as String?) == '#000000'
              ? Colors.black
              : Colors.white,
          backgroundImageUrl:
              (imageUrl != null && imageUrl.isNotEmpty) ? imageUrl : null,
        ));
      }
      setState(() {
        _ads = loaded;
        _currentIndex = 0;
      });
    }, onError: (_) {
      // Falha ao ler do Firestore: mantém a lista padrão, não trava o app.
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulseController.dispose();
    _adsSubscription?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (mounted) {
        setState(() => _currentIndex = (_currentIndex + 1) % _ads.length);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ads.isEmpty) return const SizedBox.shrink();
    final safeIndex = _currentIndex % _ads.length;
    final ad = _ads[safeIndex];
    final hasImage = ad.backgroundImageUrl != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: widget.height,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale:
                      Tween<double>(begin: 0.97, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              child: Container(
                key: ValueKey<String>('${ad.title}_$safeIndex'),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (hasImage)
                      Image.network(
                        ad.backgroundImageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                ad.backgroundColor,
                                _darken(ad.backgroundColor)
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              ad.backgroundColor,
                              _darken(ad.backgroundColor)
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                      ),
                    if (hasImage)
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              ad.backgroundColor.withValues(alpha: 0.35),
                              ad.backgroundColor.withValues(alpha: 0.85),
                            ],
                          ),
                        ),
                      ),
                    if (!hasImage)
                      Positioned(
                        right: -20,
                        bottom: -20,
                        child: Icon(ad.icon,
                            size: 130,
                            color: Colors.white.withValues(alpha: 0.08)),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: ad.textColor.withValues(alpha: 0.22),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  ad.badge,
                                  style: GoogleFonts.rajdhani(
                                    color: ad.textColor,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'PUBLICIDADE',
                                style: GoogleFonts.rajdhani(
                                  color: ad.textColor.withValues(alpha: 0.55),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ScaleTransition(
                            scale: Tween<double>(begin: 1.0, end: 1.12).animate(
                                CurvedAnimation(
                                    parent: _pulseController,
                                    curve: Curves.easeInOut)),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: ad.textColor.withValues(alpha: 0.18),
                                shape: BoxShape.circle,
                              ),
                              child:
                                  Icon(ad.icon, color: ad.textColor, size: 22),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            ad.title,
                            style: GoogleFonts.poppins(
                              color: ad.textColor,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              height: 1.2,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            ad.subtitle,
                            style: GoogleFonts.poppins(
                              color: ad.textColor.withValues(alpha: 0.85),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(_ads.length, (index) {
            final isActive = index == safeIndex;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: isActive ? 20 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: isActive ? Colors.white70 : Colors.grey[700],
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    );
  }
}
