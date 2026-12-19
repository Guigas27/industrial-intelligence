# ADR-003 — Papéis e permissões

- **Status:** Aprovada em 2026-12-19 (Guilherme Costa de Almeida)
- **Origem:** Auditoria Técnica, achados API-01, BD-11; decisão DEC-03

## Contexto
Cinco vocabulários de papéis e duas matrizes de permissão (33 × 50) divergentes entre Dicionário, API,
Segurança e Testes.

## Decisão
1. A **matriz de papéis da API é a referência canônica** (já refletida nas 58 operações do OpenAPI).
2. Papéis por organização (`organization_memberships.role`): `owner`, `admin`, `manager`, `analyst`, `technician`, `viewer`.
   O CHECK do banco usa exatamente esse vocabulário.
3. `platform_admin` é um papel **de plataforma**, não de organização. Será representado em `users` (campo
   `platform_role`) na etapa de autenticação (BD-03), nunca em `organization_memberships`.
4. Da matriz da Segurança entram apenas os controles de separação de funções (por exemplo: técnico só atualiza
   ordens atribuídas a ele). Nenhum vocabulário paralelo.
5. Matriz única, em código, de onde saem o CHECK, as permissões do FastAPI, o OpenAPI e os testes parametrizados
   (a implementação vem na etapa 3, AUT-06).

## Consequências
Os exemplos Python de RBAC do pacote de Segurança precisam ser portados para os papéis acima antes do uso.
