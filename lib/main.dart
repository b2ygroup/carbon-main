// lib/main.dart

import 'package:carbon/firebase_options.dart';
import 'package:carbon/providers/trip_provider.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/providers/wallet_provider.dart';
import 'package:carbon/screens/auth_gate.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => UserProvider()),
        ChangeNotifierProvider(create: (_) => WalletProvider()),
        ChangeNotifierProvider(create: (_) => TripProvider()),
      ],
      child: MaterialApp(
        title: 'B2Y Carbon',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          primaryColor: const Color(0xFF00BFFF),
          scaffoldBackgroundColor: const Color(0xFF1A1A2E),
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFF00BFFF),
            secondary: Color(0xFF00FFFF),
            surface: Color(0xFF1E1E3F),
            error: Colors.redAccent,
          ),
          snackBarTheme:
              const SnackBarThemeData(behavior: SnackBarBehavior.floating),
          textTheme: ThemeData.dark().textTheme.apply(
                fontFamily: 'Poppins',
              ),
        ),
        builder: (context, child) {
          // Limita o tamanho da fonte do sistema para o layout não estourar
          // quando a pessoa usa letra muito grande, sem tirar a acessibilidade.
          final mq = MediaQuery.of(context);
          // No iPhone o teclado não tem botão de fechar: tocar fora de um
          // campo de texto fecha o teclado em todas as telas.
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: MediaQuery(
              data: mq.copyWith(
                textScaler: mq.textScaler
                    .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.25),
              ),
              child: child ?? const SizedBox.shrink(),
            ),
          );
        },
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('pt', 'BR')],
        locale: const Locale('pt', 'BR'),
        home: const AuthGate(),
      ),
    );
  }
}
