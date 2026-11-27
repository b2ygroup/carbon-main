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
                      child: Text('Versão de 16 de outubro de 2026',
                          style: GoogleFonts.poppins(
                              color: labelColor, fontSize: 12)),
                    ),
                    _h2('1. Aceitação dos Termos'),
                    _p('Ao criar uma conta ou usar o aplicativo e a versão web do B2Y Carbon ("Aplicativo", "Serviço"), você concorda com estes Termos de Uso e com a nossa Política de Privacidade. Se você não concorda com qualquer parte, não utilize o Aplicativo.'),
                    _h2('2. Quem somos e o que não somos'),
                    _p('O Serviço é operado por Leonardo Almeida Alves (nome fantasia Lion Solution), Empresário Individual, CNPJ 11.106.778/0001-04, com sede em São Paulo/SP, que opera o B2Y Carbon. Neste documento, "B2Y Carbon" ou "nós" se refere a essa operadora.'),
                    _p('O B2Y Carbon é uma plataforma de tecnologia para medir, organizar e acompanhar emissões e compensações de carbono. Ele não é certificadora, auditora, organismo de verificação, corretora, instituição financeira nem instituição de pagamento, e não emite parecer de verificação nem certificado de crédito de carbono.'),
                    _h2('3. Descrição do Serviço'),
                    _p('O Aplicativo permite o registro de viagens para cálculo de emissão ou compensação de CO₂, gestão de frota, inventário de emissões de empresas e obras, monitoramento de áreas de preservação por satélite, e uma economia interna baseada em B2Y Coins, incluindo compra, venda entre usuários (P2P) e uso em produtos e serviços parceiros.'),
                    _h2('4. Cadastro e Conta'),
                    _p('Você deve fornecer informações verdadeiras, completas e atualizadas. Você é responsável por manter a confidencialidade das credenciais de acesso e por todas as atividades realizadas na conta, inclusive quando ativar o acesso por biometria do aparelho. Contas de Pessoa Física (PF) e Pessoa Jurídica (PJ) têm funcionalidades distintas conforme descrito no Aplicativo.'),
                    _h2('5. Verificação de Viagens'),
                    _p('Para dar integridade aos dados de emissão, o Aplicativo exige o registro fotográfico da placa e do hodômetro no início e no fim de cada viagem, lidos por reconhecimento de texto (OCR). Fotografias que não correspondam ao veículo cadastrado, ou qualquer tentativa de fraude, podem resultar na rejeição do registro, na suspensão ou no encerramento da conta, sem prejuízo de outras medidas cabíveis.'),
                    _h2('6. Inventário, dossiê e créditos de carbono'),
                    _p('Os cálculos do Aplicativo são estimativas baseadas em fatores de emissão que podem estar em validação técnica. O dossiê gerado pela plataforma reúne dados e evidências declarados por você e não é parecer de verificação nem certificado. Qualquer verificação ou certificação é feita por organismo independente escolhido pela empresa.'),
                    _p('Quando o Aplicativo oferecer crédito de carbono certificado, ele será de projeto de fornecedor terceiro, vendido sob cotação e contrato específicos, e aposentado em registro externo. O B2Y Carbon atua como intermediador tecnológico e comercial, não como originador do crédito, e não garante preço, disponibilidade nem aceitação do crédito por terceiros, clientes, auditores ou autoridades.'),
                    _p('Alegações públicas sobre compensação ou neutralidade de carbono feitas por você a partir dos dados do Aplicativo são de sua responsabilidade e devem observar a legislação consumerista e as normas de publicidade aplicáveis.'),
                    _h2('7. B2Y Coins: natureza e limitações'),
                    _p('B2Y Coins são créditos de uso interno do Aplicativo, destinados a pagar serviços e produtos da plataforma e a registrar compensações nela. Não são moeda de curso legal, moeda eletrônica, valor mobiliário, investimento, depósito nem ativo virtual regulado, e não há promessa de rendimento, valorização ou recompra.'),
                    _p('O B2Y Carbon não oferece saque de B2Y Coins em reais. A venda a outro usuário (P2P) é um recurso entre os próprios usuários, descrito na cláusula 9.'),
                    _p('Podemos ajustar regras de geração, precificação e uso das B2Y Coins, ou suspender funções, mediante aviso no Aplicativo, inclusive para cumprir exigências legais ou regulatórias.'),
                    _h2('8. Compras e Pagamentos'),
                    _p('A compra de B2Y Coins via PIX é confirmada manualmente após a verificação do pagamento pela nossa equipe, o que pode levar algumas horas úteis. Compras corporativas em volume seguem o mesmo princípio, com as condições vigentes na solicitação.'),
                    _p('Pedidos de reembolso devem ser enviados para leonardo.alves@appcarbon.com.br e serão analisados caso a caso, considerando seus direitos legais e o fato de que o saldo já creditado ou utilizado pode não ser reembolsável. O prazo de arrependimento previsto no Código de Defesa do Consumidor é respeitado nas compras realizadas fora do estabelecimento comercial.'),
                    _h2('9. Transações entre Usuários (P2P)'),
                    _p('O Aplicativo permite que usuários publiquem ordens de venda de B2Y Coins a outros usuários, com preço definido pelo vendedor. O B2Y Carbon atua apenas como intermediador técnico, não custodia valores em nome dos usuários além do registro interno de saldos, e não garante a legitimidade nem a conveniência de qualquer negociação.'),
                    _p('Podemos cancelar ordens e ajustar saldos em caso de erro comprovado ou suspeita de fraude, com registro de auditoria, e podemos suspender ou limitar esse recurso a qualquer momento por exigência legal ou regulatória.'),
                    _h2('10. Conduta do Usuário'),
                    _p('Você concorda em não: (a) fornecer informações falsas sobre veículos, viagens, documentos ou identidade; (b) tentar manipular o cálculo de emissão ou compensação; (c) usar o Aplicativo para fins ilícitos ou lavagem de dinheiro; (d) tentar acessar contas de administrador ou dados de outros usuários; (e) fazer engenharia reversa com intenção de extrair credenciais ou burlar mecanismos de segurança.'),
                    _h2('11. Propriedade Intelectual'),
                    _p('Conteúdo, marca, design e código do Aplicativo pertencem à operadora, salvo indicação em contrário. É vedada a reprodução, distribuição ou modificação sem autorização prévia por escrito.'),
                    _h2('12. Limitação de Responsabilidade'),
                    _p('O Aplicativo é fornecido "como está". Os cálculos são estimativas e podem não refletir com exatidão o impacto ambiental real. Não nos responsabilizamos por decisões tomadas exclusivamente com base nesses dados, por indisponibilidades temporárias, falhas de conectividade ou imprecisões de leitura por OCR, nos limites permitidos em lei. Nada nestes Termos exclui direitos que a lei garante ao consumidor.'),
                    _h2('13. Privacidade e dados pessoais'),
                    _p('O tratamento de dados pessoais segue a Política de Privacidade, disponível no site e no Aplicativo.'),
                    _h2('14. Suspensão e Encerramento'),
                    _p('Podemos suspender ou encerrar contas que violem estes Termos, mediante notificação quando possível. Você pode encerrar sua conta a qualquer momento pelos canais de contato abaixo.'),
                    _h2('15. Alterações a Estes Termos'),
                    _p('Estes Termos podem ser atualizados. Mudanças significativas serão comunicadas no Aplicativo. O uso continuado após a atualização indica aceitação da nova versão.'),
                    _h2('16. Legislação Aplicável e Foro'),
                    _p('Estes Termos são regidos pelas leis da República Federativa do Brasil. Fica eleito o foro do domicílio do usuário para dirimir controvérsias, salvo disposição legal em contrário.'),
                    _h2('17. Contato'),
                    _p('Dúvidas sobre estes Termos: leonardo.alves@appcarbon.com.br ou WhatsApp +55 11 98232-3459.'),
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
