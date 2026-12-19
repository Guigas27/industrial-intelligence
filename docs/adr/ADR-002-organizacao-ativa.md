# ADR-002 — Organização ativa

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados MT-01, BD-09; decisão DEC-02

## Contexto
Três mecanismos conflitantes: claim `org` no JWT (API), cabeçalho `X-Organization-Id` (Segurança) e
organização derivada do token (Testes).

## Decisão
1. A organização ativa vai na **claim `org` do JWT** de acesso. A troca é feita por `POST /auth/switch-organization`.
2. A cada requisição autenticada o backend **revalida no banco** o vínculo (`organization_memberships.status = 'active'`),
   o papel atual e o status da organização. O papel da claim é apenas informativo; vale o do banco.
3. **`X-Organization-Id` não é aceito** como mecanismo alternativo, nem como fallback.
4. A organização validada é fixada **por transação** (`tenant_session`), por meio de `set_config(..., true)`:
   - `app.current_organization_id` — organização ativa;
   - `app.current_user_id` — usuário autenticado.
   O valor nunca persiste entre transações ou conexões do pool.
5. Sem contexto, o RLS retorna zero linhas e rejeita gravações (falha fechada).

## Consequências
- Risco residual: um token roubado vale até expirar (15 min), mas só alcança as organizações em que o vínculo continua ativo.
- A troca de organização exige novo token; isso evita que abas diferentes compartilhem contexto.
- A função `get_active_membership` (`app/db/tenancy.py`) implementa a revalidação; a dependência FastAPI que a usa vem com o módulo de autenticação (etapa 3).
