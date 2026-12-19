# Industrial Intelligence

Plataforma SaaS B2B para organização, monitoramento e análise de operações industriais.

> **Estado atual:** fundação técnica (T-001). Há uma API de demonstração, uma interface inicial, o banco PostgreSQL 16 com papéis de privilégio mínimo, esquema de 17 entidades, RLS multiempresa e migrations Alembic, com testes de isolamento e CI. Ainda não há autenticação, CRUD, ingestão, telemetria, IA nem dashboards.

## Estrutura

- `backend/`: API Python com FastAPI.
- `frontend/`: aplicação web React + TypeScript + Vite.
- `docs/`: documentação técnica inicial.
- `docs/adr/`: decisões arquiteturais (propostas pendentes de aprovação).
- `backend/migrations/`: migrations Alembic com SQL explícito (esquema, RLS, grants).
- `infrastructure/postgres/`: criação dos papéis `ii_*` do PostgreSQL.
- `docker-compose.yml`: PostgreSQL, migrations e API para desenvolvimento local.
- `.github/workflows/ci.yml`: integração contínua com PostgreSQL 16.

## Pré-requisitos

- Python 3.11 ou superior
- Node.js LTS e npm
- Git
- Docker Desktop (opcional no primeiro teste; recomendado para executar PostgreSQL de forma padronizada)

Consulte `docs/GUIA_INSTALACAO.md` e o documento separado de instalação entregue junto com este ZIP.

## Execução resumida

### Backend (Windows PowerShell)

```powershell
cd backend
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
uvicorn app.main:app --reload
```

API: http://127.0.0.1:8000  
Documentação interativa: http://127.0.0.1:8000/docs

### Frontend (outro terminal)

```powershell
cd frontend
npm install
npm run dev
```

O Vite mostrará o endereço local, normalmente http://localhost:5173.

### PostgreSQL + API com Docker

Na raiz do projeto:

```powershell
Copy-Item .env.example .env     # preencha as senhas no .env
docker compose up --build
```

O PostgreSQL fica disponível apenas em `127.0.0.1:5432` e a API na porta `8000`. As migrations rodam sozinhas (serviço `migrate`).
Nenhuma senha está no `docker-compose.yml`; a API conecta como `ii_app` (sem superusuário e sem `BYPASSRLS`).

## Primeiro teste

- Acesse `http://127.0.0.1:8000/health`.
- Acesse `http://127.0.0.1:8000/docs`.
- Abra o frontend e confira o painel inicial.
- O endpoint de saúde verifica apenas se a API está respondendo. Não comprova conexão com banco ou funcionamento de IA.

## Próximos incrementos planejados

1. Configuração e validação do ambiente.
2. Conexão real com PostgreSQL e migrações.
3. Autenticação e autorização.
4. Isolamento multiempresa no backend e no banco.
5. Cadastro de organizações, unidades e equipamentos.
6. Ingestão CSV/API com validação.
7. Alertas e detecção inicial de anomalias.

## Segurança

Não coloque senhas, tokens, chaves ou dados reais de empresas no Git. Use `.env` local e mantenha-o fora do versionamento. As senhas ficam só no `.env` (ignorado pelo Git).
