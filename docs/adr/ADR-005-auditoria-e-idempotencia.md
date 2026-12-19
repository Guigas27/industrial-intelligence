# ADR-005 — Auditoria e idempotência

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados BD-10, BD-06, SEG-05, API-07; decisão DEC-10
- **Implementado em:** `audit_logs` (migration 0001) e imutabilidade (migration 0002)

## Decisão
1. **Catálogo versionado de eventos** no formato `recurso.evento` (ex.: `auth.login`, `alert.status_changed`,
   `access.denied`), mantido em código e validado na aplicação. O banco **não** restringe `action` por CHECK,
   para que novos eventos não exijam migração.
2. **Resultado da operação:** coluna `outcome` com `success`, `denied` ou `failure` (CHECK no banco).
3. **Eventos sem organização** (login com e-mail inexistente, ações de plataforma): `organization_id` é
   opcional. A política de inserção aceita `organization_id IS NULL`; a leitura continua restrita à organização ativa.
4. **Imutabilidade:** `audit_logs` é somente inserção — sem `UPDATE`/`DELETE` para os papéis, mais triggers que bloqueiam
   `UPDATE`, `DELETE` e `TRUNCATE` inclusive para o dono.
5. **Transações:** sucesso é gravado na transação da operação; negações e falhas de login em transação independente
   (o rollback apagaria o evento).
6. **Idempotência:** `Idempotency-Key` **somente na telemetria** no MVP. Demais criações ficam sem proteção contra
   repetição (risco aceito, registrado em API-07). A tabela de chaves entra com o módulo de ingestão.

## Consequências
Nenhum conteúdo sensível (senhas, tokens, hashes) pode ir em `details`; a aplicação filtra antes de gravar.
