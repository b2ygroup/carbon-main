// lib/screens/bank/bank_ecosystem.dart
//
// Blocos da home do Banco que mostram o ecossistema B2Y inteiro:
//  - BankFlowStrip: o caminho "compra > pegada > PIX > certificado", animado em loop.
//  - BankEcosystemSection: as jornadas (veículos, obras, mata, voos, reciclagem,
//    indústria) como cartões que alimentam o mesmo extrato; tocar abre a jornada.
//
// Tudo ilustrativo, como o resto da jornada Banco: nada é lido de banco nenhum.
// Sem Random no build, então nada pisca nem recomeça sozinho.

import 'package:carbon/services/segment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import 'bank_data.dart';

TextStyle _bt(double size,
    {FontWeight w = FontWeight.w600, Color c = Colors.white, double? h}) {
  return GoogleFonts.poppins(fontSize: size, fontWeight: w, color: c, height: h);
}

// ---------------------------------------------------------------------------
// Fluxo animado
// ---------------------------------------------------------------------------

class _FlowStep {
  final IconData icon;
  final String label;
  final String text;
  final Color color;
  const _FlowStep(this.icon, this.label, this.text, this.color);
}

const List<_FlowStep> _kFlowSteps = <_FlowStep>[
  _FlowStep(Icons.credit_card_rounded, 'Compra',
      'Cada compra do cartão chega ao extrato com a categoria (MCC).', kBankCyan),
  _FlowStep(Icons.eco_rounded, 'Pegada',
      'A pegada é calculada na hora e comparada com a meta do cliente.', kBankMint),
  _FlowStep(Icons.qr_code_2_rounded, 'PIX',
      'No fluxo do banco parceiro, a compensação liquida via PIX.', kBankAmber),
  _FlowStep(Icons.verified_rounded, 'Certificado',
      'O certificado sai verificável, pronto para o cliente compartilhar.', kBankMint),
];

class BankFlowStrip extends StatefulWidget {
  const BankFlowStrip({super.key});

  @override
  State<BankFlowStrip> createState() => _BankFlowStripState();
}

