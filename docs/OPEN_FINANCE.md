# Open Finance na B2Y Carbon: o que existe e o que falta

## O que existe (testado com provedor simulado)
`functions/open_finance.js` implementa o fluxo, independente de fornecedor:

1. `startConsent({customerRef, redirectUrl})` pede ao provedor um link de autorização para o cliente.
2. O cliente autoriza no ambiente do banco dele.
3. `statementFromConsent({consentId, from, to, mode, budgetKg?, previousFrom?, previousTo?})` busca as
   transações, converte para o formato da API (`normalizeTransaction`) e devolve o extrato de carbono,
   com meta e comparativo se pedidos.

Regras já cobertas por teste (`functions/test/open_finance.test.js`):
- só calcula com consentimento `AUTHORIZED` e dentro da validade;
- cliente por código opaco (nunca CPF ou CNPJ); `redirectUrl` só em https;
- período máximo de 366 dias;
- nada é gravado: busca, calcula e devolve;
- transação sem MCC cai em "outros" e é contada em `semMcc` (não se inventa categoria);
- Pix para pessoa física fica fora do cálculo.

## O que NÃO existe
- **Nenhuma conexão real com o Open Finance Brasil.** O provedor atual é simulado (`createMockProvider`).
- Nenhuma função publicada na nuvem expõe esse fluxo. É biblioteca, ainda não está ligada a rota.
- Nenhum adaptador de agregador. Cada fornecedor tem formato próprio; o adaptador traduz a resposta dele
  para `{id, kind, amount, mcc?, counterpartyDocType?, date}` e implementa `createConsent`, `getConsent`
  e `listTransactions`.

## O que é preciso para conectar de verdade (a confirmar com o fornecedor e a regra vigente)
1. **Caminho regulatório.** Ser instituição participante autorizada, ou contratar um agregador licenciado
   que já faça o consentimento e a coleta. Para um produto B2Y, o caminho prático é o agregador. Confirmar
   com o fornecedor quais dados ele entrega (extrato de conta, cartão de crédito, Pix) e se vem MCC.
2. **Contrato e chaves** do agregador, em ambiente de testes primeiro.
3. **Consentimento e LGPD:** tela de consentimento clara, finalidade (extrato de carbono), prazo, revogação
   fácil e política de privacidade atualizada. Parecer jurídico antes de produção.
4. **Segurança:** guardar as credenciais do agregador em Secret Manager, nunca no código; teste de invasão.
5. **MCC:** se o provedor não entrega MCC, a categoria sai pior. Decidir se usa a categoria do próprio
   provedor (precisa de tabela de correspondência validada) ou aceita "outros".

## Próximo passo técnico (quando houver agregador)
Escrever o adaptador, testar no ambiente de testes do fornecedor, publicar uma rota que usa
`createOpenFinanceCore` com esse provedor e exigir chave de parceiro, como na API para bancos.

## Sobre "conta corrente"
Conta corrente é outro produto (core bancário). Open Finance só **lê** dados que o cliente autoriza em
outros bancos. Uma coisa não depende da outra.
