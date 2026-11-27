# Caminho mais curto: Teste interno na Google Play (feedback e receita)

## Por que começar pelo Teste interno
Aparece para os testadores em minutos a poucas horas (pelo que sei), sem esperar a análise completa da produção, até 100 testadores. Serve para você, a Tamires e os primeiros clientes instalarem pela Play e darem retorno enquanto a versão de produção é analisada.

## Passo a passo na Play Console
1. Testar e lançar > Teste > **Teste interno** > **Criar nova versão**.
2. Aceite o "Play App Signing" e envie o `.aab` (arquivo `b2y-carbon-playstore-...aab` na Mesa, gerado pelo `build_aab.sh`).
3. Nome da versão: pode deixar o sugerido. Notas: "Primeira versão de teste".
4. Salvar > Revisar versão > **Iniciar lançamento no Teste interno**.
5. Aba **Testadores**: criar lista com os e-mails Google de quem vai testar (Gmail, ou conta Google Workspace; um e-mail @appcarbon só serve se tiver conta Google).
6. Em **Canal de feedback**, coloque `leonardo.alves@appcarbon.com.br`. É por ele que o retorno dos testadores chega a você.
7. Copie o **link de adesão** e mande por WhatsApp. Cada testador abre o link, toca em "Tornar-se testador" e instala pela Play.

## Onde vem o retorno
- **E-mail de feedback**: o que os testadores escrevem na página do app na Play.
- **Qualidade > Android vitals**: travamentos e "app não responde", por aparelho.
- **Relatório de pré-lançamento**: a Google abre o app em aparelhos reais ao receber o `.aab` e mostra falhas e prints. Chega em algumas horas.
- **Estatísticas**: instalações, desinstalações e países.

## O que a versão da loja tem e por quê
Sai (flag `STORE_BUILD`): carteira com Depositar/Trade/Sacar, Loja B2Y, Seja PRO, compra de B2Y Coins por PIX e em lote, Banco e Finanças. O app do site continua completo.
Fica e gera receita fora do app:
1. **Compensação certificada**: o usuário pede cotação, a B2Y fecha e cobra fora do app.
2. **Projetos de carbono**: 30 dias de teste e assinatura por projeto fechada pela equipe.
3. **Frota e Inventário**: contrato por empresa, vendido pela Tamires.
Dica comercial: ponha o link da Play nos e-mails da Tamires e na página /baixar/.

## Atenção para a análise de produção
Evite no app qualquer texto que diga "pague por fora" ou mostre preço de plano. "Fale com a equipe" costuma passar. Hoje a tela de plano do projeto diz "combinado com a equipe B2Y": fica como está, mas é o primeiro texto que eu mudaria se a Google questionar.
