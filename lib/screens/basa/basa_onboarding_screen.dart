// lib/screens/basa/basa_onboarding_screen.dart
import 'package:carbon/config/white_label_config.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class BasaOnboardingScreen extends StatefulWidget {
  final Widget nextScreen;
  const BasaOnboardingScreen({super.key, required this.nextScreen});

  @override
  State<BasaOnboardingScreen> createState() => _BasaOnboardingScreenState();
}

class _OnboardPage {
  final String icon;
  final String eyebrow;
  final String title;
  final String text;
  const _OnboardPage(this.icon, this.eyebrow, this.title, this.text);
}

class _BasaOnboardingScreenState extends State<BasaOnboardingScreen> {
  final PageController _pageController = PageController();
  int _page = 0;

  final List<_OnboardPage> _pages = const [
    _OnboardPage('🚜', 'FAZENDA', 'Sua área vira ativo, não passivo',
        'Em vez de destinar terra ao desmatamento, o produtor registra a área como preservada — monitorada por satélite, com histórico contínuo, gerando BASA Carbon Coin.'),
    _OnboardPage(
        '⚡',
        'MOBILIDADE',
        'Financiou elétrico pelo BASA? Isso já conta',
        'Cada km rodado sem emissão vira BASA Carbon Coin automaticamente — verificado por GPS e foto, não autodeclarado.'),
    _OnboardPage('🐃', 'PECUÁRIA', 'Manejo correto evita emissão de metano',
        'Produtor com manejo adequado de esterco reduz a emissão que aconteceria de outra forma — e isso também pode gerar BASA Carbon Coin.'),
    _OnboardPage('🛰️', 'VERIFICAÇÃO', 'Nada aqui é autodeclarado',
        'GPS, foto ao vivo e satélite confirmam cada etapa, antes de qualquer número aparecer na tela.'),
    _OnboardPage('📊', 'COCKPIT', 'Tudo isso, num painel só',
        'Score, impacto, oportunidades de crédito — em tempo real, pronto pra decisão.'),
  ];

  void _next() {
    if (_page < _pages.length - 1) {
      _pageController.nextPage(
          duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    } else {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, anim, __) =>
              FadeTransition(opacity: anim, child: widget.nextScreen),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A140E),
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: TextButton(
                  onPressed: () => Navigator.of(context).pushReplacement(
                    MaterialPageRoute(builder: (_) => widget.nextScreen),
                  ),
                  child: const Text('pular',
                      style: TextStyle(color: Colors.white54, fontSize: 13)),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final p = _pages[i];
                  return TweenAnimationBuilder<double>(
                    key: ValueKey(i),
                    tween: Tween(begin: 0.6, end: 1.0),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutBack,
                    builder: (context, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 96,
                            height: 96,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.05),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Center(
                                child: Text(p.icon,
                                    style: const TextStyle(fontSize: 42))),
                          ),
                          const SizedBox(height: 28),
                          Text(p.eyebrow,
                              style: GoogleFonts.rajdhani(
                                  color: WhiteLabelConfig.primaryColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 2)),
                          const SizedBox(height: 14),
                          Text(p.title,
                              textAlign: TextAlign.center,
                              style: GoogleFonts.rajdhani(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                  height: 1.25)),
                          const SizedBox(height: 14),
                          Text(p.text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 16,
                                  height: 1.5)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_pages.length, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: active ? 24 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color:
                        active ? WhiteLabelConfig.primaryColor : Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _next,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: WhiteLabelConfig.primaryColor,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(
                      _page == _pages.length - 1
                          ? 'Ver o Cockpit'
                          : 'Continuar',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
