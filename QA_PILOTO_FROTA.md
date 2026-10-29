# Roteiro de teste manual — piloto de frota (transportadora)

Faça com 3 contas: **Empresa (PJ)**, **Motorista próprio**, **Motorista terceiro**, e 1 **Admin**.

## Empresa
1. Frota > "Adicionar veículo": cadastre 2 veículos (1 caminhão diesel, 1 outro). Confira marca/modelo na lista.
2. Motoristas > "Adicionar Motorista": crie 1 **Próprio** e 1 **Terceiro** (com nome da empresa terceira).
3. Cockpit: confirme 2 veículos, 2 motoristas (1 próprio · 1 terceiro), 0 em rota.

## Motorista (próprio e terceiro, em celulares ou logins diferentes)
4. Entra com o e-mail/senha criados → cai direto na jornada de veículos (sem seletor de segmentos).
5. Escolhe o veículo da empresa (aparece "Frota da empresa"), fotografa placa e hodômetro inicial, inicia.
6. Com a viagem rodando, o **Cockpit da empresa** (atualiza em até 1 min ou puxe para baixo) mostra "Em rota agora" com placa, motorista, saída e último sinal.
7. Segundo motorista tenta o MESMO veículo → deve ser bloqueado com mensagem.
8. Finaliza com foto do hodômetro final → viagem aparece em "Todas as viagens" com origem, destino, horários, km, CO₂ e as 3 fotos.
9. Avião/modo sem sinal: finalize sem internet → mensagem "viagem guardada"; volte o sinal e confirme que ela aparece em até 3 min.

## Cockpit
10. Alternar Hoje/7 dias/Mês/Tudo (na lista de viagens também; hoje é segunda: "7 dias" não pode ficar vazio): viagens iniciadas/finalizadas, km, CO₂, compensado e "falta compensar" batem com a lista.
11. Toque no motorista/veículo → lista filtrada. Toque numa viagem → detalhe com mapa e fotos.
12. Hodômetro final menor que o inicial ou km do GPS muito diferente do hodômetro → viagem marcada "para revisar".
13. Desativar motorista (menu ⋮) → ele não consegue iniciar viagem; histórico permanece. Reativar → volta.
14. Viagem presa (celular desligado): botão "Encerrar viagem" aparece após 15 min sem sinal.

## Outras jornadas
15. Reciclagem: usuário envia comprovante → Admin > Reciclagem > Aprovar/Recusar (recusa exige motivo) → usuário vê o status e a observação. Não gera crédito.
16. Mata: criar área → anexar escritura (foto) → status "em revisão"; checagem por satélite continua funcionando.
17. Painel ESG da empresa: compensações feitas pelos motoristas aparecem somadas.

## Jornada do motorista com veículo atribuído (novo)
18. Gestor > Motoristas > Adicionar Motorista: senha vem gerada; escolha um caminhão (opcional); ao salvar aparece "Acesso criado" com botão "Copiar mensagem".
19. Gestor > menu do motorista > "Atribuir veículo": trocar de caminhão e voltar para "Sem veículo fixo". Em Gestão de Frota o caminhão mostra "Reservado para: nome".
20. Motorista entra com o e-mail e a senha: o veículo atribuído já vem selecionado, no topo, com o selo "Atribuído a você".
21. Outro motorista: o mesmo caminhão aparece com cadeado "Reservado para ..." e, ao tocar, avisa que não pode; se tentar iniciar mesmo assim o servidor recusa.
22. Motorista sem veículo fixo: vê os veículos livres com selo "Disponível" e escolhe um.
23. Fotografar placa e hodômetro, iniciar a viagem. No celular do outro motorista o caminhão passa a "Em viagem com ...".
24. Gestor: Cockpit da Frota mostra a viagem em rota; "Encerrar viagem" libera o caminhão.
25. Motorista encerra a viagem (foto final do hodômetro): caminhão volta a "Disponível" / "Atribuído a você" em até 1 minuto.
26. Gestor desativa o motorista: o caminhão reservado volta a ficar livre.

## Caso logística — compensação, Selo Verde e ranking (27–34)

