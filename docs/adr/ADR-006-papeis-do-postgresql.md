# ADR-006 — Papéis do PostgreSQL

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados INF-01, BD-16, MT-02; decisão DEC-13
- **Implementado em:** `infrastructure/postgres/roles.sql` e migration 0002

## Decisão
| Papel | Login | Função | Privilégios |
|---|---|---|---|
| `ii_owner` | não | dono dos objetos | DDL; nunca usado diretamente |
| `ii_migrator` | sim | executa o Alembic | membro de `ii_owner`; faz `SET ROLE ii_owner` |
| `ii_app` | sim | API em runtime | DML mínimo, sem DDL, sem DELETE; `password_hash` ilegível |
| `ii_worker` | sim | processamento assíncrono | DML restrito a importação, telemetria, IA e alertas |
| `ii_definer` | não | dono das funções `SECURITY DEFINER` | colunas mínimas de `users`; política própria |
| `ii_backup` | sim | backup | somente `SELECT`; **único papel com `BYPASSRLS`**, necessário para o `pg_dump` ler todos os tenants |

## Regras
1. Nenhuma conexão normal da aplicação usa superusuário ou `BYPASSRLS` (`ii_app`, `ii_worker` e `ii_migrator` são `NOBYPASSRLS`).
   Na inicialização, a aplicação verifica `rolsuper` e `rolbypassrls` do usuário conectado e **recusa iniciar** se algum for verdadeiro.
2. O superusuário da imagem do PostgreSQL só existe para inicializar o banco; ele não aparece em nenhuma URL de aplicação.
3. Senhas vêm de variáveis de ambiente; o Compose não contém senha literal.
4. Funções `SECURITY DEFINER`: `search_path` fixo, `EXECUTE` revogado de `PUBLIC` e concedido apenas a quem precisa.
5. `ii_backup` deve ser usado só em tarefa agendada, com credencial separada e rede restrita.

## Pendências
Funções definer para reivindicar jobs do worker e resolver chave de API (MT-04) entram com os módulos de ingestão e IA.
Hoje `ii_worker` existe com privilégios mínimos, mas ainda sem função de fila.
