# Industrial Intelligence

Plataforma SaaS B2B para organização, monitoramento e análise de operações industriais.

> **Estado atual:** fundação inicial do repositório. Este pacote contém uma API de demonstração, uma interface inicial e configurações de desenvolvimento. Ainda não implementa autenticação real, persistência no PostgreSQL, ingestão industrial completa ou modelos de IA em produção.

## Estrutura

- `backend/`: API Python com FastAPI.
- `frontend/`: aplicação web React + TypeScript + Vite.
- `docs/`: documentação técnica inicial.
- `infrastructure/`: arquivos de apoio à infraestrutura.
- `docker-compose.yml`: PostgreSQL e API para desenvolvimento local.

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
docker compose up --build
```

O serviço PostgreSQL ficará disponível localmente na porta `5432`, e a API na porta `8000`. O banco será inicializado com as credenciais exclusivamente locais definidas no `docker-compose.yml`; altere-as antes de qualquer uso compartilhado.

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

Não coloque senhas, tokens, chaves ou dados reais de empresas no Git. Use `.env` local e mantenha-o fora do versionamento. Os valores do Docker Compose são apenas para desenvolvimento local.