27. Empresa → Cockpit da Frota: o cartão "Compensado" e o botão **Compensar** abrem a folha de compensação (mostra o que falta, o saldo e atalhos "Tudo" / "Todo o saldo").
28. Compensar um valor ≤ saldo → mensagem de sucesso, saldo diminui, cartão "Compensado" sobe e "Falta compensar" desce.
29. Pedir valor > saldo → aviso "Faltam X B2Y Coins" e botão **Comprar B2Y Coins**; o botão de confirmar fica desabilitado.
30. Motorista de frota, fim da viagem → tela de resumo: o aviso diz que a compensação é feita pela empresa (sem botão de compra de moedas).
31. Motorista com moedas próprias que compensar → aparece no painel da empresa (campo `companyId` no registro).
32. Empresa → Selo Verde: mostra CO₂ evitado + compensado, barra de progresso até 10.000 kg e o critério da área monitorada (90+ dias sem alertas).
33. Global → ranking de empresas: a empresa aparece com o mesmo total mostrado no Selo Verde; o selo no ranking bate com o da tela da empresa.
34. Sem internet nas telas Selo Verde e Painel ESG → mensagem clara + "Tentar de novo" (nunca zeros enganosos).

Teste automatizado equivalente: `cd functions && npx jest test/company_journey.test.js` (24 cenários).

## Cadastro de veículo só com a placa (35–38)

35. Empresa ou motorista → Registrar Novo Veículo: o primeiro campo é a **placa digitada** (sem câmera). Ao completar 7 caracteres, o app busca marca, modelo, ano, combustível e categoria sozinho e mostra o card verde.
36. Placa que a base não conhece (ou consulta fora do ar) → aviso laranja e o cadastro segue manual (FIPE/catálogo) com a placa já preenchida.
37. Placa já cadastrada → aviso na hora, antes de preencher o resto.
38. A foto da placa continua obrigatória apenas ao **iniciar a viagem**.

Teste automatizado: `cd functions && npx jest test/plate_lookup.test.js`.

## Carbono e incentivos (39–48)

39. Empresa → Gestão de Frota → ícone **Carbono e incentivos** (ou botão "Incentivos" no Cockpit). Abre o hub com a jornada em 5 passos: medir, entender, reduzir, comprovar, avaliar.
40. Hub: mostra emissões e CO₂ evitado reais da frota (Escopo 1 = veículos da empresa; Escopo 3 = terceiros). Empresa sem viagens vê mensagem de "comece a medir", nunca zeros enganosos.
41. "Fazer diagnóstico" (8 perguntas) → salvar → o hub lista os caminhos com status **avaliar / depende / improvável / não se aplica**. Nenhum texto promete benefício, crédito ou desconto.
42. Empresa no Simples/MEI → Lei do Bem e Reciclagem aparecem como "não se aplica" ou "improvável" (exigem lucro real).
43. Cada caminho abre "o que é / o que exige / o que não é / como a B2Y ajuda" e links para fontes oficiais.
44. **Dossiê em PDF**: gera, compartilha e abre; contém totais, séries mensais, método, qualidade da prova e avisos legais.
45. "Pedir apoio" sem marcar o consentimento → botão bloqueado. Marcando e enviando → confirmação; o 4º pedido no mesmo dia é recusado.
46. Administrador → Hub → **Pedidos de incentivos**: o pedido aparece; mudar status (novo/em contato/concluído) e a empresa vê o estado atualizado.
47. Motorista de frota e usuário PF **não** conseguem abrir o hub nem ler `incentive_requests` (regras do Firestore).
48. Site: https://appcarbon.com.br/incentivos/ abre, o menu "Empresas" tem "Incentivos e benefícios", há teaser na home e link no rodapé; no celular não há rolagem lateral.

Teste automatizado: `cd functions && npx jest test/incentives.test.js` (28 cenários).

## Pegada do produto — fornecedor → comprador (49–62)

