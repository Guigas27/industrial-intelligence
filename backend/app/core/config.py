from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_env: str = "development"

    # Conexão de RUNTIME da API: sempre o papel ii_app (sem superusuário, sem BYPASSRLS, sem DDL).
    # Vazia por padrão: sem configuração explícita a aplicação sobe, mas não acessa o banco.
    database_url: str = ""

    # Conexão exclusiva das migrations (papel ii_migrator). Lida só pelo Alembic; nunca pela API.
    database_url_migrator: str = ""

    db_pool_size: int = 5
    db_max_overflow: int = 5

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )


settings = Settings()
