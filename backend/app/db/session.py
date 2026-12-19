"""Acesso ao PostgreSQL com SQLAlchemy 2.x.

Regras (ADR-002 e ADR-006):
* A API conecta SEMPRE como ``ii_app``. Superusuário, BYPASSRLS ou papéis administrativos são recusados.
* Cada transação de negócio fixa o contexto (organização e usuário) com ``set_config(..., true)``, que vale
  só até o fim da transação. Assim o contexto nunca vaza entre requisições que reutilizam a mesma conexão.
* Sem contexto, o RLS devolve zero linhas e rejeita gravações (falha fechada).
"""

from __future__ import annotations

from collections.abc import Iterator
from contextlib import contextmanager
from functools import lru_cache
from uuid import UUID

from sqlalchemy import Engine, create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session, sessionmaker

from app.core.config import settings

# Nomes OFICIAIS do contexto transacional (ADR-001). Não há outros nomes.
ORGANIZATION_GUC = "app.current_organization_id"
USER_GUC = "app.current_user_id"

# Papéis que nunca podem ser usados pela aplicação em runtime.
FORBIDDEN_RUNTIME_USERS = frozenset({"postgres", "ii_owner", "ii_migrator", "ii_definer", "ii_backup"})


class RuntimeRoleError(RuntimeError):
    """A conexão de runtime usa um papel com privilégios que o runtime não pode ter."""


def _check_runtime_url(url: str) -> None:
    if not url:
        raise RuntimeError("DATABASE_URL não configurada: defina a conexão do papel ii_app.")
    user = make_url(url).username or ""
    if user in FORBIDDEN_RUNTIME_USERS:
        raise RuntimeRoleError(f"O papel '{user}' não pode ser usado pela aplicação; use ii_app.")


def verify_runtime_role(engine: Engine) -> None:
    """Confere no banco que o usuário conectado não é superusuário nem tem BYPASSRLS."""
    with engine.connect() as conn:
        row = conn.execute(
            text("SELECT current_user AS name, rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user")
        ).one()
    if row.rolsuper or row.rolbypassrls:
        raise RuntimeRoleError(
            f"O papel '{row.name}' é superusuário ou tem BYPASSRLS; o RLS seria ignorado. Use ii_app."
        )


def create_runtime_engine(url: str | None = None, **kwargs) -> Engine:
    """Cria o engine de runtime após validar o usuário da URL."""
    url = url or settings.database_url
    _check_runtime_url(url)
    kwargs.setdefault("pool_size", settings.db_pool_size)
    kwargs.setdefault("max_overflow", settings.db_max_overflow)
    return create_engine(url, pool_pre_ping=True, **kwargs)


@lru_cache(maxsize=1)
def get_engine() -> Engine:
    engine = create_runtime_engine()
    verify_runtime_role(engine)
    return engine


@lru_cache(maxsize=1)
def get_session_factory() -> sessionmaker[Session]:
    return sessionmaker(bind=get_engine(), expire_on_commit=False, autoflush=False)


def set_context(session: Session, organization_id: UUID | str | None, user_id: UUID | str | None = None) -> None:
    """Fixa organização e usuário NA TRANSAÇÃO ATUAL (set_config com is_local = true)."""
    session.execute(
        text("SELECT set_config(:org_guc, :org, true), set_config(:user_guc, :usr, true)"),
        {
            "org_guc": ORGANIZATION_GUC,
            "org": str(organization_id) if organization_id else "",
            "user_guc": USER_GUC,
            "usr": str(user_id) if user_id else "",
        },
    )


@contextmanager
def tenant_session(
    organization_id: UUID | str | None,
    user_id: UUID | str | None = None,
    *,
    factory: sessionmaker[Session] | None = None,
) -> Iterator[Session]:
    """Sessão com uma única transação e contexto fixado.

    Confirma (commit) ao sair sem erro, desfaz (rollback) em caso de exceção e sempre fecha a conexão.
    ``organization_id=None`` abre a transação sem organização (útil para listar os vínculos do usuário).
    """
    factory = factory or get_session_factory()
    with factory() as session:
        with session.begin():
            set_context(session, organization_id, user_id)
            yield session


def get_db() -> Iterator[Session]:
    """Dependência FastAPI SEM contexto de organização (falha fechada: nenhuma linha de tenant é visível).

    Endpoints de negócio usarão a dependência com organização, criada na etapa de autenticação
    a partir de ``tenant_session``.
    """
    with get_session_factory()() as session:
        with session.begin():
            set_context(session, None, None)
            yield session
