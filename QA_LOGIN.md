# QA — Login, Sair e Face ID (rodar no aparelho antes de publicar)

Pré-requisito: `flutter analyze --no-fatal-infos` sem erros. Duas contas de e-mail/senha (A e B) e, se possível, uma conta Google.

## Sair
1. Logada na conta A, tocar no botão de desligar do painel -> aparece "Sair da conta?" com o e-mail. **Cancelar** não faz nada.
2. Repetir e tocar **Sair** -> volta para a tela de login (sem telas antigas por baixo; o botão voltar não retorna ao app).
3. Mesmo teste pela aba **Conta -> Sair**.
4. Com viagem em andamento: o aviso muda para "viagem em andamento...".
5. Depois de sair, o Face ID NÃO abre sozinho.

## Face ID por conta
6. Conta A: Conta -> "Entrar com Face ID" -> ligar (pede senha + Face ID). Sair.
7. Entrar na conta B com senha. Conta -> o item aparece **desligado** para B (não herda o de A). Ligar para B. Sair.
8. Na tela de login digitar o e-mail de A -> botão de Face ID aparece e entra em **A**. Digitar o e-mail de B -> entra em **B**.
9. Desligar em B não desliga em A.
10. E-mail sem Face ID ativado -> botão de Face ID não aparece.
11. Aparelho sem Face ID/digital cadastrado -> item aparece desabilitado com a explicação.
12. Conta Google -> item desabilitado ("entram pelo botão da própria rede").

## Google
13. Botão Google no login -> escolhe conta -> entra; conta nova cria perfil PF. Sair e entrar de novo mostra a escolha de conta.
