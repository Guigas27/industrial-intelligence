# ADR-004 — Tokens e sessões

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados SEG-01, SEG-08, BD-02; decisão DEC-06
- **Implementação:** etapa 3 (autenticação). Este ADR fixa o contrato; nada disso está implementado no T-001.

## Decisão
| Item | Definição |
|---|---|
| Access token | JWT **RS256** com cabeçalho `kid`, vida de 15 min, enviado em `Authorization: Bearer`, mantido só em memória no frontend |
| Refresh token | Opaco, 256 bits, **cookie `HttpOnly; Secure; SameSite=Strict; Path=/api/v1/auth`**; guardado no banco apenas como hash; vida de 7 dias |
| CSRF | Cabeçalho obrigatório `X-Requested-With` nas rotas que usam o cookie, além de verificação de `Origin` |
| Claims | `iss`, `aud`, `sub` (usuário), `jti`, `iat`, `exp`, `sid` (sessão), `org` (organização ativa), `role` (informativo), `plat` (administrador de plataforma) |
| Validação | assinatura (chave pelo `kid`), `exp`, `iss`, `aud`, algoritmo fixo em lista; depois a sessão (`sid`) é consultada no banco a cada requisição |
| Renovação | rotação a cada uso: o refresh usado é invalidado e um novo é emitido na mesma família |
| Reuso | refresh já usado revoga toda a família (sessão) e gera evento `auth.refresh_reuse_detected` |
| Revogação | logout revoga a sessão; troca de senha e bloqueio de usuário revogam todas as sessões |
| Chaves | par RSA em segredo da implantação; rotação publicando nova chave com novo `kid` e mantendo a antiga até expirar os tokens |
| Topologia | `app.` e `api.` no mesmo domínio registrável (necessário para `SameSite=Strict`) |

## Consequências
Exige as tabelas de sessão e refresh token (BD-02), que entram em migration própria na etapa 3.
Os testes AUT-04/05/07 passam a ter referência única.
