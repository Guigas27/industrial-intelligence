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
pytest
```

## 6. Docker Compose

Na raiz do repositório:

```powershell
docker compose up --build
```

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
A interface e a API são bases demonstrativas. A API ainda não utiliza o PostgreSQL, apesar de o serviço estar preparado no Compose. A conexão e as migrações serão implementadas no próximo incremento.
