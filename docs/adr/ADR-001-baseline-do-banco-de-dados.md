# ADR-001 — Baseline do banco de dados

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados BD-01, BD-09, BD-11, BD-15, DOC-01; decisões DEC-01 e DEC-16
- **Implementado em:** `backend/migrations/sql/0001_baseline_schema.sql`, `0002_rls_roles_grants.sql`

## Contexto
Existem dois esquemas SQL incompatíveis: o do Dicionário de Dados (17 entidades) e o do documento de
Segurança (19 tabelas com nomes diferentes). Nenhum dos dois foi executado em PostgreSQL antes do T-001.

## Decisão
1. O **Dicionário de Dados é a fonte oficial do esquema** (17 entidades, nomes de tabelas e colunas).
2. O SQL do documento de Segurança é **referência de controles**, não um segundo esquema executável. Dele
   foram portados apenas controles justificados: RLS, papéis, funções `SECURITY DEFINER`, privilégios por
   coluna em `users` e imutabilidade da auditoria.
3. O esquema é criado **exclusivamente por migrations Alembic com SQL explícito** (DEC-16). RLS, políticas,
   triggers, funções e grants não dependem de autogeração.
4. Nomes únicos do contexto transacional: `app.current_organization_id` e `app.current_user_id`
   (constantes em `app/db/session.py`).

## Alterações em relação ao Dicionário (todas justificadas por requisito aprovado ou pela auditoria)
| Alteração | Justificativa |
|---|---|
| `organization_memberships.role` com os papéis da matriz da API | ADR-003 (BD-11) |
| `audit_logs.organization_id` opcional e nova coluna `outcome` | ADR-005 (BD-10) |
| RLS também em `users` (somente leitura própria e dos membros da organização ativa) | impede listar usuários de outras organizações (BD-16) |
| `ON DELETE/UPDATE RESTRICT` explícito em todas as FKs | o padrão do PostgreSQL é `NO ACTION` |

## Fora do escopo do T-001 (pendências registradas, sem tabela criada ainda)
Sessões e refresh tokens (BD-02), campos extras de `users` (BD-03), convites (BD-04), escopo por unidade
(BD-05), idempotência (BD-06), erros de importação (BD-07) e as colunas do Apêndice B da auditoria (BD-12).
Entram nas migrations 0003+ quando as respectivas decisões forem aprovadas.

## Confirmação pendente
O arquivo SQL do Dicionário não estava no repositório. O baseline usa o esquema de 17 entidades que
acompanha o Dicionário v1, com as alterações acima. A aprovação foi dada sem essa conferência; divergências encontradas depois entram como nova migration.

## Consequências
Um único caminho para criar o banco. O CI recria o banco do zero a cada execução.
