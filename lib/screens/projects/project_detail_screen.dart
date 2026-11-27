// lib/screens/projects/project_detail_screen.dart
//
// Gestão de um projeto de carbono: resumo e portão de cada etapa, checklist de documentos
// (pedir, receber, conferir, devolver), pasta de entrega em PDF e trilha de ações.
// A B2Y organiza e confere a pasta; não valida, não registra e não emite créditos.

import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/projects/project_pdf.dart';
import 'package:carbon/screens/projects/project_service.dart';
import 'package:carbon/screens/projects/project_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

// Número da equipe B2Y para pedir a assinatura do projeto (mesmo da jornada de crédito).
const String kProjectsWhatsapp = '5511982323459';

class ProjectDetailScreen extends StatefulWidget {
  final String projectId;
  final List<String> activeSegments;
  final ValueChanged<String>? onOpenSegment;

  const ProjectDetailScreen({
    super.key,
    required this.projectId,
    this.activeSegments = const <String>[],
    this.onOpenSegment,
  });

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late final Stream<PrjProject?> _stream =
      PrjService.watchOne(widget.projectId).asBroadcastStream();
  Map<String, bool?> _det = <String, bool?>{};
  String _stageFilter = ''; // vazio = etapa atual; 'all' = todas
  bool _onlyPending = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    PrjService.detect().then((m) {
      if (mounted) setState(() => _det = m);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  Future<void> _guard(Future<void> Function() fn, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      if (ok != null && mounted) prjToast(context, ok);
    } catch (e) {
      if (mounted) prjToast(context, PrjService.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------------ ações

  Future<String?> _askText(String title, String hint,
      {bool mandatory = true}) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPrjSurface2,
        title: Text(title, style: prjT(16, w: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          maxLength: 300,
          style: prjT(14, w: FontWeight.w500),
          decoration: prjInput(hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar', style: prjT(13, c: Colors.white60))),
          TextButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (mandatory && t.isEmpty) return;
              Navigator.pop(ctx, t);
            },
            child: Text('Confirmar', style: prjT(13, c: kPrjMint)),
          ),
        ],
      ),
    );
    // O controller não é descartado aqui: o diálogo ainda está animando a saída.
    return res;
  }

  Future<void> _advance(PrjProject p) {
    final last = p.stageIndex >= p.stages.length - 1;
    final to = last ? 'done' : p.stages[p.stageIndex + 1].id;
    return _guard(() => PrjService.advance(p.id, to),
        ok: last
            ? 'Projeto concluído.'
            : 'Etapa concluída. Próxima: ${p.stages[p.stageIndex + 1].label}.');
  }

  Future<void> _reopen(PrjProject p) async {
    final idx = p.completed ? p.stages.length - 1 : p.stageIndex - 1;
    if (idx < 0 || idx >= p.stages.length) return;
    final target = p.stages[idx];
    final reason = await _askText(
        'Reabrir "${target.label}"', 'Por que a etapa será reaberta?');
    if (reason == null) return;
    await _guard(() => PrjService.advance(p.id, target.id, reason: reason),
        ok: 'Etapa reaberta.');
  }

  Future<void> _shareFolder(PrjProject p) async {
    await _guard(() async {
      final pack = await PrjService.package(p.id);
      await shareProjectPackage(pack);
    });
  }

  void _editInfo(PrjProject p) {
    final c = PrjInfoControllers()..load(p);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPrjSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Dados do projeto', style: prjT(18, w: FontWeight.w700)),
              const SizedBox(height: 14),
              PrjInfoForm(c: c, role: p.role, kind: p.kind),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () async {
                  final data = c.toMap(isBuy: p.isBuy, isLand: p.isLand);
                  Navigator.pop(ctx);
                  await _guard(() => PrjService.updateInfo(p.id, data),
                      ok: 'Dados salvos.');
                },
                style: FilledButton.styleFrom(
                  backgroundColor: kPrjMint,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                child: Text('Salvar',
                    style: prjT(14, w: FontWeight.w700, c: Colors.black)),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() =>
        Future<void>.delayed(const Duration(milliseconds: 500), c.dispose));
  }

  void _openItem(PrjProject p, String itemId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPrjSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetCtx) => _ItemSheet(
        projectId: p.id,
        itemId: itemId,
        det: _det,
        activeSegments: widget.activeSegments,
        onOpenSegment: widget.onOpenSegment == null
            ? null
            : (key) {
                Navigator.of(sheetCtx).pop();
                Navigator.of(context).pop();
                widget.onOpenSegment!(key);
              },
      ),
    );
  }

  void _requestDocs(PrjProject p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPrjSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _RequestSheet(project: p),
    );
  }

  void _planSheet(PrjProject p) {
    if (kStoreBuild) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: kPrjSurface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _PlanSheet(project: p),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PrjProject?>(
      stream: _stream,
      builder: (context, snap) {
        final p = snap.data;
        if (p == null) {
          return Scaffold(
            backgroundColor: kPrjBg,
            appBar: AppBar(backgroundColor: kPrjBg, elevation: 0),
            body: Center(
              child: snap.connectionState == ConnectionState.waiting
                  ? const CircularProgressIndicator(color: kPrjMint)
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('Projeto não encontrado.',
                          style: prjT(14, c: Colors.white70)),
                    ),
            ),
          );
        }
        final ps = p.plan.state(_now);
        return Scaffold(
          backgroundColor: kPrjBg,
          appBar: AppBar(
            backgroundColor: kPrjBg,
            elevation: 0,
            title: Text(p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: prjT(16, w: FontWeight.w700)),
            actions: [
              if (_busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: kPrjMint)),
                  ),
                ),
              PopupMenuButton<String>(
                color: kPrjSurface2,
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (v) {
                  switch (v) {
                    case 'edit':
                      _editInfo(p);
                    case 'pdf':
                      _shareFolder(p);
                    case 'plan':
                      _planSheet(p);
                    case 'archive':
                      _guard(
                          () => PrjService.setStatus(
                              p.id, p.archived ? 'active' : 'archived'),
                          ok: p.archived
                              ? 'Projeto reativado.'
                              : 'Projeto arquivado.');
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'edit',
                      child: Text('Editar dados', style: prjT(13))),
                  PopupMenuItem(
                      value: 'pdf',
                      child: Text('Gerar pasta de entrega (PDF)',
                          style: prjT(13))),
                  if (!kStoreBuild)
                    PopupMenuItem(
                        value: 'plan',
                        child: Text('Assinatura do projeto', style: prjT(13))),
                  PopupMenuItem(
                      value: 'archive',
                      child: Text(
                          p.archived ? 'Reativar projeto' : 'Arquivar projeto',
                          style: prjT(13))),
                ],
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              indicatorColor: kPrjMint,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white54,
              labelStyle: prjT(13, w: FontWeight.w700),
              unselectedLabelStyle: prjT(13, w: FontWeight.w500),
              tabs: const [
                Tab(text: 'Resumo'),
                Tab(text: 'Documentos'),
                Tab(text: 'Trilha')
              ],
            ),
          ),
          body: Column(
            children: [
              if (ps.state != 'active') _planBanner(p, ps),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    _summaryTab(p),
                    _docsTab(p),
                    _trailTab(p),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _planBanner(PrjProject p, PrjPlanState ps) {
    final expired = ps.state == 'expired';
    if (kStoreBuild && !expired) return const SizedBox.shrink();
    final color = expired ? kPrjRed : (ps.daysLeft <= 7 ? kPrjAmber : kPrjCyan);
    if (!expired && ps.daysLeft > 7 && p.plan.status != 'requested') {
      return const SizedBox.shrink();
    }
    final text = expired
        ? (kStoreBuild
            ? 'Teste encerrado. Você ainda lê tudo e gera a pasta.'
            : 'Teste encerrado. Você ainda lê tudo e gera a pasta. Para voltar a editar, ative a assinatura do projeto.')
        : p.plan.status == 'requested'
            ? 'Assinatura solicitada. A equipe B2Y vai falar com você. Edição liberada por ${ps.daysLeft} dia(s).'
            : 'Teste grátis: ${ps.daysLeft} dia(s) restantes.';
    return GestureDetector(
      onTap: () => _planSheet(p),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: color.withValues(alpha: 0.14),
        child: Row(
          children: [
            Icon(
                expired
                    ? Icons.lock_outline_rounded
                    : Icons.hourglass_bottom_rounded,
                size: 16,
                color: color),
            const SizedBox(width: 8),
            Expanded(
                child: Text(text,
                    style: prjT(11.5, w: FontWeight.w500, c: color, h: 1.35))),
            Icon(Icons.chevron_right_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ aba Resumo

  Widget _summaryTab(PrjProject p) {
    final now = _now;
    final k = prjKind(p.kind);
    final overdue = p.items.values.where((i) => i.overdue(now)).toList();
    final expiring = p.items.values
        .where((i) => i.expiring(now) && i.status != 'na')
        .toList();
    final children = <Widget>[
      _hero(p, k),
      if (overdue.isNotEmpty || expiring.isNotEmpty)
        _alerts(p, overdue, expiring),
      _stageList(p),
      if (!p.archived) _gate(p),
      _pendingByWho(p),
      _infoCard(p),
      _folderCard(p),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(kPrjDisclaimer,
            style: prjT(10.5, w: FontWeight.w400, c: Colors.white38, h: 1.5)),
      ),
    ];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      itemCount: children.length,
      separatorBuilder: (_, __) => const SizedBox(height: 14),
      itemBuilder: (_, i) => children[i],
    );
  }

  Widget _hero(PrjProject p, PrjKind k) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[k.color.withValues(alpha: 0.16), kPrjSurface],
        ),
        border: Border.all(color: k.color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(k.icon, color: k.color, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(k.title, style: prjT(12.5, c: k.color))),
              if (p.standard.isNotEmpty) PrjPill(p.standard, Colors.white70),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('${p.progress}%', style: prjT(38, w: FontWeight.w700)),
              const SizedBox(width: 10),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${p.doneCount} de ${p.itemCount} itens prontos',
                      style: prjT(12.5, w: FontWeight.w400, c: Colors.white70)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PrjBar(p.progress / 100, color: k.color, height: 9),
          const SizedBox(height: 12),
          Text(
            p.completed
                ? 'Projeto concluído.'
                : p.archived
                    ? 'Projeto arquivado.'
                    : 'Etapa atual: ${p.stageLabel}',
            style: prjT(13.5, c: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _alerts(PrjProject p, List<PrjItem> overdue, List<PrjItem> expiring) {
    return PrjCard(
      border: kPrjRed.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.notifications_active_rounded,
                  size: 18, color: kPrjRed),
              const SizedBox(width: 8),
              Text('PRAZOS E VALIDADES', style: prjT(10.5, c: Colors.white54)),
            ],
          ),
          const SizedBox(height: 10),
          for (final i in overdue.take(5))
            _alertRow(p, i, 'Atrasado desde ${prjDate(i.dueMs)}', kPrjRed),
          for (final i in expiring.take(5))
            _alertRow(
                p,
                i,
                i.validUntilMs < _now
                    ? 'Vencido em ${prjDate(i.validUntilMs)}'
                    : 'Vence em ${prjDate(i.validUntilMs)}',
                i.validUntilMs < _now ? kPrjRed : kPrjAmber),
        ],
      ),
    );
  }

  Widget _alertRow(PrjProject p, PrjItem i, String text, Color color) {
    return InkWell(
      onTap: () => _openItem(p, i.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Expanded(
              child: Text(i.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: prjT(12.5, w: FontWeight.w500)),
            ),
            const SizedBox(width: 8),
            Text(text, style: prjT(11, w: FontWeight.w600, c: color)),
          ],
        ),
      ),
    );
  }

  Widget _stageList(PrjProject p) {
    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ETAPAS DO PROJETO', style: prjT(10.5, c: Colors.white54)),
          const SizedBox(height: 10),
          for (var i = 0; i < p.stages.length; i++) _stageRow(p, i),
        ],
      ),
    );
  }

  Widget _stageRow(PrjProject p, int i) {
    final s = p.stages[i];
    final isCur = !p.completed && i == p.stageIndex;
    final isDone = p.completed || i < p.stageIndex;
    final list = p.itemsOf(s.id);
    final ready = list.where((x) => x.done).length;
    final color = isDone ? kPrjMint : (isCur ? kPrjCyan : Colors.white38);
    return InkWell(
      onTap: () {
        setState(() => _stageFilter = s.id);
        _tabs.animateTo(1);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(
              isDone
                  ? Icons.check_circle_rounded
                  : (isCur
                      ? Icons.play_circle_fill_rounded
                      : Icons.radio_button_unchecked),
              size: 22,
              color: color,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.label,
                      style: prjT(13.5,
                          w: isCur ? FontWeight.w700 : FontWeight.w500,
                          c: isCur || isDone ? Colors.white : Colors.white60)),
                  if (isCur) ...[
                    const SizedBox(height: 5),
                    PrjBar(p.stageRatio(s.id), color: kPrjCyan, height: 5),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text('$ready/${list.length}',
                style: prjT(11.5, w: FontWeight.w500, c: Colors.white54)),
          ],
        ),
      ),
    );
  }

  Widget _gate(PrjProject p) {
    if (p.completed) {
      return PrjCard(
        border: kPrjMint.withValues(alpha: 0.4),
        child: Row(
          children: [
            const Icon(Icons.emoji_events_rounded, color: kPrjMint),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  'Projeto concluído. A pasta de entrega está pronta para gerar.',
                  style: prjT(12.5, w: FontWeight.w500, h: 1.4)),
            ),
            TextButton(
                onPressed: _busy ? null : () => _reopen(p),
                child: Text('Reabrir', style: prjT(12, c: kPrjCyan))),
          ],
        ),
      );
    }
    final missing = p.missingCritical(p.stage);
    final last = p.stageIndex >= p.stages.length - 1;
    final ready = missing.isEmpty;
    return PrjCard(
      border: (ready ? kPrjMint : kPrjAmber).withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(ready ? Icons.flag_circle_rounded : Icons.flag_rounded,
                  color: ready ? kPrjMint : kPrjAmber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    ready
                        ? 'Etapa pronta para ${last ? 'concluir' : 'avançar'}'
                        : 'Faltam ${missing.length} item(ns) essenciais nesta etapa',
                    style: prjT(14, w: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            ready
                ? 'Tudo que é essencial em "${p.stageLabel}" está recebido ou marcado como não se aplica.'
                : 'O portão da etapa só abre quando os itens essenciais estiverem prontos. É o que evita o projeto chegar ao validador incompleto.',
            style: prjT(11.5, w: FontWeight.w400, c: Colors.white60, h: 1.45),
          ),
          if (!ready) ...[
            const SizedBox(height: 10),
            for (final i in missing.take(6))
              InkWell(
                onTap: () => _openItem(p, i.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      const Icon(Icons.chevron_right_rounded,
                          size: 16, color: kPrjAmber),
                      const SizedBox(width: 4),
                      Expanded(
                          child: Text(i.title,
                              style: prjT(12.5,
                                  w: FontWeight.w500, c: Colors.white))),
                    ],
                  ),
                ),
              ),
            if (missing.length > 6)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('e mais ${missing.length - 6}',
                    style: prjT(11.5, w: FontWeight.w400, c: Colors.white54)),
              ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: (_busy || !ready) ? null : () => _advance(p),
                  style: FilledButton.styleFrom(
                    backgroundColor: kPrjMint,
                    foregroundColor: Colors.black,
                    disabledBackgroundColor:
                        Colors.white.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(
                      last ? 'Concluir projeto' : 'Concluir etapa e avançar',
                      style: prjT(13.5,
                          w: FontWeight.w700,
                          c: ready ? Colors.black : Colors.white38)),
                ),
              ),
              if (p.stageIndex > 0) ...[
                const SizedBox(width: 8),
                TextButton(
                    onPressed: _busy ? null : () => _reopen(p),
                    child: Text('Reabrir anterior',
                        style: prjT(11.5, c: kPrjCyan))),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _pendingByWho(PrjProject p) {
    if (p.completed) return const SizedBox.shrink();
    final pend = p.itemsOf(p.stage).where((i) => !i.done).toList();
    if (pend.isEmpty) return const SizedBox.shrink();
    final by = <String, int>{};
    for (final i in pend) {
      by[i.who] = (by[i.who] ?? 0) + 1;
    }
    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PENDÊNCIAS DESTA ETAPA, POR RESPONSÁVEL',
              style: prjT(10.5, c: Colors.white54)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in by.entries)
                PrjPill('${prjWho(e.key)}: ${e.value}', kPrjAmber),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _requestDocs(p),
            style: OutlinedButton.styleFrom(
              foregroundColor: kPrjCyan,
              side: BorderSide(color: kPrjCyan.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            ),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text('Pedir ou cobrar documentos',
                style: prjT(13, c: kPrjCyan)),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(PrjProject p) {
    Widget kv(String k, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                    width: 120,
                    child: Text(k,
                        style:
                            prjT(11.5, w: FontWeight.w400, c: Colors.white54))),
                Expanded(child: Text(v, style: prjT(12.5, w: FontWeight.w500))),
              ],
            ),
          );
    final est = (p.pricePerTUsd != null && p.volumeT != null)
        ? 'US\$ ${prjNum(p.pricePerTUsd! * p.volumeT!, decimals: 0)} (referência, sem taxas e impostos)'
        : '';
    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text('DADOS DO PROJETO',
                      style: prjT(10.5, c: Colors.white54))),
              TextButton(
                  onPressed: () => _editInfo(p),
                  child: Text('Editar', style: prjT(12, c: kPrjCyan))),
            ],
          ),
          kv('Papel', prjRole(p.role).title),
          kv('Padrão', p.standard),
          kv('Local', p.location),
          kv(p.isBuy ? 'Vendedor' : 'Titular', p.holderName),
          kv(p.isBuy ? 'Contato' : 'Contraparte', p.counterpart),
          if (p.areaHa != null)
            kv('Área', '${prjNum(p.areaHa, decimals: 2)} ha'),
          if (p.estimatedTco2e != null)
            kv('Estimativa', '${prjNum(p.estimatedTco2e)} tCO₂e por ano'),
          kv('Safra', p.vintage),
          if (p.pricePerTUsd != null)
            kv('Preço por t', 'US\$ ${prjNum(p.pricePerTUsd, decimals: 2)}'),
          if (p.volumeT != null) kv('Volume', '${prjNum(p.volumeT)} tCO₂e'),
          kv('Valor estimado', est),
          kv('Observações', p.notes),
          kv('Criado em', prjDate(p.createdMs)),
        ],
      ),
    );
  }

  Widget _folderCard(PrjProject p) {
    return PrjCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('PASTA DE ENTREGA', style: prjT(10.5, c: Colors.white54)),
          const SizedBox(height: 8),
          Text(
            p.isBuy
                ? 'PDF com a diligência feita, os documentos lidos, o contrato e a aposentadoria, cada arquivo com SHA-256. Guarde junto do relatório de sustentabilidade.'
                : 'PDF com o checklist por etapa, o índice de documentos com SHA-256 e a trilha de ações. Entregue ao validador, ao registro, ao banco ou ao comprador junto com os arquivos.',
            style: prjT(12, w: FontWeight.w400, c: Colors.white70, h: 1.45),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : () => _shareFolder(p),
            style: FilledButton.styleFrom(
              backgroundColor: kPrjSurface2,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: kPrjMint.withValues(alpha: 0.4))),
            ),
            icon: const Icon(Icons.picture_as_pdf_rounded,
                size: 18, color: kPrjMint),
            label: Text('Gerar pasta de entrega', style: prjT(13)),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ aba Documentos

  Widget _docsTab(PrjProject p) {
    final now = _now;
    final filter = _stageFilter.isEmpty ? p.stage : _stageFilter;
    var list = p.sortedItems
        .where((i) => filter == 'all' || i.stage == filter)
        .toList();
    if (_onlyPending) list = list.where((i) => !i.done).toList();

    final groups = <String, List<PrjItem>>{};
    for (final i in list) {
      final key = filter == 'all'
          ? '${p.stages.firstWhere((s) => s.id == i.stage, orElse: () => PrjStage(i.stage, i.stage)).label} · ${i.group}'
          : i.group;
      groups.putIfAbsent(key, () => <PrjItem>[]).add(i);
    }

    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            children: [
              _chip('Todas', filter == 'all',
                  () => setState(() => _stageFilter = 'all')),
              for (final s in p.stages) ...[
                const SizedBox(width: 8),
                _chip(s.label, filter == s.id,
                    () => setState(() => _stageFilter = s.id),
                    star: s.id == p.stage && !p.completed),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('${list.length} item(ns)',
                    style: prjT(11.5, w: FontWeight.w400, c: Colors.white54)),
              ),
              Text('Só pendentes',
                  style: prjT(11.5, w: FontWeight.w500, c: Colors.white70)),
              Switch(
                value: _onlyPending,
                activeTrackColor: kPrjMint,
                onChanged: (v) => setState(() => _onlyPending = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text('Nada por aqui.',
                      style: prjT(13, w: FontWeight.w400, c: Colors.white54)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                  children: [
                    for (final e in groups.entries) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: Text(e.key.toUpperCase(),
                            style: prjT(10.5, c: Colors.white54)),
                      ),
                      for (final i in e.value) _itemRow(p, i, now),
                    ],
                  ],
                ),
        ),
        if (!p.completed && !p.archived)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: FilledButton.icon(
                onPressed: () => _requestDocs(p),
                style: FilledButton.styleFrom(
                  backgroundColor: kPrjCyan,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.send_rounded, size: 18),
                label: Text('Pedir ou cobrar documentos',
                    style: prjT(13.5, w: FontWeight.w700, c: Colors.black)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap,
      {bool star = false}) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? kPrjMint.withValues(alpha: 0.18) : kPrjSurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
              color: selected ? kPrjMint : Colors.white.withValues(alpha: 0.10),
              width: selected ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (star) ...[
              const Icon(Icons.play_arrow_rounded, size: 14, color: kPrjCyan),
              const SizedBox(width: 2),
            ],
            Text(label,
                style: prjT(12,
                    w: selected ? FontWeight.w700 : FontWeight.w500,
                    c: selected ? Colors.white : Colors.white70)),
          ],
        ),
      ),
    );
  }

  Widget _itemRow(PrjProject p, PrjItem i, int now) {
    final m = prjStatus(i.status);
    final tags = <Widget>[];
    if (i.critical) tags.add(const PrjPill('Essencial', kPrjAmber));
    tags.add(PrjPill(prjWho(i.who), Colors.white60));
    if (i.docCount > 0) {
      tags.add(PrjPill('${i.docCount} arquivo(s)', kPrjMint,
          icon: Icons.attach_file_rounded));
    }
    if (i.detect.isNotEmpty && _det[i.detect] == true && !i.done) {
      tags.add(const PrjPill('Há dados no app', kPrjViolet,
          icon: Icons.auto_awesome_rounded));
    }
    if (i.overdue(now)) {
      tags.add(PrjPill('Atrasado ${prjDate(i.dueMs)}', kPrjRed,
          icon: Icons.schedule_rounded));
    }
    if (i.expiring(now) && i.status != 'na') {
      tags.add(PrjPill(
          i.validUntilMs < now ? 'Vencido' : 'Vence ${prjDate(i.validUntilMs)}',
          i.validUntilMs < now ? kPrjRed : kPrjAmber,
          icon: Icons.event_busy_rounded));
    }
    if (i.status == 'requested' && i.requestedMs > 0) {
      final days = ((now - i.requestedMs) / (24 * 3600 * 1000)).floor();
      tags.add(PrjPill(
          'Pedido ${days <= 0 ? 'hoje' : 'há $days dia(s)'}${i.requestedTo.isEmpty ? '' : ' a ${i.requestedTo}'}',
          kPrjCyan));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PrjCard(
        padding: const EdgeInsets.all(14),
        border: i.status == 'rejected' ? kPrjRed.withValues(alpha: 0.4) : null,
        onTap: () => _openItem(p, i.id),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(m.icon, color: m.color, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(i.title, style: prjT(13.5, w: FontWeight.w600, h: 1.3)),
                  const SizedBox(height: 3),
                  Text(
                    i.valueText.isNotEmpty ? i.valueText : m.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: prjT(11.5,
                        w: FontWeight.w500,
                        c: i.valueText.isNotEmpty ? Colors.white70 : m.color),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: tags),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ aba Trilha

  Widget _trailTab(PrjProject p) {
    return StreamBuilder<List<PrjEvent>>(
      stream: PrjService.watchActivity(p.id),
      builder: (context, snap) {
        final list = snap.data ?? const <PrjEvent>[];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
          children: [
            PrjCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.link_rounded, color: kPrjCyan, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Cada ação do projeto entra nesta trilha, encadeada por hash. Se alguém alterar um registro fora do app, a cadeia deixa de conferir e a pasta de entrega avisa.',
                      style: prjT(12,
                          w: FontWeight.w400, c: Colors.white70, h: 1.45),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData)
              const Padding(
                padding: EdgeInsets.all(30),
                child:
                    Center(child: CircularProgressIndicator(color: kPrjMint)),
              )
            else if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Sem registros ainda.',
                    style: prjT(13, w: FontWeight.w400, c: Colors.white54)),
              )
            else
              for (final e in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        margin: const EdgeInsets.only(top: 5, right: 12),
                        decoration: const BoxDecoration(
                            color: kPrjMint, shape: BoxShape.circle),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.summary,
                                style: prjT(12.5, w: FontWeight.w500, h: 1.35)),
                            const SizedBox(height: 2),
                            Text(
                                '${prjDateTime(e.atMs)} · #${e.seq} · ${prjShortHash(e.hash)}',
                                style: prjT(10.5,
                                    w: FontWeight.w400, c: Colors.white38)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

// ============================================================================
// Item: receber, conferir, devolver, anexar
// ============================================================================

class _ItemSheet extends StatefulWidget {
  final String projectId;
  final String itemId;
  final Map<String, bool?> det;
  final List<String> activeSegments;
  final ValueChanged<String>? onOpenSegment;

  const _ItemSheet({
    required this.projectId,
    required this.itemId,
    required this.det,
    required this.activeSegments,
    required this.onOpenSegment,
  });

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  final TextEditingController _note = TextEditingController();
  final TextEditingController _assignee = TextEditingController();
  final TextEditingController _value = TextEditingController();
  int _dueMs = 0;
  int _validMs = 0;
  bool _inited = false;
  bool _busy = false;
  late final Stream<PrjProject?> _stream =
      PrjService.watchOne(widget.projectId).asBroadcastStream();
  late final Stream<List<PrjDoc>> _docs =
      PrjService.watchDocs(widget.projectId).asBroadcastStream();

  @override
  void dispose() {
    _note.dispose();
    _assignee.dispose();
    _value.dispose();
    super.dispose();
  }

  void _init(PrjItem i) {
    if (_inited) return;
    _inited = true;
    _note.text = i.note;
    _assignee.text = i.assignee;
    _value.text = i.valueText;
    _dueMs = i.dueMs;
    _validMs = i.validUntilMs;
  }

  Future<void> _run(Future<void> Function() fn, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      if (ok != null && mounted) prjToast(context, ok);
    } catch (e) {
      if (mounted) prjToast(context, PrjService.errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _reason(String title, String hint) async {
    final ctrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPrjSurface2,
        title: Text(title, style: prjT(16, w: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          maxLength: 300,
          style: prjT(14, w: FontWeight.w500),
          decoration: prjInput(hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar', style: prjT(13, c: Colors.white60))),
          TextButton(
            onPressed: () {
              final t = ctrl.text.trim();
              if (t.isEmpty) return;
              Navigator.pop(ctx, t);
            },
            child: Text('Confirmar', style: prjT(13, c: kPrjMint)),
          ),
        ],
      ),
    );
    // O controller não é descartado aqui: o diálogo ainda está animando a saída.
    return res;
  }

  Future<void> _setStatus(String status, {String? note, String? evidence}) {
    return _run(() => PrjService.updateItem(
            widget.projectId, widget.itemId, <String, dynamic>{
          'status': status,
          if (note != null) 'note': note,
          if (evidence != null) 'evidence': evidence,
        }));
  }

  Future<void> _saveDetails(PrjItem i) {
    return _run(
        () => PrjService.updateItem(
                widget.projectId, widget.itemId, <String, dynamic>{
              'note': _note.text.trim(),
              'assignee': _assignee.text.trim(),
              'dueMs': _dueMs,
              'validUntilMs': _validMs,
              if (i.isValueItem) 'valueText': _value.text.trim(),
            }),
        ok: 'Salvo.');
  }

  Future<void> _pickDate(bool due) async {
    final now = DateTime.now();
    final cur = (due ? _dueMs : _validMs);
    final d = await showDatePicker(
      context: context,
      initialDate: cur > 0 ? DateTime.fromMillisecondsSinceEpoch(cur) : now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 15),
    );
    if (d == null) return;
    setState(() {
      final ms =
          DateTime(d.year, d.month, d.day, 23, 59).millisecondsSinceEpoch;
      if (due) {
        _dueMs = ms;
      } else {
        _validMs = ms;
      }
    });
  }

  Future<void> _attachFile(PrjItem i) async {
    final res = await FilePicker.platform.pickFiles(withData: true);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    final bytes = f.bytes;
    if (bytes == null) {
      if (mounted) prjToast(context, 'Não foi possível ler o arquivo.');
      return;
    }
    await _upload(i, f.name, bytes);
  }

  Future<void> _attachPhoto(PrjItem i) async {
    final x = await ImagePicker()
        .pickImage(source: ImageSource.camera, imageQuality: 85);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    await _upload(
        i, 'foto_${DateTime.now().millisecondsSinceEpoch}.jpg', bytes);
  }

  Future<void> _upload(PrjItem i, String name, Uint8List bytes) {
    return _run(() async {
      final r = await PrjService.uploadDocument(
        projectId: widget.projectId,
        itemId: widget.itemId,
        fileName: name,
        bytes: bytes,
      );
      if (mounted && (r['duplicateOf'] ?? '').toString().isNotEmpty) {
        prjToast(
            context, 'Este arquivo é igual a outro já enviado neste projeto.');
      }
    }, ok: 'Arquivo enviado e registrado com SHA-256.');
  }

  Future<void> _removeDoc(PrjDoc d) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: kPrjSurface2,
        title: Text('Remover arquivo?', style: prjT(16, w: FontWeight.w700)),
        content: Text(
            '"${d.fileName}" será apagado. A remoção fica registrada na trilha.',
            style: prjT(13, w: FontWeight.w400, c: Colors.white70, h: 1.4)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar', style: prjT(13, c: Colors.white60))),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Remover', style: prjT(13, c: kPrjRed))),
        ],
      ),
    );
    if (yes != true) return;
    await _run(() => PrjService.removeDoc(widget.projectId, d.id),
        ok: 'Arquivo removido.');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PrjProject?>(
      stream: _stream,
      builder: (context, snap) {
        final p = snap.data;
        final i = p?.items[widget.itemId];
        if (p == null || i == null) {
          return const SizedBox(
              height: 220,
              child: Center(child: CircularProgressIndicator(color: kPrjMint)));
        }
        _init(i);
        return Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _head(i),
                const SizedBox(height: 14),
                if (i.detect.isNotEmpty) _detectBox(i),
                if (i.isValueItem) ...[
                  PrjField(i.valueLabel, _value),
                  const SizedBox(height: 12),
                ],
                _statusActions(i),
                const SizedBox(height: 16),
                _files(i),
                const SizedBox(height: 16),
                _details(i),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _head(PrjItem i) {
    final m = prjStatus(i.status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            PrjPill(m.label, m.color, icon: m.icon),
            const SizedBox(width: 6),
            if (i.critical)
              const PrjPill('Essencial', kPrjAmber, icon: Icons.flag_rounded),
            const SizedBox(width: 6),
            Flexible(child: PrjPill(prjWho(i.who), Colors.white60)),
          ],
        ),
        const SizedBox(height: 12),
        Text(i.title, style: prjT(17, w: FontWeight.w700, h: 1.3)),
        const SizedBox(height: 4),
        Text(i.group.toUpperCase(), style: prjT(10, c: Colors.white38)),
        const SizedBox(height: 10),
        Text(i.help,
            style: prjT(12.5, w: FontWeight.w400, c: Colors.white70, h: 1.5)),
        if (i.status == 'rejected' && i.note.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: kPrjRed.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: kPrjRed.withValues(alpha: 0.4)),
            ),
            child: Text('Devolvido: ${i.note}',
                style: prjT(12, w: FontWeight.w500, c: kPrjRed, h: 1.4)),
          ),
        ],
      ],
    );
  }

  Widget _detectBox(PrjItem i) {
    final v = widget.det[i.detect];
    final found = v == true;
    final seg = i.segment;
    final canOpen = seg.isNotEmpty &&
        widget.activeSegments.contains(seg) &&
        widget.onOpenSegment != null;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kPrjViolet.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kPrjViolet.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded,
                  size: 16, color: kPrjViolet),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  found
                      ? 'O app encontrou dados desta prova na sua conta.'
                      : (v == null
                          ? 'Não deu para conferir os dados do app agora.'
                          : 'Ainda não há dados desta prova no app.'),
                  style: prjT(12, w: FontWeight.w600, c: kPrjViolet, h: 1.35),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (found && !i.done)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _setStatus('received', evidence: 'app'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kPrjViolet,
                    side: BorderSide(color: kPrjViolet.withValues(alpha: 0.5)),
                  ),
                  child: Text('Usar os dados do app',
                      style: prjT(12, c: kPrjViolet)),
                ),
              if (canOpen)
                OutlinedButton(
                  onPressed: () => widget.onOpenSegment!(seg),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white70,
                    side:
                        BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                  ),
                  child: Text('Abrir a jornada',
                      style: prjT(12, c: Colors.white70)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusActions(PrjItem i) {
    Widget btn(String label, IconData icon, Color color, VoidCallback? onTap) {
      return OutlinedButton.icon(
        onPressed: _busy ? null : onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.5)),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: Icon(icon, size: 16),
        label: Text(label, style: prjT(12, c: color)),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (i.status != 'received' && i.status != 'validated')
          btn('Marcar recebido', Icons.inbox_rounded, kPrjAmber,
              () => _setStatus('received')),
        if (i.status == 'received')
          btn('Conferido', Icons.verified_rounded, kPrjMint,
              () => _setStatus('validated')),
        if (i.docCount > 0 || i.status == 'received' || i.status == 'validated')
          btn('Devolver', Icons.undo_rounded, kPrjRed, () async {
            final r = await _reason('Devolver documento',
                'Qual é o problema? (ex.: ilegível, vencido)');
            if (r != null) await _setStatus('rejected', note: r);
          }),
        if (i.status != 'na')
          btn('Não se aplica', Icons.block_rounded, Colors.white60, () async {
            final r = await _reason(
                'Não se aplica', 'Explique em uma frase por quê.');
            if (r != null) await _setStatus('na', note: r);
          }),
        if (i.done)
          btn('Reabrir', Icons.restart_alt_rounded, kPrjCyan,
              () => _setStatus('pending')),
      ],
    );
  }

  Widget _files(PrjItem i) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('ARQUIVOS', style: prjT(10.5, c: Colors.white54)),
        const SizedBox(height: 8),
        StreamBuilder<List<PrjDoc>>(
          stream: _docs,
          builder: (context, snap) {
            final docs = (snap.data ?? const <PrjDoc>[])
                .where((d) => d.itemId == widget.itemId)
                .toList();
            if (docs.isEmpty) {
              return Text('Nenhum arquivo ainda.',
                  style: prjT(12, w: FontWeight.w400, c: Colors.white38));
            }
            return Column(
              children: [
                for (final d in docs)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                    decoration: BoxDecoration(
                      color: kPrjSurface2,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.description_outlined,
                            size: 20, color: Colors.white70),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.fileName,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: prjT(12.5, w: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                  'v${d.version} · ${prjSize(d.size)} · ${prjDateTime(d.uploadedMs)}',
                                  style: prjT(10.5,
                                      w: FontWeight.w400, c: Colors.white54)),
                              GestureDetector(
                                onTap: () async {
                                  await Clipboard.setData(
                                      ClipboardData(text: d.sha256));
                                  if (context.mounted) {
                                    prjToast(context, 'SHA-256 copiado.');
                                  }
                                },
                                child: Text(
                                    'SHA-256 ${prjShortHash(d.sha256)}  (toque para copiar)',
                                    style: prjT(10,
                                        w: FontWeight.w400, c: kPrjCyan)),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remover',
                          onPressed: _busy ? null : () => _removeDoc(d),
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 20, color: Colors.white54),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _attachFile(i),
                style: FilledButton.styleFrom(
                  backgroundColor: kPrjMint,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: Text('Anexar arquivo',
                    style: prjT(13, w: FontWeight.w700, c: Colors.black)),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _attachPhoto(i),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                padding:
                    const EdgeInsets.symmetric(vertical: 13, horizontal: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.photo_camera_outlined, size: 18),
              label: Text('Foto', style: prjT(13)),
            ),
          ],
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: LinearProgressIndicator(color: kPrjMint, minHeight: 3),
          ),
      ],
    );
  }

  Widget _details(PrjItem i) {
    String fmt(int ms) => ms <= 0 ? 'Definir' : prjDate(ms);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('CONTROLE', style: prjT(10.5, c: Colors.white54)),
        const SizedBox(height: 8),
        PrjField('Responsável (quem vai entregar)', _assignee, maxLength: 80),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pickDate(true),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Prazo: ${fmt(_dueMs)}', style: prjT(12)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _pickDate(false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Validade: ${fmt(_validMs)}', style: prjT(12)),
              ),
            ),
          ],
        ),
        if (_dueMs > 0 || _validMs > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() {
                _dueMs = 0;
                _validMs = 0;
              }),
              child: Text('Limpar datas', style: prjT(11.5, c: Colors.white54)),
            ),
          ),
        const SizedBox(height: 6),
        PrjField('Observações', _note, maxLines: 3, maxLength: 500),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _saveDetails(i),
          style: FilledButton.styleFrom(
            backgroundColor: kPrjSurface2,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: kPrjMint.withValues(alpha: 0.4))),
          ),
          child: Text('Salvar controle', style: prjT(13.5)),
        ),
      ],
    );
  }
}