Preparação: conta de **empresa** com CNPJ válido cadastrado. Gere as notas de demonstração (fictícias) com o CNPJ da conta:
`python3 scripts/gerar_nfe_exemplo.py venda --cnpj <CNPJ> --codigo AER-300 --qtd 120000`
`python3 scripts/gerar_nfe_exemplo.py compra --cnpj <CNPJ> --kg 6000`

49. Inventário → cartão **Pegada do produto** → abre o hub com "Como funciona" (3 passos). Sem CNPJ válido na conta aparece o aviso âmbar.
50. **Novo** → botão **Exemplo** preenche valores ilustrativos (aviso "troque pelos da sua ficha"). Salvar mostra kg CO₂e por unidade, a divisão materiais/energia/outros e o rótulo "Estimativa com fator médio (em validação)".
51. Editar o produto cria a **versão 2**; lotes antigos continuam com o valor da época.
52. Trocar o alumínio para "Tenho o fator do meu fornecedor" exige fator e fonte; com tudo declarado o rótulo vira "Dado declarado (sem verificação independente)". Nunca aparece "verificado".
53. **Importar notas (XML)** com a nota de **venda**: resultado mostra lote calculado, comprador e total. O hub passa a mostrar KPIs, a nota e "Por comprador".
54. Reenviar a mesma nota: "já estavam importados", nada duplica.
55. Nota com item sem ficha: aparece em âmbar; "Criar ficha e reimportar esta nota" abre o formulário já preenchido e, ao salvar, reimporta sozinho.
56. Nota de **outra empresa** (CNPJ diferente) ou XML sem protocolo ou com DOCTYPE: recusada com mensagem clara.
57. Nota de **compra** (agora de qualquer material): alumínio, resina, papelão e verniz entram, cada um na sua categoria pela NCM; o frete (NCM zerada) é "ignorado" como serviço. O cartão **Balanço de massa** (alumínio) compara o comprado com o que saiu nos produtos (coerente/sobra/excede) e diz que é alerta, não prova.
58. Com inventário de Escopo 1 e 2 cadastrado, o cartão de conferência com a fábrica mostra plausível/parcial/excede; sem inventário pede para cadastrar.
59. Tocar na nota → **Gerar declaração**: abre o PDF com código `B2Y-XXXX-XXXX-XXXX`, resultado, itens, método e aviso legal (sem nada de ID interno).
60. Abrir `https://appcarbon.com.br/verificar/?c=<código>` **sem login**: faixa verde "autêntica e íntegra"; no celular não há rolagem lateral.
61. **Revogar código** ou **Anular nota**: a página de verificação passa a mostrar "revogada". Gerar nova declaração depois de importar item novo na mesma nota revoga a anterior.
62. Segurança: outra conta de empresa não vê produtos/notas da primeira nem consegue declarar/anular (testes automáticos cobrem).

63. Hub, seção **Compras e emissão a montante**: alumínio aparece "Calculado" (fator padrão com fonte); resina, papelão e verniz aparecem "Falta fator" em âmbar. Tocar na categoria abre a folha de fator: sem fonte não salva; com fator + fonte vira "Calculado (sua fonte)" e o total é recalculado. "Remover o meu fator" volta ao estado anterior.
64. Seção **O que fazer agora**: cartões Reduzir / Dado que falta / Compensar / Remoção / Regulação / Comercial. Conferir que o texto de Remoção diz que **nota fiscal não gera remoção** e que créditos de remoção são de terceiros certificados. Nenhum texto promete crédito, benefício ou certificação.
65. Nota de combustível (NCM 27): aparece "Vai p/ inventário" e orienta lançar no Escopo 1; não soma na emissão das compras.
66. Papel/madeira: aparece o cartão de carbono biogênico (não é remoção).

67. Compras > toque em "Plásticos": a folha mostra a lista "DESNZ 2026" com valores; escolher uma referência salva o fator e a origem passa a "biblioteca escolhida". Atribuição OGL v3.0 aparece no rodapé do cartão de compras.
68. Informar fator do fornecedor (com fonte) substitui a biblioteca; "Remover o meu fator" volta à referência.
69. Nota > "Exportar PACT (rascunho, JSON)": o JSON é copiado; confirmar `conformance.status = parcial` e a lista de campos faltantes.
70. Verificação independente (somente admin, via callable `registerVerification` com o código, verificador, acreditação, norma, nível, cobertura, relatório e data): a página appcarbon.com.br/verificar mostra o bloco "Verificação independente registrada" e o hash. Alterar a declaração deve mostrar o aviso de que o conteúdo mudou.
71. Site: abrir appcarbon.com.br/impacta/ e /dft/: passo a passo anda sozinho, pausa ao clicar, simuladores calculam, nenhuma rolagem lateral no celular.

