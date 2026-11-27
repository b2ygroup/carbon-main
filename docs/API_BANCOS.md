# API para bancos: Extrato de Carbono

Endereço base: `https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/partnerApi`

Autenticação: `Authorization: Bearer b2yk_<ambiente>_<id>_<segredo>`. A chave é entregue uma vez só, na criação.

## Ambientes
| Ambiente | Fatores | Compensação | Uso |
|---|---|---|---|
| `sandbox` | ILUSTRATIVOS (sem base científica), todas as respostas trazem `illustrative: true` | Nenhum crédito é reservado | Integração e testes do banco |
| `production` | Tabela oficial importada e validada. Enquanto não estiver `validada`, responde 503 `factors_not_validated` | Pedido entra na fila; a baixa é manual (ver abaixo) | Clientes reais |

## Privacidade (LGPD)
- A B2Y NÃO guarda as transações. O banco envia, a B2Y calcula e devolve. Só fica um registro de uso (parceiro, rota, status, quantidade), sem o corpo da chamada.
- O cliente é um código opaco do banco (`customerRef`). CPF e CNPJ (só dígitos, 11 ou 14 posições) são recusados.

## Rotas
### GET /v1/methodology
Devolve a biblioteca de fatores usada, a versão, o status e o limite do método.

### POST /v1/estimates
```json
{"transactions": [
  {"id": "t1", "amountCents": 10000, "channel": "card_debit", "mcc": 5541},
  {"id": "t2", "amountCents": 5000, "channel": "pix_pj", "counterpartyCnae": "5611201"}
]}
```
- `channel`: `card_debit`, `card_credit`, `pix_pj`, `pix_pf` (Pix para pessoa física fica fora do escopo).
- Valores em centavos inteiros, moeda BRL. Até 1.000 transações por chamada. Estorno = valor negativo.
- `id` repetido no mesmo lote conta uma vez.

### POST /v1/statements
Igual ao anterior, mais `customerRef` e `period` opcional (`{"from":"2026-10-01","to":"2026-10-31"}`). Devolve total em kg CO₂e, por categoria, o que ficou de fora e `suggestedOffsetKg` (arredondado para cima, mínimo 1 kg). Aceita ainda `budgetKg` (meta do período: devolve `statement.budget` com `status` dentro, atencao ou estourou; atenção a partir de 80%) e `previousTransactions` (período anterior: devolve `comparison` com diferença em kg e em %). Traz também `insights`: até 3 dicas de redução, nas categorias que mais emitem no período (texto qualitativo, sem percentuais prometidos).

### POST /v1/offset-requests
Cabeçalho obrigatório `Idempotency-Key` (8 a 64 caracteres). Corpo: `{"customerRef":"cli_1","quantityKg":25}`.
Responde 201 (novo) ou 200 (repetição idêntica). Mesma chave com dados diferentes: 409.
Em produção o status começa em `received`. A equipe B2Y dá baixa do crédito certificado no registro público e vincula o código do certificado; o status passa a `retired`.

### GET /v1/offset-requests/:id
Status do pedido e `certificateCode` quando já houver.

### GET /v1/certificates/:code
Registro público do certificado e a conferência de integridade (hash e trilha de auditoria). Página pública para o cliente final: `appcarbon.com.br/certificado`.

## Erros
`{"error":{"code":"...","message":"..."},"requestId":"..."}`. Códigos: `missing_or_invalid_key` (401), `key_revoked` (401), `rate_limited` (429, 120 chamadas por minuto por chave), `invalid_transaction` / `invalid_request` / `invalid_customer_ref` / `invalid_period` / `invalid_quantity` / `idempotency_key_required` (400), `batch_too_large` (413), `idempotency_conflict` (409), `factors_not_validated` (503).

## Exemplo
```
curl -s -X POST "$BASE/v1/statements" \
  -H "Authorization: Bearer $CHAVE" -H "Content-Type: application/json" \
  -d '{"customerRef":"cli_8f3a91","transactions":[{"id":"t1","amountCents":10000,"channel":"card_debit","mcc":5541}]}'
```

## Administração (equipe B2Y)
Funções protegidas por administrador: `adminCreatePartnerKey {partnerId, name, env}`, `adminRevokePartnerKey {keyId}`, `adminFulfillPartnerOffset {requestId, certificateCode}`.

## Demonstração pública (sem chave)
`POST /v1/demo/statements` e `GET /v1/demo/methodology`. Sempre em sandbox (valores ilustrativos), no máximo 50 transações por chamada, 20 chamadas por minuto por IP (guardamos só o hash do IP). Aceita `transactions`, `budgetKg` e `previousTransactions`. Não grava transações. Usada pela página appcarbon.com.br/bancos.
