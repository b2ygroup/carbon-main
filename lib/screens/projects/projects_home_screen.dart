// lib/screens/projects/projects_home_screen.dart
//
// Jornada "Projetos de carbono": a lista dos projetos da conta e a porta para criar um novo.
// Estruturar, pedir documentos, controlar cada etapa e entregar a pasta ao validador, ao
// registro ou ao comprador. A B2Y organiza e confere a pasta; não valida nem emite créditos.

import 'dart:math' as math;

import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/projects/project_create_screen.dart';
import 'package:carbon/screens/projects/project_detail_screen.dart';
import 'package:carbon/screens/projects/project_service.dart';
import 'package:carbon/screens/projects/project_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

class ProjectsHomeScreen extends StatelessWidget {
  final List<String> activeSegments;
  final ValueChanged<String>? onOpenSegment;

  const ProjectsHomeScreen({
    super.key,
    this.activeSegments = const <String>[],
    this.onOpenSegment,
  });

  void _create(BuildContext context) {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ProjectCreateScreen(
        activeSegments: activeSegments,
        onOpenSegment: onOpenSegment,
      ),
    ));
  }

  void _open(BuildContext context, PrjProject p) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ProjectDetailScreen(
        projectId: p.id,
        activeSegments: activeSegments,
        onOpenSegment: onOpenSegment,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPrjBg,
      body: SafeArea(
        bottom: false,
        child: StreamBuilder<List<PrjProject>>(
          stream: PrjService.watchMine(),
          builder: (context, snap) {
            final loading = snap.connectionState == ConnectionState.waiting && !snap.hasData;
            final list = snap.data ?? const <PrjProject>[];
            final children = <Widget>[
              _header(context),
              const _AdminPlans(),
              if (snap.hasError)
                PrjCard(
                  border: kPrjRed.withValues(alpha: 0.4),
                  child: Text('Não foi possível carregar os projetos. Puxe para atualizar.',
                      style: prjT(12.5, w: FontWeight.w400, c: Colors.white70)),
                )
              else if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator(color: kPrjMint)),
                )
              else if (list.isEmpty) ...[
                _hero(context),
                _howItWorks(),
                _entryTypes(),
              ] else ...[
                for (final p in list) _projectCard(context, p),
                _howItWorks(),
              ],
              _disclaimer(),
            ];
            return RefreshIndicator(
              color: kPrjMint,
              backgroundColor: kPrjSurface2,
              onRefresh: () async => Future<void>.delayed(const Duration(milliseconds: 300)),
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
                itemCount: children.length,
                separatorBuilder: (_, __) => const SizedBox(height: 14),
                itemBuilder: (context, i) => children[i]
                    .animate(delay: (60 * math.min(i, 8)).ms)
                    .fadeIn(duration: 380.ms)
                    .slideY(begin: 0.05, end: 0, duration: 400.ms, curve: Curves.easeOutCubic),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Projetos de carbono', style: prjT(21, w: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Estruture, peça os documentos, controle as etapas e entregue a pasta pronta.',
                style: prjT(12.5, w: FontWeight.w400, c: Colors.white60, h: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => _create(context),
          style: FilledButton.styleFrom(
            backgroundColor: kPrjMint,
            foregroundColor: Colors.black,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text('Novo', style: prjT(13, w: FontWeight.w700, c: Colors.black)),
        ),
      ],
    );
  }

  Widget _hero(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kPrjMint.withValues(alpha: 0.16), kPrjSurface],
        ),
        border: Border.all(color: kPrjMint.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.folder_special_rounded, color: kPrjMint, size: 34),
          const SizedBox(height: 12),
          Text('Do papel para a plataforma', style: prjT(19, w: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'A lista de documentos, os prazos, as cobranças e a pasta de entrega que hoje vivem em planilhas e e-mails passam a viver em um só lugar, com prova de quem enviou o quê e quando.',
            style: prjT(13, w: FontWeight.w400, c: Colors.white70, h: 1.5),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => _create(context),
            style: FilledButton.styleFrom(
              backgroundColor: kPrjMint,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            icon: const Icon(Icons.add_rounded),
            label: Text('Criar meu primeiro projeto',
                style: prjT(14, w: FontWeight.w700, c: Colors.black)),
          ),
          if (!kStoreBuild) ...[
            const SizedBox(height: 8),
            Text('30 dias grátis por projeto.',
                style: prjT(11.5, w: FontWeight.w400, c: Colors.white54)),
          ],
        ],
      ),
    );
  }

  Widget _howItWorks() {
    Widget step(IconData icon, String title, String text) {
      return Expanded(
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kPrjCyan.withValues(alpha: 0.14),
                border: Border.all(color: kPrjCyan.withValues(alpha: 0.4)),
              ),
              child: Icon(icon, size: 19, color: kPrjCyan),
            ),
            const SizedBox(height: 8),
            Text(title, textAlign: TextAlign.center, style: prjT(12, w: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(text,
                textAlign: TextAlign.center,
                style: prjT(10.5, w: FontWeight.w400, c: Colors.white54, h: 1.35)),
          ],
        ),
      );
    }

    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('COMO FUNCIONA', style: prjT(10.5, c: Colors.white54)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              step(Icons.account_tree_rounded, 'Estruture', 'Lista pronta para o seu tipo de projeto'),
              const SizedBox(width: 8),
              step(Icons.send_rounded, 'Peça', 'Cobre cada documento por WhatsApp ou e-mail'),
              const SizedBox(width: 8),
              step(Icons.fact_check_rounded, 'Controle', 'Etapas só avançam com o essencial pronto'),
              const SizedBox(width: 8),
              step(Icons.inventory_2_rounded, 'Entregue', 'Pasta com hash para validador ou comprador'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _entryTypes() {
    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('UMA TRILHA PARA CADA TIPO DE ENTRADA', style: prjT(10.5, c: Colors.white54)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in kPrjKinds) PrjPill(k.title, k.color, icon: k.icon),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Dono da terra, empresa, consultoria ou comprador: cada perfil recebe a lista de documentos e os portões de qualidade do seu caso.',
            style: prjT(12, w: FontWeight.w400, c: Colors.white60, h: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _projectCard(BuildContext context, PrjProject p) {
    final k = prjKind(p.kind);
    final now = DateTime.now().millisecondsSinceEpoch;
    final ps = p.plan.state(now);
    final overdue = p.items.values.where((i) => i.overdue(now)).length;
    final stageNo = p.stages.isEmpty ? 0 : math.min(p.stageIndex + 1, p.stages.length);
    final planPill = switch (ps.state) {
      'active' => const PrjPill('Assinatura ativa', kPrjMint, icon: Icons.verified_rounded),
      'trial' => PrjPill('Teste: ${ps.daysLeft} dia(s)', kPrjCyan, icon: Icons.hourglass_bottom_rounded),
      _ => const PrjPill('Teste encerrado', kPrjRed, icon: Icons.lock_outline_rounded),
    };
    return PrjCard(
      onTap: () => _open(context, p),
      border: p.completed ? kPrjMint.withValues(alpha: 0.4) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: k.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(k.icon, color: k.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: prjT(15, w: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '${k.title}${p.location.isEmpty ? '' : ' · ${p.location}'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: prjT(11.5, w: FontWeight.w400, c: Colors.white54),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  p.completed
                      ? 'Projeto concluído'
                      : p.archived
                          ? 'Arquivado'
                          : 'Etapa $stageNo de ${p.stages.length}: ${p.stageLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prjT(12.5, c: Colors.white),
                ),
              ),
              Text('${p.progress}%', style: prjT(12.5, c: kPrjMint)),
            ],
          ),
          const SizedBox(height: 6),
          PrjBar(p.progress / 100),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (!kStoreBuild) planPill,
              if (p.criticalOpen > 0 && !p.completed)
                PrjPill('${p.criticalOpen} essenciais pendentes', kPrjAmber, icon: Icons.flag_rounded),
              if (overdue > 0) PrjPill('$overdue atrasado(s)', kPrjRed, icon: Icons.schedule_rounded),
            ],
          ),
        ],
      ),
    );
  }

  Widget _disclaimer() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(kPrjDisclaimer,
          style: prjT(10.5, w: FontWeight.w400, c: Colors.white38, h: 1.5)),
    );
  }
}