Testes automatizados:
- `cd functions && npx jest test/product_footprint.test.js` (33 cenários: cálculo, NF-e, compra de vários materiais, a montante, triagem, fator da empresa, declaração e verificação, caso completo de fabricante)
- `cd functions && npx jest test/case_logistica.test.js` (frota mista: viagens, painel, compensação e hub de incentivos)
- `cd functions && npx jest` (suíte completa)


Compensação do motorista de empresa:
80. Entrar como motorista (próprio ou terceiro) de uma empresa e encerrar uma viagem: o resumo mostra o CO₂ e o aviso "enviada para aprovação do gestor" (depois de aprovada entra nos indicadores), sem o botão "Compensar Agora".
81. No painel do motorista, o cartão vira "CO₂ EMITIDO" (sem botão COMPENSAR) e o quarto cartão mostra "VIAGENS". Aparece a nota de que o gestor compensa no Cockpit da Frota.
82. A emissão da viagem do motorista aparece no Cockpit da Frota do gestor, que compensa (Compensar). Conta de pessoa física sem empresa e conta da empresa continuam compensando normalmente.

Aprovação de viagens (gestor confere placa, hodômetro e itinerário):
83. Motorista de empresa encerra uma viagem: no Histórico de Viagens ela aparece com a faixa âmbar "Aguardando aprovação da empresa" e créditos "após a aprovação". Nada muda no Cockpit (indicadores, compensação, selo, ranking).
84. Gestor abre o Cockpit da Frota: faixa âmbar "N viagens aguardando sua aprovação" com km, CO₂ e a data da mais antiga. Na lista de motoristas aparece "N aguardando aprovação".
85. "Revisar agora" abre a fila (filtro Aguardando, sem filtro de período). Tocar numa viagem abre a conferência: placa lida x cadastrada, hodômetro x GPS, itinerário, alertas, fotos ampliáveis e o trajeto no mapa.
86. **Aprovar**: a viagem entra nos indicadores do período, vira "Aprovada" e, em veículo elétrico, as moedas são creditadas uma única vez. Aprovar de novo não credita de novo.
87. **Recusar** exige motivo (atalhos prontos). A viagem não entra nos indicadores, o motorista vê o motivo no Histórico. O gestor ainda pode "Aprovar mesmo assim". Viagem já aprovada não pode ser recusada.
88. Viagem com alerta ou sem foto pede confirmação para aprovar e NÃO entra em "Aprovar as N sem alerta" (lote). O lote aprova só as limpas e mostra quantas foram.
89. Depois de aprovar: Compensar usa só o CO₂ aprovado; Painel ESG, ranking de motoristas, ranking de empresas e Selo Verde passam a contar a viagem. Antes de aprovar, não contam.
90. Viagem do próprio gestor e de pessoa física sem empresa não passam por aprovação.

Trade P2P:
91. Vender: criar oferta bloqueia as coins. Em "Meus pedidos" (Trade > Meus pedidos) aparece "À venda" com o botão Cancelar oferta (libera as coins).
92. Outro login toca na oferta e pede a compra: aparece "Pedido enviado" (não "compra realizada"). Para o comprador, Minhas compras mostra "Aguardando confirmação" com os 3 passos; para o vendedor, a oferta vira "Comprador no aguardo". O saldo de ninguém muda ainda.
93. Admin abre Compras P2P Pendentes (sem erro de índice): vê vendedor e comprador pelo nome; Confirmar Pagamento transfere as coins uma vez; Rejeitar devolve a oferta ao mercado com o motivo visível ao comprador.
94. O comprador pode desistir antes da confirmação; a oferta volta ao mercado. O vendedor não cancela oferta com pagamento em confirmação.
95. Tocar na própria oferta no livro leva para Meus pedidos (marcada como "sua").

