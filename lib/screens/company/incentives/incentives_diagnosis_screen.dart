// lib/screens/company/incentives/incentives_diagnosis_screen.dart
//
// Questionário curto (8 perguntas, ~2 min) que orienta quais caminhos de
// incentivo valem a pena avaliar. Uma pergunta por tela, sempre com "não sei".
// O resultado é orientação — nunca promessa de benefício.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'incentives_common.dart';

class _Opt {
  final String value;
  final String label;
  final String? hint;
  const _Opt(this.value, this.label) : hint = null;
}

class _Q {
  final String key;
  final String title;
  final String help;
  final List<_Opt> options;
  final bool multi;
  final bool isState;
  const _Q(this.key, this.title, this.help, this.options,
      {this.multi = false, this.isState = false});
}

const List<String> _ufs = [
  'AC',
  'AL',
  'AP',
  'AM',
  'BA',
  'CE',
  'DF',
  'ES',
  'GO',
  'MA',
  'MT',
  'MS',
  'MG',
  'PA',
  'PB',
  'PR',
  'PE',
  'PI',
  'RJ',
  'RN',
  'RS',
  'RO',
  'RR',
  'SC',
  'SP',
  'SE',
  'TO',
];

const List<_Q> _questions = [
  _Q(
    'taxRegime',
    'Qual o regime tributário da empresa?',
    'Seu contador sabe a resposta. Alguns caminhos, como a Lei do Bem, só valem para lucro real.',
    [
      _Opt('lucro_real', 'Lucro real'),
      _Opt('lucro_presumido', 'Lucro presumido'),
      _Opt('simples', 'Simples Nacional ou MEI'),
      _Opt('nao_sei', 'Não sei'),
    ],
  ),
  _Q(
    'size',
    'Qual o porte da empresa?',
    'Pelo faturamento anual. Alguns programas de fomento são voltados a pequenas empresas.',
    [
      _Opt('micro', 'Microempresa'),
      _Opt('pequena', 'Pequena empresa'),
      _Opt('media', 'Média empresa'),
      _Opt('grande', 'Grande empresa'),
      _Opt('nao_sei', 'Não sei'),
    ],
  ),
  _Q(
    'state',
    'Em que estado fica a sede?',
    'Alguns programas e benefícios são estaduais. Pode deixar em branco.',
    [],
    isState: true,
  ),
  _Q(
    'taxRegular',
    'A empresa está em dia com os tributos?',
    'Quase todo incentivo exige regularidade fiscal (certidões em dia).',
    [
      _Opt('sim', 'Sim, está regular'),
      _Opt('nao', 'Não, há pendências'),
      _Opt('nao_sei', 'Não sei'),
    ],
  ),
  _Q(
    'hasRnD',
    'A empresa faz pesquisa e desenvolvimento tecnológico?',
    'Um projeto próprio para criar ou melhorar tecnologia, produto ou processo, com desafio técnico. Só contratar um aplicativo não conta.',
    [
      _Opt('sim', 'Sim, tenho um projeto em andamento'),
      _Opt('planejo', 'Estou planejando um'),
      _Opt('nao', 'Não'),
    ],
  ),
  _Q(
    'activities',
    'O que a empresa tem ou faz?',
    'Marque tudo o que se aplica.',
    [
      _Opt('frota', 'Frota de veículos'),
      _Opt('industria', 'Indústria ou produção'),
      _Opt('reciclagem', 'Operação de reciclagem'),
      _Opt('area_ambiental', 'Área de conservação ou recuperação'),
      _Opt('obras', 'Obras ou construção'),
      _Opt('outro', 'Outra atividade'),
    ],
    multi: true,
  ),
  _Q(
    'recyclingRole',
    'Reciclagem: qual o seu interesse?',
    'A Lei de Incentivo à Reciclagem permite a empresas de lucro real deduzir parte do imposto ao apoiar projetos aprovados.',
    [
      _Opt('nenhum', 'Nenhum por enquanto'),
      _Opt('patrocinar', 'Apoiar (patrocinar) um projeto de reciclagem'),
      _Opt('proponente', 'Propor/executar um projeto de reciclagem'),
    ],
  ),
  _Q(
    'carbonInterest',
    'Carbono: o que a empresa quer?',
    'Crédito de carbono só nasce de projeto que reduz ou remove emissões. Medir emissões, sozinho, não gera crédito.',
    [
      _Opt('nenhum', 'Só medir e entender minhas emissões'),
      _Opt('compensar', 'Compensar minhas emissões'),
      _Opt('projeto', 'Tenho ou planejo um projeto de redução/remoção'),
    ],
  ),
];

