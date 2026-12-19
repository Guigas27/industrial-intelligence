"""Testes sem banco: guarda do papel de runtime e compilação do módulo de sessão (INF-02)."""

import py_compile
from pathlib import Path

import pytest

from app.db.session import RuntimeRoleError, create_runtime_engine

ROOT = Path(__file__).resolve().parents[2]


def test_session_py_compila():
    py_compile.compile(str(ROOT / "backend/app/db/session.py"), doraise=True)


@pytest.mark.parametrize("user", ["postgres", "ii_owner", "ii_migrator", "ii_definer", "ii_backup"])
def test_runtime_recusa_papeis_administrativos(user):
    with pytest.raises(RuntimeRoleError):
        create_runtime_engine(f"postgresql+psycopg://{user}:x@localhost/db")


def test_runtime_exige_url_configurada():
    with pytest.raises(RuntimeError):
        create_runtime_engine("")


def test_runtime_aceita_ii_app():
    engine = create_runtime_engine("postgresql+psycopg://ii_app:x@localhost/db")  # não conecta até o primeiro uso
    assert engine.url.username == "ii_app"
    engine.dispose()
