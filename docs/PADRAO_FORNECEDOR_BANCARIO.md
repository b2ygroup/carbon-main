# Padrão de fornecedor bancário: o que existe e o que falta

Este checklist é de trabalho. Os itens regulatórios (resoluções do CMN e do Banco Central citados na análise do produto do C6) devem ser CONFIRMADOS na versão vigente com jurídico e segurança do banco antes de entrar em qualquer proposta.

| Item | Situação | Evidência no código | O que falta |
|---|---|---|---|
| API documentada | Pronta | `functions/partner_api.js`, `docs/API_BANCOS.md` | Publicar especificação OpenAPI completa |
| Ambiente de testes (sandbox) | Pronto | Chave `sandbox`, fatores ilustrativos marcados | Dados de exemplo e coleção Postman |
| Autenticação por chave, revogação | Pronta | Hash do segredo, `adminRevokePartnerKey` | Rotação programada, IP permitido, mTLS (se o banco exigir) |
| Limite de uso | Pronto | 120 chamadas por minuto por chave | Limites por contrato |
| Idempotência | Pronta | `Idempotency-Key` em pedidos de compensação | — |
| Minimização de dados (LGPD) | Pronta | Sem guarda de transações; `customerRef` opaco; recusa CPF/CNPJ | RIPD formal e contrato de operador |
| Login integrado (SSO) | Não | — | Depende do banco: a função roda no app dele, a API não exige login do cliente final |
| Marca branca visual | Parcial | Página pública de certificado | Componente embutível (WebView ou SDK) com a marca do banco |
| Teste de invasão independente | Não | — | Contratar; guardar relatório |
| Acordo de nível de serviço | Não | — | Definir meta, monitoramento e plantão |
| Continuidade e backup | Parcial | Nuvem gerenciada | Plano documentado |
| Metodologia validada por terceiro | Não | `docs/METODOLOGIA_EXTRATO_CARBONO.md` | Validação externa |
| Lastro em crédito certificado | Parcial | Livro de séries aposentadas, certificado com hash, verificação pública | Contrato com fornecedor de créditos e estoque; baixa no registro público feita pela equipe |

## Lastro: como funciona hoje
O pedido do banco entra como `received`. A equipe compra o crédito certificado, dá baixa no registro público, registra a aposentadoria no livro da B2Y (números de série não se repetem) e vincula o código do certificado ao pedido (`adminFulfillPartnerOffset`). Sem estoque contratado, não há promessa de prazo. Isso precisa constar no contrato com o banco.