class IncentivesDiagnosisScreen extends StatefulWidget {
  final Map<String, dynamic>? initial;
  const IncentivesDiagnosisScreen({super.key, this.initial});

  @override
  State<IncentivesDiagnosisScreen> createState() =>
      _IncentivesDiagnosisScreenState();
}

class _IncentivesDiagnosisScreenState extends State<IncentivesDiagnosisScreen> {
  int _step = 0;
  bool _saving = false;
  String? _error;
  final Map<String, String> _single = {};
  final Set<String> _acts = {};

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    if (p != null) {
      for (final q in _questions) {
        if (q.multi) continue;
        final v = p[q.key];
        if (v is String && v.isNotEmpty) _single[q.key] = v;
      }
      final a = p['activities'];
      if (a is List) _acts.addAll(a.map((e) => e.toString()));
    } else {
      _acts.add('frota'); // quem chega aqui pelo Cockpit da Frota tem frota
    }
  }

  _Q get _q => _questions[_step];

  bool get _answered {
    final q = _q;
    if (q.multi) return _acts.isNotEmpty;
    if (q.isState) return true; // opcional
    return _single[q.key] != null;
  }

  Future<void> _next() async {
    if (!_answered) return;
    if (_step < _questions.length - 1) {
      setState(() {
        _step++;
        _error = null;
      });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await incCall('saveIncentiveProfile', {
        'profile': {
          ..._single,
          'state': _single['state'] ?? '',
          'activities': _acts.toList(),
        },
      });
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = incError(e);
      });
    }
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() {
      _step--;
      _error = null;
    });
  }

  Widget _option(_Opt o, bool selected, VoidCallback onTap,
      {bool multi = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? kIncPrimary.withAlpha(30) : kIncCard,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _saving ? null : onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: selected ? kIncPrimary : Colors.white12,
                  width: selected ? 1.6 : 1),
            ),
            child: Row(
              children: [
                Icon(
                  multi
                      ? (selected
                          ? Icons.check_box
                          : Icons.check_box_outline_blank)
                      : (selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked),
                  color: selected ? kIncPrimary : Colors.white38,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(o.label,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 15)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    final q = _q;
    if (q.isState) {
      return DropdownButtonFormField<String>(
        initialValue: _ufs.contains(_single['state']) ? _single['state'] : null,
        isExpanded: true,
        dropdownColor: kIncCard,
        style: const TextStyle(color: Colors.white, fontSize: 16),
        decoration: InputDecoration(
          labelText: 'Estado (UF)',
          labelStyle: const TextStyle(color: Colors.white60),
          filled: true,
          fillColor: kIncCard,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none),
        ),
        items: [
          for (final uf in _ufs) DropdownMenuItem(value: uf, child: Text(uf)),
        ],
        onChanged:
            _saving ? null : (v) => setState(() => _single['state'] = v ?? ''),
      );
    }
    return Column(
      children: [
        for (final o in q.options)
          _option(
            o,
            q.multi ? _acts.contains(o.value) : _single[q.key] == o.value,
            () => setState(() {
              if (q.multi) {
                if (!_acts.add(o.value)) _acts.remove(o.value);
              } else {
                _single[q.key] = o.value;
              }
            }),
            multi: q.multi,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _questions.length;
    final q = _q;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: kIncBg,
        appBar: AppBar(
          title: Text('Diagnóstico de caminhos',
              style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
          backgroundColor: Colors.black.withAlpha(60),
          elevation: 0,
        ),
        body: SafeArea(
          child: Column(
            children: [
              LinearProgressIndicator(
                value: (_step + 1) / total,
                minHeight: 4,
                backgroundColor: Colors.white12,
                color: kIncPrimary,
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text('Pergunta ${_step + 1} de $total',
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12.5)),
                    const SizedBox(height: 6),
                    Text(q.title,
                        style: GoogleFonts.rajdhani(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(q.help,
                        style: const TextStyle(
                            color: Colors.white60, height: 1.4)),
                    const SizedBox(height: 18),
                    _body(),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(_error!,
                          style: const TextStyle(color: Colors.redAccent)),
                    ],
                    if (_step == 0) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Suas respostas ficam salvas só para a sua empresa e servem para orientar. '
                        'Não são enviadas à B2Y a menos que você peça apoio.',
                        style: TextStyle(
                            color: Colors.white38, fontSize: 12, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _saving ? null : _back,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(96, 50),
                          foregroundColor: Colors.white70),
                      child: const Text('Voltar'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: (_answered && !_saving) ? _next : null,
                        style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(50),
                            backgroundColor: kIncPrimary,
                            foregroundColor: Colors.black),
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : Text(_step == total - 1
                                ? 'Ver meus caminhos'
                                : 'Continuar'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
