// lib/screens/privacy_data_sheet.dart
//
// "Seus dados e a LGPD": resumo, em linguagem simples, do que o app coleta do
// motorista, para quê, quem vê, por quanto tempo fica e como pedir eliminação.
// O texto espelha a Política de Privacidade (seção "Motoristas de frotas") e só
// descreve o que o app realmente faz.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

const String kPrivacyPolicyUrl = 'https://appcarbon.com.br/privacidade/';

Future<void> showDriverPrivacySheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14181F),
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, controller) => _PrivacyBody(controller: controller),
    ),
  );
}

class _PrivacyBody extends StatelessWidget {
  final ScrollController controller;
  const _PrivacyBody({required this.controller});

  Widget _item(IconData icon, String title, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.cyanAccent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(text,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 13.5, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Center(
          child: Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.white24, borderRadius: BorderRadius.circular(2)),
          ),
        ),
        const SizedBox(height: 16),
        Text('Seus dados e a LGPD',
            style: GoogleFonts.orbitron(
                color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text(
          'A LGPD (Lei nº 13.709/2018) é a lei brasileira que protege os dados pessoais. '
          'Nome, celular, fotos e localização são dados pessoais. Veja como o app trata cada um.',
          style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.4),
        ),
        const SizedBox(height: 18),
        _item(Icons.badge_outlined, 'Para que usamos',
            'Nome e celular identificam quem dirigiu. As fotos da placa e do hodômetro comprovam a viagem. '
            'O GPS calcula a distância e a rota, só durante a viagem.'),
        _item(Icons.visibility_outlined, 'Quem pode ver',
            'Você vê os seus dados. Se você dirige para uma empresa, o gestor dela vê as viagens e os veículos '
            'da própria empresa. A viagem é gravada pelo servidor e não pode ser alterada pelo app.'),
        _item(Icons.schedule, 'Por quanto tempo',
            'Enquanto seu vínculo e sua conta estiverem ativos e pelo prazo exigido por lei. '
            'O prazo de fotos e rotas pode ser combinado com a empresa e informado a você.'),
        _item(Icons.lock_outline, 'Como protegemos',
            'Login com e-mail e senha (Face ID ou digital, se você ativar), regras de acesso por conta e por '
            'empresa e fotos guardadas em pasta própria de cada motorista.'),
        _item(Icons.my_location, 'Localização',
            'Só é coletada durante o registro da viagem. Você pode retirar a permissão nas configurações do aparelho.'),
        _item(Icons.gavel, 'Seus direitos',
            'Acesso, correção, eliminação e informação sobre compartilhamento: peça ao encarregado, '
            'leonardo.alves@appcarbon.com.br, com resposta em até 15 dias.'),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent[400],
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Ler a política completa'),
            onPressed: () => launchUrl(Uri.parse(kPrivacyPolicyUrl),
                mode: LaunchMode.externalApplication),
          ),
        ),
      ],
    );
  }
}
