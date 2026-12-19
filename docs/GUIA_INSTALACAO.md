# Guia de instalação — Industrial Intelligence

Este guia acompanha o repositório. Consulte também o documento Word separado, que contém instruções detalhadas para Windows, Git e GitHub.

## 1. Ferramentas

- Python 3.11+
- Node.js LTS (inclui npm)
- Git
- Visual Studio Code
- Docker Desktop (opcional para o primeiro teste; recomendado para PostgreSQL local)

## 2. Verificar instalações

No PowerShell:

```powershell
py --version
node --version
npm --version
git --version
docker --version
docker compose version
```

Se algum comando não for reconhecido, a ferramenta pode não estar instalada ou não estar no PATH. Feche e reabra o terminal após instalar.

## 3. Backend

```powershell
cd backend
py -3 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
pip install -r requirements.txt
uvicorn app.main:app --reload
```

Se o PowerShell bloquear a ativação, consulte a seção de solução de problemas do guia Word. Como alternativa, use `.\.venv\Scripts\python.exe -m pip install -r requirements.txt` e `.\.venv\Scripts\python.exe -m uvicorn app.main:app --reload` sem ativar o ambiente.

## 4. Frontend

Em outro terminal, na raiz do repositório:

```powershell
cd frontend
npm install
npm run dev
```

## 5. Testes do backend

Com o ambiente virtual ativado, dentro de `backend`:

```powershell
pip install -r requirements-dev.txt
pytest -m "not integration"      # testes sem banco
```

Os testes de integração e de isolamento multiempresa usam um PostgreSQL 16 real. Eles criam e apagam um banco
temporário próprio, por isso precisam de uma conexão de superusuário **apenas para o teste**:

```powershell
$env:TEST_DATABASE_ADMIN_URL = "postgresql+psycopg://SUPERUSUARIO:SENHA@127.0.0.1:5432/postgres"
pytest -m integration
```

É necessário ter o cliente `psql` no PATH. Sem a variável, esses testes são ignorados (no CI a ausência do banco é falha).

## 6. Docker Compose

Na raiz do repositório, **primeiro crie o arquivo `.env`** com as senhas (nenhuma senha fica no Compose):

```powershell
Copy-Item .env.example .env
# edite o .env e preencha todas as senhas (apenas letras e números; use valores longos e aleatórios)
docker compose up --build
```

O Compose sobe três serviços: `db` (PostgreSQL 16; cria os papéis `ii_*` na primeira inicialização),
`migrate` (executa `alembic upgrade head` com o papel `ii_migrator` e termina) e `backend` (API, conectada como `ii_app`).
Se você mudar senhas no `.env` depois que o volume já existe, apague o volume (`docker compose down -v`) para recriar os papéis.

Para parar:

```powershell
docker compose down
```

Para parar e apagar também os dados locais do volume do banco (ação destrutiva):

```powershell
docker compose down -v
```

Não execute o último comando se quiser preservar os dados de teste.

## 7. Endereços locais

- Frontend: http://127.0.0.1:5173
- API: http://127.0.0.1:8000
- Swagger: http://127.0.0.1:8000/docs
- Health check: http://127.0.0.1:8000/health

## 8. Observação
A interface e a API ainda são bases demonstrativas. A fundação do banco (papéis, esquema, RLS e migrations) está
implementada e testada; os endpoints de negócio, a autenticação e o CRUD vêm nas próximas etapas.
As decisões estão em `docs/adr/` (propostas pendentes de aprovação).