Calculadora de rota:
96. Menu > Calculadora: digitar origem e destino (ex.: São Paulo, SP e Campinas, SP) e escolher o veículo: calcula a distância (funciona também na Web) e mostra CO₂; o cartão de moedas mostra 0 ("só no GPS").
97. Salvar: aparece "Viagem registrada" e a viagem entra nos relatórios. Para motorista de empresa, aparece "enviada para aprovação do gestor" e ela cai na fila de aprovação.


## Painel da empresa: a compensar, revisar e indicadores clicáveis
98. Motorista finaliza 2 viagens (uma a diesel): no painel da empresa aparece o aviso amarelo "2 viagens aguardando sua aprovação" e o card **CO₂ A COMPENSAR** continua em 0.
99. Gestor aprova a viagem a diesel: o aviso passa a "1 viagem", o **KM TOTAL** e o **CO₂ A COMPENSAR** sobem na hora (sem recarregar) com a emissão do motorista.
100. Cockpit da Frota: o card **A compensar (total)** mostra a mesma emissão aprovada, mesmo que a viagem seja de outro dia/mês; **Para revisar** mostra só as pendentes (a aprovada nunca volta para essa fila).
101. Tocar em **COMPENSAR** (card ou botão) abre a folha de compensação com o total em aberto; compensar tudo zera o **A compensar** e o **CO₂ COMPENSADO** sobe.
102. Tocar nos cards: KM TOTAL → viagens aprovadas (período "Tudo"); CO₂ SEQUESTRADO → Painel ESG; CO₂ COMPENSADO → histórico de compensações; banner amarelo → fila de aprovação. No Cockpit: Em rota → rola até a lista; Motoristas/Veículos → gestão; CO₂/Distância → viagens aprovadas; Compensado → histórico.
103. Lista de viagens: viagem aprovada com alerta mostra "Alerta conferido pelo gestor" (cinza), não "Com alerta" em amarelo.
104. Motorista (conta de empresa): cards KM/CO₂/Viagens abrem o histórico de viagens; com viagem pendente aparece "N viagem(ns) aguardando a aprovação do gestor".

## Placa de teste do elétrico (EVC0B27)
105. Cadastrar o veículo elétrico com a placa EVC0B27 e iniciar a viagem: não pede foto da placa nem do hodômetro; aparece o aviso "Modo piloto".
106. Encerrar a viagem: também não pede hodômetro; a viagem fica marcada como piloto (pilotMode) e entra na fila de aprovação normalmente.
107. Outra placa de elétrico (ex.: EVC0B28) continua exigindo as fotos.

## Atualizações DFT: rastreabilidade e LGPD (passos 113 a 119)
113. Frota → Relatório ESG → exportar PDF: a página 1 mostra "Viagens aprovadas pelo gestor" (não conta pendente nem recusada).
114. PDF página 2 "Rastreabilidade do dado": quilômetros registrados com a fonte, combustível e fator por categoria, status das viagens (completas, incompletas, aprovadas, aguardando, recusadas), emissões estimadas com a metodologia, créditos (B2Y Coin ≠ certificados adquiridos ≠ aposentados) e validação com responsável e data.
115. Com uma viagem pendente e uma recusada na frota: os números da página 2 batem com a lista de viagens (Tudo).
116. Sem internet na hora de exportar: o PDF sai com aviso na página 2 em vez de dar erro.
117. Conta → "Privacidade e dados (LGPD)": abre o resumo; "Ler a política completa" abre a política.
118. Painel (ícone de informações) → "Seus dados e a LGPD" abre o mesmo resumo; os links de política e termos abrem.
119. Site: /dft/ mostra os 9 passos (inclui "Proteger os dados do motorista" e "Relatório: dado, cálculo e prova"), as seções "O que é calculado e o que é comprovado" e "Proteção dos motoristas (LGPD)"; /privacidade/ e a política do app mostram a seção 11 "Motoristas de frotas".
