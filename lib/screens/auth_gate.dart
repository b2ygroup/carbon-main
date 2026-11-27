// lib/screens/auth_gate.dart (Com Duração Ajustada)

import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/providers/wallet_provider.dart';
import 'package:carbon/screens/auth_screen.dart';
import 'package:carbon/screens/segments/segment_shell_screen.dart';
import 'package:carbon/screens/splash_screen.dart';
import 'package:carbon/screens/verify_email_screen.dart';
import 'package:carbon/services/email_verification.dart';
import 'package:carbon/services/signup_gate.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _showSplashScreen = true;

  void _onSignupGateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    signupInProgress.removeListener(_onSignupGateChanged);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    signupInProgress.addListener(_onSignupGateChanged);
    // MUDANÇA: Aumentei a duração de 3 para 6 segundos.
    // Isso dará tempo para todas as suas animações, incluindo a última, serem executadas.
    Future.delayed(const Duration(seconds: 6), () {
      if (mounted) {
        setState(() {
          _showSplashScreen = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showSplashScreen) {
      return const SplashScreen();
    }

    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          // Cadastro em andamento: a casca do app só abre depois que a pessoa
          // escolher as áreas (evita pedir a escolha duas vezes).
          if (signupInProgress.value) {
            return const Scaffold(backgroundColor: Colors.black);
          }
          final user = FirebaseAuth.instance.currentUser ?? snapshot.data!;

          // Contas novas (e-mail e senha) só entram no app depois de confirmar
          // o e-mail. Contas antigas não são afetadas.
          if (needsEmailVerification(user)) {
            return VerifyEmailScreen(onVerified: () {
              if (mounted) setState(() {});
            });
          }

          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              Provider.of<UserProvider>(context, listen: false).loadUserData(user.uid);
              Provider.of<WalletProvider>(context, listen: false).fetchWalletBalance(user.uid);
            }
          });

          // Casca com barra de navegação: mostra só os segmentos que a pessoa
          // escolheu (Veículos, Obras, Mata) mais a aba Conta.
          return const SegmentShellScreen();
        }

        return const AuthScreen();
      },
    );
  }
}
