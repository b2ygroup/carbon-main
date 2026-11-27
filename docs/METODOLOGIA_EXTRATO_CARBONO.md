# Metodologia do Extrato de Carbono (versão de trabalho)

## O que é
Estimativa da pegada de carbono a partir do GASTO: valor da transação × fator da categoria do estabelecimento. É estimativa, não medição. O rótulo de qualidade do dado é `estimado_por_gasto`.

## O que entra
- Cartão de débito e crédito (categoria pelo MCC, padrão ISO 18245).
- Pix para pessoa jurídica (categoria pelo MCC, se o banco enviar, ou pela divisão da CNAE do recebedor).
- Fica de fora: Pix para pessoa física (não há categoria de consumo identificável), moeda diferente de BRL.

## Como calcula
`kg CO₂e = (valor em centavos ÷ 100) × fator kg/R$ da categoria`, arredondado a 6 casas por transação. Estorno reduz o total; o total do extrato nunca fica negativo. Repetir o `id` da transação não soma de novo. Sem sorteio, sem relógio, sem rede: mesma entrada, mesma saída.

## De onde vêm os fatores
Regra do projeto: nada digitado de memória. A tabela vem de fonte pública oficial, com versão e licença, importada por `scripts/importar_fatores_gasto.py`, que grava o hash do arquivo, a tabela e a linha de cada número.

**Estado atual: a tabela oficial AINDA NÃO foi importada** (`spend_reference.json` com status `aguardando_importacao`). Por isso a produção da API recusa calcular. O sandbox usa valores ilustrativos, marcados em toda resposta.

## O que falta para a produção
1. Escolher a fonte dos fatores por gasto (uma tabela pública de fatores por setor/categoria, com licença de uso) e converter moeda e ano-base de forma documentada.
2. Importar com o script, conferir amostras à mão contra a fonte.
3. Validação por especialista ou terceiro independente (fatores, mapeamento MCC→categoria e arredondamento).
4. Publicar esta metodologia (versão, limitações, tratamento de incerteza).
5. Mudar o status para `validada`.

## Limitações a declarar ao cliente final
- Estimativa por gasto tem incerteza alta; preço não é igual a emissão.
- O mapeamento por MCC é amplo (uma categoria, um fator).
- Não substitui inventário nem medição com evidência, que a B2Y faz nos módulos de frota, escopos 1, 2 e 3 e pegada do produto.
