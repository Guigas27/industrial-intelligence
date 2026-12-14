\"\"\"Ponto de entrada para a futura configuração de sessão SQLAlchemy.

A conexão com o banco será implementada no próximo incremento, acompanhada
de testes, migrações e tratamento seguro das credenciais.
\"\"\"

from app.core.config import settings

DATABASE_URL = settings.database_url
