// lib/screens/onboarding_screen.dart
import 'package:carbon/screens/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:carbon/screens/signup/journey_selection_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  final List<Map<String, dynamic>> _pages = [
    {
      'icon': Icons.public,
      'title': 'Cada Quilômetro Seu Muda Tudo',
      'description':
          'Você já dirige todo dia. Que tal cada viagem virar uma vitória de verdade — pro planeta e pro seu bolso? Bem-vindo ao B2Y Carbon.',
      'color': Colors.cyan[300]!,
    },
    {
      'icon': Icons.camera_alt_outlined,
      'title': 'Fotografe a Placa pra Iniciar',
      'description':
          'Ao começar uma viagem, você fotografa a placa do veículo. Isso ajuda a rastrear cada corrida no veículo certo e reduz o risco de fraude.',
      'color': Colors.lightBlueAccent[400]!,
    },
    {
      'icon': Icons.speed,
      'title': 'Hodômetro Valida a Viagem',
      'description':
          'Fotografamos o hodômetro no início e no fim. É essa evidência de distância que sustenta o cálculo de CO2 e os créditos de uso gerados na plataforma. Os fatores de emissão seguem em validação técnica.',
      'color': Colors.tealAccent[400]!,
    },
    {
      'icon': Icons.flag_outlined,
      'title': 'Feche a Viagem, Sinta o Impacto',
      'description':
          'No fim, você vê na hora a distância percorrida e o CO2 da viagem — sequestrado ou emitido — com a opção de compensar sem sair da tela. Seu impacto, na palma da mão.',
      'color': Colors.cyanAccent[400]!,
    },
    {
      'icon': Icons.electric_car,
      'title': 'Elétrico Já Compensa Sozinho',
      'description':
          'Rodou de elétrico? A viagem já nasce compensada, e a diferença vira B2Y Coins direto na sua carteira — o planeta agradece, você lucra.',
      'color': Colors.greenAccent[400]!,
    },
    {
      'icon': Icons.currency_exchange,
      'title': 'B2Y Coins Viram Dinheiro no Trade',
      'description':
          'Seus B2Y Coins vão pro Trade dentro do app — negocie com outros usuários e transforme seu impacto ambiental em dinheiro de verdade.',
      'color': Colors.amberAccent[400]!,
    },
    {
      'icon': Icons.satellite_alt_outlined,
      'title': 'Vire Guardião de uma Floresta',
      'description':
          'Registre uma área que você preserva e acompanhe por satélite se ela continua de pé — não é promessa, é monitorado de verdade, todo santo dia.',
      'color': Colors.lightGreenAccent[400]!,
    },
    {
      'icon': Icons.local_shipping_outlined,
      'title': 'Sua Frota, Sob Controle Total',
      'description':
          'Até caminhão-betoneira parado com motor ligado emite CO2 — e a gente conta isso também. Gerencie frota, motoristas e emissões num só lugar.',
      'color': Colors.deepOrangeAccent[100]!,
    },
    {
      'icon': Icons.recycling_outlined,
      'title': 'Recicle e Ganhe de Verdade',
      'description':
          'Encaminhe material reciclável pra pontos parceiros e veja isso somar junto com o resto da sua jornada verde — cada gesto conta pro seu saldo.',
      'color': Colors.amberAccent[700]!,
    },
    {
      'icon': Icons.rocket_launch_outlined,
      'title': 'Você Já Faz Parte Dessa Mudança',
      'description':
          'Milhares de decisões pequenas, todo dia, mudando o jogo pro planeta. A sua é a próxima. Crie sua conta e comece agora.',
      'color': Colors.purpleAccent[200]!,
    }
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int page) {
    setState(() {
      _currentPage = page;
    });
  }

  Future<void> _markOnboardingAsSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('seenOnboarding', true);
  }

  Future<void> _navigateToRegister() async {
    await _markOnboardingAsSeen();
    if (mounted) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => const JourneySelectionScreen(),
      ));
    }
  }

  Future<void> _navigateToLogin() async {
    await _markOnboardingAsSeen();
    if (mounted) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => const AuthScreen(),
      ));
    }
  }

  void _skipToLastPage() {
    _pageController.animateToPage(
      _pages.length - 1,
      duration: 600.ms,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    const Color titleColor = Colors.white;
    final Color descriptionColor = Colors.white.withValues(alpha: 0.85);
    final Color skipButtonColor = Colors.white.withValues(alpha: 0.7);
    final bool isLastPage = _currentPage == _pages.length - 1;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0A1F2C), Color(0xFF00111A)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _pages.length,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  return OnboardingPageContent(
                    data: _pages[index],
                    titleColor: titleColor,
                    descriptionColor: descriptionColor,
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24.0, 20.0, 24.0, 40.0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedOpacity(
                    opacity: !isLastPage ? 1.0 : 0.0,
                    duration: 200.ms,
                    child: TextButton(
                      onPressed: !isLastPage ? _skipToLastPage : null,
                      child: Text('Pular',
                          style:
                              TextStyle(color: skipButtonColor, fontSize: 16)),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                        _pages.length,
                        (index) => AnimatedContainer(
                              duration: 300.ms,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 4.0),
                              height: 8.0,
                              width: _currentPage == index ? 24.0 : 8.0,
                              decoration: BoxDecoration(
                                color: _currentPage == index
                                    ? _pages[_currentPage]['color'] as Color
                                    : Colors.grey[800],
                                borderRadius: BorderRadius.circular(4.0),
                              ),
                            )),
                  ),
                  AnimatedSwitcher(
                    duration: 300.ms,
                    transitionBuilder: (child, animation) =>
                        FadeTransition(opacity: animation, child: child),
                    child: isLastPage
                        ? Column(
                            key: const ValueKey('finalActions'),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ElevatedButton(
                                onPressed: _navigateToRegister,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor:
                                      _pages[_currentPage]['color'] as Color,
                                  foregroundColor: Colors.black,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 14),
                                ),
                                child: Text(
                                  'Criar Conta',
                                  style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 16),
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextButton(
                                  onPressed: _navigateToLogin,
                                  child: const Text('Fazer Login',
                                      style: TextStyle(color: Colors.white70))),
                            ],
                          )
                        : ElevatedButton(
                            key: const ValueKey('nextButton'),
                            onPressed: () {
                              _pageController.nextPage(
                                  duration: 400.ms, curve: Curves.easeInOut);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor:
                                  _pages[_currentPage]['color'] as Color,
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 24, vertical: 14),
                            ),
                            child: Text(
                              'Próximo',
                              style: GoogleFonts.poppins(
                                  fontWeight: FontWeight.w600, fontSize: 16),
                            ),
                          ).animate().scale(delay: 100.ms),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class OnboardingPageContent extends StatelessWidget {
  final Map<String, dynamic> data;
  final Color titleColor;
  final Color descriptionColor;

  const OnboardingPageContent({
    super.key,
    required this.data,
    required this.titleColor,
    required this.descriptionColor,
  });

  @override
  Widget build(BuildContext context) {
    final Color highlightColor = data['color'] as Color;
    final IconData icon = data['icon'] as IconData;
    final String title = data['title'] as String;
    final String description = data['description'] as String;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 30.0),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: highlightColor.withValues(alpha: 0.1),
              border: Border.all(
                  color: highlightColor.withValues(alpha: 0.3), width: 2),
            ),
            child: Icon(icon, size: 60, color: highlightColor),
          )
              .animate()
              .scale(duration: 700.ms, curve: Curves.elasticOut)
              .then(delay: 100.ms)
              .shimmer(
                  duration: 1500.ms,
                  color: highlightColor.withValues(alpha: 0.4),
                  angle: 0.8),
          const SizedBox(height: 50.0),
          Text(title,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.orbitron(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: titleColor,
                      shadows: [
                        Shadow(
                            color: highlightColor.withValues(alpha: 0.5),
                            blurRadius: 10)
                      ]))
              .animate()
              .fadeIn(delay: 200.ms)
              .slideY(begin: 0.5, duration: 600.ms, curve: Curves.easeOutCubic),
          const SizedBox(height: 20.0),
          Text(description,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 17,
                    color: descriptionColor,
                    height: 1.5,
                    fontWeight: FontWeight.w400,
                  ))
              .animate()
              .fadeIn(delay: 400.ms)
              .slideY(begin: 0.5, duration: 600.ms, curve: Curves.easeOutCubic),
        ],
      ),
    );
  }
}
