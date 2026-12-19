"""Provisiona um banco PostgreSQL 16 NOVO por execução: papéis -> migrations -> dados de duas organizações.

A aplicação (fixtures ``app_engine``/``tenant_session``) conecta como ``ii_app`` — nunca como superusuário.
O superusuário (TEST_DATABASE_ADMIN_URL) é usado somente para criar o banco, os papéis e semear dados.
"""

from __future__ import annotations

import os
import secrets
import subprocess
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL, make_url
from sqlalchemy.orm import sessionmaker

BACKEND = Path(__file__).resolve().parents[2]
ROLES_SQL = BACKEND.parent / "infrastructure" / "postgres" / "roles.sql"
ADMIN_URL = os.environ.get("TEST_DATABASE_ADMIN_URL", "postgresql+psycopg://postgres@127.0.0.1:5432/postgres")


def _url_for(base: URL, user: str, password: str, database: str) -> URL:
    return base.set(username=user, password=password, database=database)


@pytest.fixture(scope="session")
def db_env():
    base = make_url(ADMIN_URL)
    name = f"ii_test_{secrets.token_hex(4)}"
    passwords = {r: secrets.token_hex(12) for r in ("migrator", "app", "worker", "backup")}
    admin_engine = create_engine(base.set(database="postgres"), isolation_level="AUTOCOMMIT")
    try:
        with admin_engine.connect() as conn:
            conn.execute(text(f'CREATE DATABASE "{name}"'))
    except Exception as exc:  # noqa: BLE001
        admin_engine.dispose()
        msg = f"PostgreSQL indisponível em TEST_DATABASE_ADMIN_URL: {type(exc).__name__}"
        if os.environ.get("REQUIRE_POSTGRES") == "1":  # no CI, ausência do banco é FALHA, nunca "skip"
            pytest.fail(msg)
        pytest.skip(msg)

    libpq = base.set(drivername="postgresql", database=name).render_as_string(hide_password=False)
    subprocess.run(
        ["psql", "-v", "ON_ERROR_STOP=1", "-q", libpq,
         "-v", "owner_password=", "-v", f"migrator_password={passwords['migrator']}",
         "-v", f"app_password={passwords['app']}", "-v", f"worker_password={passwords['worker']}",
         "-v", f"backup_password={passwords['backup']}", "-f", str(ROLES_SQL)],
        check=True, capture_output=True, text=True,
    )

    migrator_url = _url_for(base, "ii_migrator", passwords["migrator"], name).render_as_string(hide_password=False)
    os.environ["DATABASE_URL_MIGRATOR"] = migrator_url
    cfg = Config(str(BACKEND / "alembic.ini"))
    cfg.set_main_option("script_location", str(BACKEND / "migrations"))
    command.upgrade(cfg, "head")

    env = {
        "name": name, "base": base, "passwords": passwords, "alembic_cfg": cfg,
        "admin_url": base.set(database=name),
        "app_url": _url_for(base, "ii_app", passwords["app"], name),
        "worker_url": _url_for(base, "ii_worker", passwords["worker"], name),
        "migrator_url": make_url(migrator_url),
    }
    yield env
    with admin_engine.connect() as conn:
        conn.execute(text(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)'))
    admin_engine.dispose()


@pytest.fixture(scope="session")
def admin_engine(db_env):
    """Superusuário: APENAS para semear dados e inspecionar o catálogo."""
    engine = create_engine(db_env["admin_url"])
    yield engine
    engine.dispose()


@pytest.fixture(scope="session")
def app_engine(db_env):
    """Conexão de runtime (ii_app). pool_size=1 força a reutilização da MESMA conexão entre sessões."""
    engine = create_engine(db_env["app_url"], pool_size=1, max_overflow=0)
    yield engine
    engine.dispose()


@pytest.fixture(scope="session")
def factory(app_engine):
    return sessionmaker(bind=app_engine, expire_on_commit=False, autoflush=False)


@pytest.fixture(scope="session")
def data(admin_engine):
    """Duas organizações fictícias (A e B) e três usuários: só A, A e B, só B."""
    ids: dict[str, str] = {}
    with admin_engine.begin() as c:
        def one(sql, **p):
            return str(c.execute(text(sql), p).scalar_one())

        for k, name, tax in (("A", "Organização A", "00.000.000/0001-0A"), ("B", "Organização B", "00.000.000/0001-0B")):
            ids[f"org_{k}"] = one(
                "INSERT INTO organizations (name, legal_name, tax_identifier) VALUES (:n, :n, :t) RETURNING id",
                n=name, t=tax)
        for k, email in (("a", "a@exemplo.test"), ("ab", "ab@exemplo.test"), ("b", "b@exemplo.test")):
            ids[f"user_{k}"] = one(
                "INSERT INTO users (full_name, email, password_hash) VALUES (:n, :e, 'hash-ficticio') RETURNING id",
                n=f"Usuário {k}", e=email)
        for org, user, role, status in (("A", "a", "owner", "active"), ("A", "ab", "manager", "active"),
                                        ("B", "ab", "analyst", "active"), ("B", "b", "owner", "active")):
            c.execute(text("INSERT INTO organization_memberships (organization_id, user_id, role, status) "
                           "VALUES (:o, :u, :r, :s)"), {"o": ids[f"org_{org}"], "u": ids[f"user_{user}"], "r": role, "s": status})
        for k in ("A", "B"):
            org = ids[f"org_{k}"]
            unit = one("INSERT INTO industrial_units (organization_id, name, code) VALUES (:o, :n, 'PLT-01') RETURNING id",
                       o=org, n=f"Planta {k}")
            area = one("INSERT INTO industrial_areas (organization_id, unit_id, name, code) VALUES (:o, :u, :n, 'AR-01') RETURNING id",
                       o=org, u=unit, n=f"Área {k}")
            ids[f"equip_{k}"] = one(
                "INSERT INTO equipment (organization_id, area_id, name, asset_tag, equipment_type) "
                "VALUES (:o, :a, :n, 'EQ-001', 'bomba') RETURNING id", o=org, a=area, n=f"Bomba {k}")
            ids[f"area_{k}"] = area
    return ids