// ============================================================================
// Pedir ou cobrar documentos (WhatsApp, e-mail ou texto)
// ============================================================================

class _RequestSheet extends StatefulWidget {
  final PrjProject project;
  const _RequestSheet({required this.project});

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  late final Set<String> _sel;
  late final TextEditingController _to;
  late final List<PrjItem> _open;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.project;
    _open = p.itemsOf(p.stage).where((i) => !i.done).toList();
    _sel = _open
        .where((i) => i.status == 'pending' || i.status == 'rejected')
        .map((i) => i.id)
        .toSet();
    final guess = p.role == 'consultancy'
        ? (p.holderName.isNotEmpty ? p.holderName : p.counterpart)
        : (p.counterpart.isNotEmpty ? p.counterpart : p.holderName);
    _to = TextEditingController(text: guess);
  }

  @override
  void dispose() {
    _to.dispose();
    super.dispose();
  }

  Future<void> _send(String channel) async {
    if (_sel.isEmpty) {
      prjToast(context, 'Escolha ao menos um documento.');
      return;
    }
    final to = _to.text.trim();
    if (to.isEmpty) {
      prjToast(context, 'Diga a quem o pedido vai.');
      return;
    }
    final items = _open.where((i) => _sel.contains(i.id)).toList();
    final msg = PrjService.requestMessage(widget.project, items, to);
    setState(() => _busy = true);
    try {
      await PrjService.requestDocs(
        projectId: widget.project.id,
        itemIds: items.map((i) => i.id).toList(),
        to: to,
        channel: channel,
      );
      if (channel == 'whatsapp') {
        final ok = await launchUrl(
            Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'),
            mode: LaunchMode.externalApplication);
        if (!ok && mounted) {
          prjToast(context,
              'Não foi possível abrir o WhatsApp. O texto foi copiado.');
        }
        if (!ok) await Clipboard.setData(ClipboardData(text: msg));
      } else if (channel == 'email') {
        final subject = 'Documentos do projeto ${widget.project.name}';
        final ok = await launchUrl(Uri.parse(
            'mailto:?subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(msg)}'));
        if (!ok) await Clipboard.setData(ClipboardData(text: msg));
        if (!ok && mounted) {
          prjToast(
              context, 'Não foi possível abrir o e-mail. O texto foi copiado.');
        }
      } else {
        await Clipboard.setData(ClipboardData(text: msg));
        if (mounted) {
          prjToast(context, 'Pedido copiado. Cole onde quiser enviar.');
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        prjToast(context, PrjService.errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pedir ou cobrar documentos',
                style: prjT(18, w: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Escolha o que falta, diga a quem vai e envie. O pedido fica registrado e você vê quanto tempo está sem resposta.',
              style: prjT(12, w: FontWeight.w400, c: Colors.white60, h: 1.45),
            ),
            const SizedBox(height: 14),
            PrjField('Para quem', _to,
                hint: 'Nome da pessoa ou da empresa', maxLength: 120),
            const SizedBox(height: 12),
            if (_open.isEmpty)
              Text('Nenhum item pendente nesta etapa.',
                  style: prjT(12.5, w: FontWeight.w400, c: Colors.white54))
            else
              for (final i in _open)
                CheckboxListTile(
                  value: _sel.contains(i.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _sel.add(i.id);
                    } else {
                      _sel.remove(i.id);
                    }
                  }),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: kPrjMint,
                  checkColor: Colors.black,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(i.title,
                      style: prjT(12.5, w: FontWeight.w500, h: 1.3)),
                  subtitle: i.status == 'requested' && i.requestedMs > 0
                      ? Text(
                          'Já pedido há ${((now - i.requestedMs) / (24 * 3600 * 1000)).floor()} dia(s)${i.requestedTo.isEmpty ? '' : ' a ${i.requestedTo}'}',
                          style: prjT(10.5, w: FontWeight.w400, c: kPrjCyan))
                      : (i.status == 'rejected'
                          ? Text('Devolvido: ${i.note}',
                              style: prjT(10.5, w: FontWeight.w400, c: kPrjRed))
                          : null),
                ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _send('whatsapp'),
                    style: FilledButton.styleFrom(
                      backgroundColor: kPrjMint,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.chat_rounded, size: 18),
                    label: Text('WhatsApp',
                        style: prjT(13, w: FontWeight.w700, c: Colors.black)),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _send('email'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.25)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.mail_outline_rounded, size: 18),
                    label: Text('E-mail', style: prjT(13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: _busy ? null : () => _send('other'),
                child: Text('Só copiar o texto', style: prjT(12, c: kPrjCyan)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// Assinatura por projeto
// ============================================================================

class _PlanSheet extends StatefulWidget {
  final PrjProject project;
  const _PlanSheet({required this.project});

  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  final TextEditingController _contact = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _contact.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final contact = _contact.text.trim();
    setState(() => _busy = true);
    try {
      await PrjService.requestPlan(widget.project.id, contact);
      final msg =
          'Olá! Quero ativar a assinatura do projeto "${widget.project.name}" no B2Y Carbon.${contact.isEmpty ? '' : ' Contato: $contact.'}';
      await launchUrl(
          Uri.parse(
              'https://wa.me/$kProjectsWhatsapp?text=${Uri.encodeComponent(msg)}'),
          mode: LaunchMode.externalApplication);
      if (mounted) {
        prjToast(
            context, 'Pedido registrado. A equipe B2Y vai falar com você.');
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        prjToast(context, PrjService.errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final ps = p.plan.state(DateTime.now().millisecondsSinceEpoch);
    final title = switch (ps.state) {
      'active' => 'Assinatura ativa',
      'trial' => 'Teste grátis: ${ps.daysLeft} dia(s) restantes',
      _ => 'Teste encerrado',
    };
    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Assinatura do projeto', style: prjT(18, w: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(title,
                style: prjT(14, c: ps.state == 'expired' ? kPrjRed : kPrjMint)),
            if (ps.state == 'active' && p.plan.activeUntilMs > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Vale até ${prjDate(p.plan.activeUntilMs)}',
                    style: prjT(12, w: FontWeight.w400, c: Colors.white70)),
              ),
            const SizedBox(height: 14),
            PrjCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _line(Icons.check_circle_outline_rounded,
                      'A assinatura é por projeto, sem cobrar por usuário.'),
                  _line(Icons.check_circle_outline_rounded,
                      'Inclui documentos, etapas, pedidos, trilha e pasta de entrega.'),
                  _line(Icons.lock_open_rounded,
                      'Sem assinatura você continua lendo tudo e gerando a pasta. Só a edição fica bloqueada.'),
                  _line(Icons.payments_outlined,
                      'Valor combinado com a equipe B2Y, conforme o tamanho do projeto.'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (ps.state != 'active') ...[
              PrjField('Seu contato (telefone ou e-mail)', _contact,
                  maxLength: 120),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy ? null : _ask,
                style: FilledButton.styleFrom(
                  backgroundColor: kPrjMint,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
                icon: const Icon(Icons.chat_rounded, size: 18),
                label: Text(
                    p.plan.status == 'requested'
                        ? 'Falar de novo com a equipe'
                        : 'Pedir a assinatura deste projeto',
                    style: prjT(13.5, w: FontWeight.w700, c: Colors.black)),
              ),
              if (p.plan.status == 'requested')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Pedido feito em ${prjDate(p.plan.requestedMs)}.',
                      style: prjT(11.5, w: FontWeight.w400, c: Colors.white54)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: kPrjMint),
          const SizedBox(width: 10),
          Expanded(
              child: Text(text,
                  style: prjT(12.5,
                      w: FontWeight.w400, c: Colors.white70, h: 1.45))),
        ],
      ),
    );
  }
}