class _BankFlowStripState extends State<BankFlowStrip>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 9600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _kFlowSteps.length;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final p = _c.value * n; // 0..n
        final active = p.floor().clamp(0, n - 1).toInt();
        final step = _kFlowSteps[active];
        final children = <Widget>[];
        for (int i = 0; i < n; i++) {
          children.add(_node(_kFlowSteps[i], i == active, i <= active));
          if (i < n - 1) {
            final fill = (p - i - 0.35).clamp(0.0, 1.0).toDouble();
            children.add(Expanded(child: _connector(fill, _kFlowSteps[i].color)));
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                          begin: const Offset(0, 0.25), end: Offset.zero)
                      .animate(anim),
                  child: child,
                ),
              ),
              child: SizedBox(
                key: ValueKey<int>(active),
                width: double.infinity,
                child: Text(step.text,
                    style: _bt(12.5, w: FontWeight.w400, c: Colors.white70, h: 1.45)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _node(_FlowStep s, bool current, bool reached) {
    final color = reached ? s.color : Colors.white24;
    return SizedBox(
      width: 64,
      child: Column(
        children: [
          AnimatedScale(
            scale: current ? 1.12 : 1.0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutBack,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: reached ? 0.18 : 0.06),
                border: Border.all(color: color.withValues(alpha: reached ? 0.9 : 0.3)),
                boxShadow: current
                    ? <BoxShadow>[
                        BoxShadow(
                            color: s.color.withValues(alpha: 0.55),
                            blurRadius: 18,
                            spreadRadius: 1),
                      ]
                    : const <BoxShadow>[],
              ),
              child: Icon(s.icon, size: 21, color: color),
            ),
          ),
          const SizedBox(height: 6),
          Text(s.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: _bt(10.5,
                  w: current ? FontWeight.w700 : FontWeight.w500,
                  c: reached ? Colors.white : Colors.white38)),
        ],
      ),
    );
  }

  Widget _connector(double fill, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 21),
      child: Container(
        height: 3,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(2),
        ),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: fill,
          child: Container(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Jornadas do ecossistema
// ---------------------------------------------------------------------------

class _Pitch {
  final String tag;
  final String text;
  const _Pitch(this.tag, this.text);
}

/// Como cada frente alimenta o extrato do banco.
const Map<String, _Pitch> _kPitch = <String, _Pitch>{
  'vehicle': _Pitch('GPS',
      'Viagens e frota viram a categoria Transporte do extrato, medidas por GPS.'),
  'construction': _Pitch('Nota fiscal',
      'Os materiais da obra entram pela nota fiscal e somam na pegada.'),
  'forest': _Pitch('Satélite',
      'Mata preservada, monitorada por satélite, gera crédito para compensar.'),
  'flight': _Pitch('Cartão de embarque',
      'O voo vira emissão medida e compensável em um toque.'),
  'recycling': _Pitch('Comprovante',
      'MTR, CDF ou nota comprovam a destinação e abatem a pegada.'),
  'finance': _Pitch('Dossiê de crédito',
      'Provas, laudos e satélite organizados para o analista liberar crédito verde.'),
  'project': _Pitch('Pasta do projeto',
      'Projeto de crédito de carbono organizado, com documentos e etapas controlados até o registro.'),
  'inventory': _Pitch('Indústria',
      'Indústria e empresas: emissões por escopo, relatório e compensação.'),
};

class BankEcosystemSection extends StatelessWidget {
  /// Jornadas que a pessoa ativou no app (chaves do SegmentCatalog).
  final List<String> activeSegments;

  /// Abre a jornada (troca a aba na casca do app). Nulo quando a tela roda sozinha.
  final ValueChanged<String>? onOpenSegment;

  /// Avisa a pessoa (snackbar) quando a jornada ainda não está ativa.
  final ValueChanged<String> onMessage;

  const BankEcosystemSection({
    super.key,
    required this.activeSegments,
    required this.onOpenSegment,
    required this.onMessage,
  });

  List<SegmentInfo> get _infos => SegmentCatalog.all
      .where((s) => s.key != 'bank' && _kPitch.containsKey(s.key))
      .toList();

  @override
  Widget build(BuildContext context) {
    final infos = _infos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 4),
          child: Text('Todas as frentes, um só extrato',
              style: _bt(16, w: FontWeight.w700)),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, right: 4, bottom: 12),
          child: Text(
            'O que cada jornada do B2Y Carbon soma na pegada do cliente do banco.',
            style: _bt(12.5, w: FontWeight.w400, c: Colors.white60, h: 1.4),
          ),
        ),
        SizedBox(
          height: 206,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            itemCount: infos.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final info = infos[i];
              final active = activeSegments.contains(info.key);
              return _JourneyCard(
                info: info,
                pitch: _kPitch[info.key]!,
                active: active,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (active && onOpenSegment != null) {
                    onOpenSegment!(info.key);
                  } else {
                    onMessage(
                        'Ative "${info.title}" em Conta > Meus segmentos para abrir essa jornada.');
                  }
                },
              )
                  .animate(delay: (90 * i).ms)
                  .fadeIn(duration: 420.ms)
                  .slideX(begin: 0.12, end: 0, duration: 460.ms, curve: Curves.easeOutCubic);
            },
          ),
        ),
        const SizedBox(height: 14),
        _flowCard(),
      ],
    );
  }

  Widget _flowCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: kBankSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Do cartão ao certificado', style: _bt(14.5, w: FontWeight.w700)),
          const SizedBox(height: 14),
          const BankFlowStrip(),
          const SizedBox(height: 12),
          Text('Demonstração com valores ilustrativos.',
              style: _bt(11, w: FontWeight.w400, c: Colors.white38)),
        ],
      ),
    );
  }
}

class _JourneyCard extends StatelessWidget {
  final SegmentInfo info;
  final _Pitch pitch;
  final bool active;
  final VoidCallback onTap;

  const _JourneyCard({
    required this.info,
    required this.pitch,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = info.color;
    return SizedBox(
      width: 224,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  color.withValues(alpha: active ? 0.20 : 0.10),
                  kBankSurface,
                ],
              ),
              border: Border.all(
                  color: color.withValues(alpha: active ? 0.55 : 0.22)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.18),
                      ),
                      child: Icon(info.selectedIcon, color: color, size: 22),
                    )
                        .animate(
                            onPlay: (c) => c.repeat(reverse: true),
                            autoPlay: active)
                        .scaleXY(
                            begin: 1.0,
                            end: 1.08,
                            duration: 1400.ms,
                            curve: Curves.easeInOut),
                    const Spacer(),
                    _statusChip(color),
                  ],
                ),
                const SizedBox(height: 12),
                Text(info.navLabel, style: _bt(15, w: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(pitch.tag, style: _bt(11.5, w: FontWeight.w500, c: color)),
                const SizedBox(height: 8),
                Expanded(
                  child: Text(
                    pitch.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: _bt(12, w: FontWeight.w400, c: Colors.white70, h: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusChip(Color color) {
    final label = active ? 'Abrir' : 'Ativar';
    final c = active ? color : Colors.white54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: _bt(11, w: FontWeight.w600, c: c)),
          const SizedBox(width: 3),
          Icon(
              active ? Icons.arrow_forward_rounded : Icons.add_rounded,
              size: 13,
              color: c),
        ],
      ),
    );
  }
}
