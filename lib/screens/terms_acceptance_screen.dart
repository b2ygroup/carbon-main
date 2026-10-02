// lib/screens/terms_acceptance_screen.dart
//
// Leitura obrigatória dos Termos de Uso — o botão Aceitar só libera
// depois que o usuário rola até o fim do texto. Retorna `true` pro
// Navigator.pop quando aceito, `false`/`null` se voltar sem aceitar.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class TermsAcceptanceScreen extends StatefulWidget {
  const TermsAcceptanceScreen({super.key});

  @override
  State<TermsAcceptanceScreen> createState() => _TermsAcceptanceScreenState();
}

class _TermsAcceptanceScreenState extends State<TermsAcceptanceScreen> {
  static const Color primaryColor = Color(0xFF00FFFF);
  static const Color textColor = Color(0xFFECEFF4);
  static const Color labelColor = Color(0xFF88C0D0);

  final ScrollController _scrollController = ScrollController();
  bool _reachedBottom = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final threshold = _scrollController.position.maxScrollExtent - 24;
    if (_scrollController.position.pixels >= threshold && !_reachedBottom) {
      setState(() => _reachedBottom = true);
    }
  }

  Widget _h2(String text) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(text,
            style: GoogleFonts.poppins(
                color: primaryColor,
                fontSize: 17,
                fontWeight: FontWeight.bold)),
      );

  Widget _p(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text,
            style: GoogleFonts.poppins(
                color: textColor.withValues(alpha: 0.9),
                fontSize: 14,
                height: 1.5)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF011A27),
      appBar: AppBar(
        title:
            Text('Termos de Uso', style: GoogleFonts.poppins(color: textColor)),
        backgroundColor: const Color(0xFF0A1F2C),
        iconTheme: const IconThemeData(color: textColor),
        elevation: 0,
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            color: Colors.amber.withValues(alpha: 0.1),
            child: Text(
              'Role até o final do texto para habilitar o botão de aceite.',
              textAlign: TextAlign.center,
              style:
                  GoogleFonts.poppins(color: Colors.amber[200], fontSize: 12.5),
            ),
          ),
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Termos de Uso — B2Y Carbon',
                        style: GoogleFonts.poppins(
                            color: textColor,
                            fontSize: 20,
                            fontWeight: FontWeight.bold)),
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 12),
                      child: Text('Última atualização: agosto de 2026',
                          style: GoogleFonts.poppins(
                              color: labelColor, fontSize: 12)),
                    ),
                    _h2('1. Aceitação dos Termos'),
                    _p('Ao criar uma conta ou usar o aplicativo B2Y Carbon ("Aplicativo", "Serviço"), você concorda com estes Termos de Uso e com a nossa Política de Privacidade. Se você não concorda com qualquer parte destes termos, não utilize o Aplicativo.'),
                    _h2('2. Descrição do Serviço'),
                    _p('O B2Y Carbon é uma plataforma que permite o registro de viagens para cálculo de emissão ou compensação de CO₂, gestão de frota, monitoramento de áreas de preservação florestal via satélite, e uma economia interna baseada em B2Y Coins, incluindo compra, venda entre usuários (P2P) e resgate em produtos parceiros.'),
                    _h2('3. Cadastro e Conta'),
                    _p('Você deve fornecer informações verdadeiras, completas e atualizadas ao se cadastrar. Você é responsável por manter a confidencialidade das credenciais de acesso à sua conta e por todas as atividades realizadas nela. Contas de Pessoa Física (PF) e Pessoa Jurídica (PJ) possuem funcionalidades distintas conforme descrito no Aplicativo.'),
                    _h2('4. Verificação de Viagens'),
                    _p('Para garantir a integridade dos dados de emissão e compensação de carbono, o Aplicativo exige o registro fotográfico da placa do veículo e do hodômetro no início e fim de cada viagem, processados por tecnologia de reconhecimento de texto (OCR). O envio de fotografias que não correspondam ao veículo cadastrado, ou qualquer tentativa de fraudar esse processo, pode resultar na rejeição do registro, suspensão ou encerramento da conta, sem prejuízo de outras medidas cabíveis.'),
                    _h2('5. B2Y Coins — Natureza e Limitações'),
                    _p('B2Y Coins são uma moeda virtual de uso interno do Aplicativo, sem curso legal, sem garantia de conversibilidade em moeda corrente fora dos mecanismos oferecidos pelo próprio Aplicativo (venda P2P a outro usuário), e sem qualquer relação com valores mobiliários, criptoativos regulados ou instrumentos financeiros. O saldo de B2Y Coins não constitui depósito, investimento ou promessa de rendimento. A B2Y Group se reserva o direito de ajustar mecânicas de geração, precificação e regras de uso dos B2Y Coins a qualquer momento, mediante aviso razoável dentro do Aplicativo.'),
                    _h2('6. Compras e Pagamentos'),
                    _p('A compra de B2Y Coins via PIX é processada manualmente: a confirmação do recebimento do pagamento e o crédito do saldo correspondente ocorrem após verificação pela equipe B2Y Carbon, podendo levar até algumas horas úteis. Compras corporativas em volume seguem o mesmo princípio de confirmação manual, com condições de desconto vigentes no momento da solicitação. Solicitações de reembolso devem ser encaminhadas para b2ylion@gmail.com e serão analisadas caso a caso, considerando a natureza não reembolsável de moeda virtual já creditada e eventualmente já utilizada.'),
                    _h2('7. Transações entre Usuários (P2P)'),
                    _p('O Aplicativo permite que usuários publiquem ordens de venda de B2Y Coins para outros usuários, com preço livremente definido pelo vendedor. A B2Y Group atua apenas como intermediária técnica dessas transações e não garante a qualidade, legitimidade ou conveniência de qualquer negociação P2P, embora se reserve o direito de cancelar ordens e ajustar saldos em caso de erro comprovado ou suspeita de fraude, mediante registro interno de auditoria.'),
                    _h2('8. Conduta do Usuário'),
                    _p('Você concorda em não: (a) fornecer informações falsas sobre veículos, viagens ou identidade; (b) tentar manipular o cálculo de emissão/compensação de CO₂; (c) utilizar o Aplicativo para fins ilícitos; (d) tentar obter acesso não autorizado a contas de administrador ou a dados de outros usuários; (e) realizar engenharia reversa do Aplicativo com intenção de extrair credenciais ou burlar mecanismos de segurança.'),
                    _h2('9. Propriedade Intelectual'),
                    _p('Todo o conteúdo, marca, design e código do Aplicativo são de propriedade da B2Y Group, exceto quando indicado o contrário. É vedada a reprodução, distribuição ou modificação sem autorização prévia por escrito.'),
                    _h2('10. Limitação de Responsabilidade'),
                    _p('O Aplicativo é fornecido "como está". Os cálculos de emissão e compensação de CO₂ são estimativas baseadas em fatores de conversão públicos e podem não refletir com exatidão absoluta o impacto ambiental real. A B2Y Group não se responsabiliza por decisões tomadas com base exclusivamente nesses dados, nem por indisponibilidades temporárias do Serviço, falhas de conectividade, ou imprecisões de leitura por reconhecimento de texto (OCR).'),
                    _h2('11. Suspensão e Encerramento'),
                    _p('A B2Y Group pode suspender ou encerrar contas que violem estes Termos, mediante notificação quando possível. Você pode encerrar sua conta a qualquer momento entrando em contato pelos canais informados neste documento.'),
                    _h2('12. Alterações a Estes Termos'),
                    _p('Estes Termos podem ser atualizados periodicamente. Alterações significativas serão comunicadas dentro do Aplicativo. O uso continuado após uma atualização constitui aceitação dos novos termos.'),
                    _h2('13. Legislação Aplicável'),
                    _p('Estes Termos são regidos pelas leis da República Federativa do Brasil. Fica eleito o foro do domicílio do usuário para dirimir eventuais controvérsias, salvo disposição legal em contrário.'),
                    _h2('14. Contato'),
                    _p('Dúvidas sobre estes Termos podem ser enviadas para b2ylion@gmail.com ou pelo WhatsApp +55 11 98232-3459.'),
                    const SizedBox(height: 20),
                    Center(
                      child: Text('— Fim do documento —',
                          style: GoogleFonts.poppins(
                              color: labelColor,
                              fontSize: 12,
                              fontStyle: FontStyle.italic)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFF0A1F2C),
              border: Border(top: BorderSide(color: Color(0xFF00415A))),
            ),
            child: SafeArea(
              top: false,
              child: ElevatedButton.icon(
                icon: Icon(_reachedBottom
                    ? Icons.check_circle_outline
                    : Icons.arrow_downward),
                label: Text(_reachedBottom
                    ? 'Li e Aceito os Termos de Uso'
                    : 'Role até o final para continuar'),
                onPressed: _reachedBottom
                    ? () => Navigator.of(context).pop(true)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: Colors.black87,
                  disabledBackgroundColor: Colors.grey[800],
                  minimumSize: const Size(double.infinity, 52),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  textStyle: GoogleFonts.poppins(
                      fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
