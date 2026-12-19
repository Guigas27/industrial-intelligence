"""Ambiente do Alembic.

* Conecta com o papel ``ii_migrator`` (DATABASE_URL_MIGRATOR). A API nunca usa esta conexão.
* Executa ``SET ROLE ii_owner`` para que todos os objetos criados pertençam ao dono (ADR-006).
* Migrations usam SQL explícito (RLS, políticas, funções, triggers e grants); não há autogeração.
"""

import os

from alembic import context
from sqlalchemy import create_engine, text

config = context.config


def _url() -> str:
    url = os.environ.get("DATABASE_URL_MIGRATOR", "")
    if not url:
        raise RuntimeError("Defina DATABASE_URL_MIGRATOR (papel ii_migrator).")
    return url


def run_migrations_offline() -> None:
    context.configure(url=_url(), literal_binds=True, dialect_opts={"paramstyle": "named"})
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    engine = create_engine(_url())
    with engine.connect() as connection:
        connection.execute(text("SET ROLE ii_owner"))
        connection.commit()  # encerra a transação implícita; o Alembic abre as próprias (uma por migration)
        context.configure(connection=connection, target_metadata=None, transaction_per_migration=True)
        with context.begin_transaction():
            context.run_migrations()
    engine.dispose()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