// ----------------------------------------------------------------------------
// Equipe B2Y: ativar a assinatura depois da confirmação do pagamento.
// Só aparece para quem tem a permissão de administrador.
// ----------------------------------------------------------------------------

class _AdminPlans extends StatefulWidget {
  const _AdminPlans();

  @override
  State<_AdminPlans> createState() => _AdminPlansState();
}

class _AdminPlansState extends State<_AdminPlans> {
  late final Future<bool> _admin = PrjService.isAdmin();

  Future<void> _activate(PrjProject p) async {
    final months = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: kPrjSurface2,
        title: Text('Ativar "${p.name}"', style: prjT(15, w: FontWeight.w700)),
        children: [
          for (final m in <int>[1, 3, 6, 12])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, m),
              child: Text('$m ${m == 1 ? 'mês' : 'meses'}', style: prjT(14, c: kPrjMint)),
            ),
        ],
      ),
    );
    if (months == null) return;
    try {
      await PrjService.activatePlan(p.id, months);
      if (mounted) prjToast(context, 'Assinatura ativada por $months mês(es).');
    } catch (e) {
      if (mounted) prjToast(context, PrjService.errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _admin,
      builder: (context, snap) {
        if (snap.data != true) return const SizedBox.shrink();
        return StreamBuilder<List<PrjProject>>(
          stream: PrjService.watchRequestedPlans(),
          builder: (context, s) {
            final list = s.data ?? const <PrjProject>[];
            if (list.isEmpty) return const SizedBox.shrink();
            return PrjCard(
              border: kPrjAmber.withValues(alpha: 0.4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('EQUIPE B2Y: ASSINATURAS PEDIDAS', style: prjT(10.5, c: kPrjAmber)),
                  const SizedBox(height: 8),
                  for (final p in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: prjT(13, w: FontWeight.w600)),
                                Text('Pedido em ${prjDate(p.plan.requestedMs)}',
                                    style: prjT(11, w: FontWeight.w400, c: Colors.white54)),
                              ],
                            ),
                          ),
                          TextButton(
                              onPressed: () => _activate(p),
                              child: Text('Ativar', style: prjT(12.5, c: kPrjMint))),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
