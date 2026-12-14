# Arquitetura inicial — Industrial Intelligence

## Decisão inicial
Monólito modular para o MVP. O backend FastAPI concentra os módulos de negócio inicialmente; componentes podem ser separados quando houver necessidade comprovada.

## Componentes
- React + TypeScript: interface web.
- FastAPI: API HTTP.
- PostgreSQL: banco relacional.
- SQLAlchemy + Alembic: acesso a dados e migrações planejadas.
- Scikit-learn: opção inicial para detecção de anomalias, após preparação e validação dos dados.
- Docker Compose: ambiente local reproduzível.

## Limites desta entrega
A estrutura ainda não implementa autenticação, autorização, isolamento multiempresa, persistência real, processamento CSV ou IA. Esses recursos serão desenvolvidos incrementalmente e testados antes de serem considerados prontos.

## Diretrizes
1. Não confiar no frontend para impor permissões.
2. Toda consulta de dados de uma organização deve ser limitada à organização autenticada no servidor.
3. Validar arquivos e payloads antes de processá-los.
4. Não registrar segredos ou dados industriais sensíveis em logs.
5. Alertas de IA são sinais para revisão humana, não diagnósticos definitivos.
