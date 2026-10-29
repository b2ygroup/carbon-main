# Roteiro da demonstração para a transportadora (terça-feira)

Objetivo: em 10 minutos a empresa enxerga que controla a frota, prova o dado e ainda ganha com os veículos limpos.

## Antes (segunda à noite)
1. `bash scripts/publicar_placa_teste.sh` e depois `flutter analyze --no-fatal-infos && ./publicar.sh app && ./publicar.sh ios`.
2. Conta da empresa (PJ) com: 1 caminhão diesel, 1 elétrico (EVC0B27) e 2 motoristas (1 próprio, 1 terceiro).
3. Fazer 3 viagens de teste (diesel com fotos, elétrico sem fotos, uma terceira) e aprovar duas. Deixar UMA pendente para mostrar a fila.
4. Conferir no cockpit: cartão "Benefícios da sua frota" com CO₂ evitado, árvores e viagens limpas.
5. Celular carregado, internet conferida e o app aberto na conta da empresa.

## Na apresentação (ordem)
1. **Cockpit** — "quem está em rota agora", motoristas próprios e terceiros, veículos.
2. **Motorista** — iniciar a viagem no celular (placa e hodômetro por foto), GPS, encerrar. O motorista vê "aguardando aprovação".
3. **Fila do gestor** — "Para revisar": abrir a viagem, ver fotos, mapa e horários, aprovar. Só depois ela entra nos indicadores.
4. **Benefícios da frota** — o elétrico aprovado aparece em CO₂ evitado, árvores equivalentes e B2Y Coins gerados.
5. **Compensação** — "A compensar (total)" do diesel e compensar com os Coins que a frota limpa gerou.
6. **Ranking** — posição da empresa e árvores equivalentes (toque no selo dourado do cartão).
7. **Relatórios e inventário** — o dado aprovado alimenta o inventário (Escopo 1) e o dossiê.

## Frases-chave
- "Cada número tem foto, GPS e aprovação do gestor atrás dele."
- "O veículo elétrico deixa de ser invisível: o que ele evita vira CO₂ evitado, árvores e Coins."
- "Árvores é uma equivalência estimada (~22 kg de CO₂ por árvore ao ano), não uma medição."

## Conferências de segurança (testadas)
- Viagem pendente ou recusada nunca entra em indicadores, ranking, benefícios, relatório ou inventário.
- Aprovar duas vezes não gera Coins duas vezes.
- Outra empresa e motorista não enxergam o painel da sua empresa.

## Passos de teste manual (no aparelho)
108. Elétrico EVC0B27: fazer a viagem, aprovar e conferir o cartão "Benefícios da sua frota" e o KPI "CO₂ evitado".
109. Linha do veículo EVC0B27 mostra "evitou X kg CO₂".
110. Ranking (Painel global): a empresa aparece com árvores com uma casa decimal quando < 10.
111. Meus relatórios (conta da empresa): o gráfico inclui o elétrico dos motoristas aprovado.
112. Inventário (Escopo 1 da frota): não soma viagem pendente nem recusada.

## Acréscimos para a DFT (rastreabilidade e LGPD)
- Frase-chave 1: "O relatório diz o que foi registrado, o que foi calculado, o que o gestor validou e o que tem prova. Estimativa nunca é apresentada como medição nem como compensação feita."
- Mostrar: PDF do relatório, página 2 (Rastreabilidade do dado). Créditos: B2Y Coin é uso interno; só aparece como "aposentado" o que tem registro e evidência.
- Frase-chave 2: "Nome, celular, foto e GPS do motorista são dados pessoais. Ele sabe para quê, quem vê, por quanto tempo fica e como pedir eliminação."
- Mostrar: app em Conta → "Privacidade e dados (LGPD)" e a seção 11 da política em /privacidade/.
- Pergunta que a DFT vai fazer: prazo de guarda das fotos e rotas. Resposta: o prazo é combinado com a DFT no contrato do piloto e informado ao motorista (levar uma proposta fechada).
