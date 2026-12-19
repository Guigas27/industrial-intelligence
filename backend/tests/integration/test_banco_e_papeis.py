"""T-001 — esquema, RLS e privilégios verificados no catálogo do PostgreSQL 16."""

from __future__ import annotations

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.exc import DBAPIError, ProgrammingError

from app.db.session import ORGANIZATION_GUC, USER_GUC, tenant_session

pytestmark = pytest.mark.integration


def test_postgresql_16(admin_engine):
    with admin_engine.connect() as c:
        assert c.execute(text("SHOW server_version_num")).scalar_one().startswith("16")


def test_esquema_oficial_tem_17_tabelas(admin_engine):
    with admin_engine.connect() as c:
        n = c.execute(text("SELECT count(*) FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'alembic_version'")).scalar_one()
    assert n == 17


def test_rls_enable_e_force_em_todas_as_tabelas_com_organizacao(admin_engine):
    with admin_engine.connect() as c:
        com_org = {r[0] for r in c.execute(text(
            "SELECT table_name FROM information_schema.columns WHERE table_schema = 'public' AND column_name = 'organization_id'"))}
        flags = {r.relname: (r.relrowsecurity, r.relforcerowsecurity) for r in c.execute(text(
            "SELECT relname, relrowsecurity, relforcerowsecurity FROM pg_class WHERE relkind = 'r' AND relnamespace = 'public'::regnamespace"))}
        sem_politica = [r[0] for r in c.execute(text(
            "SELECT c.relname FROM pg_class c WHERE c.relkind = 'r' AND c.relnamespace = 'public'::regnamespace AND c.relrowsecurity "
            "AND NOT EXISTS (SELECT 1 FROM pg_policy p WHERE p.polrelid = c.oid)"))]
    assert len(com_org) == 15
    for t in com_org | {"organizations", "users"}:
        assert flags[t] == (True, True), f"RLS não está ENABLE+FORCE em {t}"
    assert sem_politica == []


def test_nomes_oficiais_do_contexto_sao_os_lidos_pelas_politicas(admin_engine):
    assert ORGANIZATION_GUC == "app.current_organization_id" and USER_GUC == "app.current_user_id"
    with admin_engine.connect() as c:
        src = c.execute(text("SELECT pg_get_functiondef('app_current_organization_id()'::regprocedure)")).scalar_one()
        src2 = c.execute(text("SELECT pg_get_functiondef('app_current_user_id()'::regprocedure)")).scalar_one()
    assert ORGANIZATION_GUC in src and USER_GUC in src2


def test_sem_contexto_nada_e_visivel_nem_gravavel(data, factory):
    with factory() as s, s.begin():
        for t in ("equipment", "industrial_units", "organization_memberships", "organizations", "users", "audit_logs"):
            assert s.execute(text(f"SELECT count(*) FROM {t}")).scalar_one() == 0, t
    with pytest.raises(DBAPIError):
        with factory() as s, s.begin():
            s.execute(text("INSERT INTO industrial_units (organization_id, name, code) VALUES (:o, 'x', 'X')"), {"o": data["org_A"]})


def test_ii_app_nao_le_password_hash(data, factory):
    with pytest.raises(ProgrammingError):
        with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
            s.execute(text("SELECT password_hash FROM users"))
    with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
        emails = {r.email for r in s.execute(text("SELECT email FROM users"))}
    assert emails == {"a@exemplo.test", "ab@exemplo.test"}  # a si mesmo e aos membros da organização ativa; b não aparece


def test_funcao_definer_de_login_tem_permissoes_restritas(data, factory, db_env, admin_engine):
    with tenant_session(None, None, factory=factory) as s:
        row = s.execute(text("SELECT * FROM auth_lookup_user('A@Exemplo.test')")).one()
    assert str(row.id) == data["user_a"] and row.password_hash == "hash-ficticio"
    with admin_engine.connect() as c:
        f = c.execute(text("SELECT pg_get_userbyid(proowner) AS dono, prosecdef, proconfig, proacl::text[] AS acl "
                           "FROM pg_proc WHERE proname = 'auth_lookup_user'")).one()
    assert f.dono == "ii_definer" and f.prosecdef is True
    assert any("search_path" in cfg for cfg in f.proconfig)
    assert not any(entry.startswith("=") for entry in f.acl)  # entrada sem nome = PUBLIC: não pode existir
    assert {e.split("=")[0] for e in f.acl} == {"ii_definer", "ii_app"}
    worker = create_engine(db_env["worker_url"])
    try:
        with pytest.raises(ProgrammingError):
            with worker.begin() as c:
                c.execute(text("SELECT * FROM auth_lookup_user('a@exemplo.test')"))
    finally:
        worker.dispose()


def test_auditoria_e_somente_insercao(data, factory):
    with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
        s.execute(text("INSERT INTO audit_logs (organization_id, actor_user_id, action, entity_type) VALUES (:o, :u, 'equipment.viewed', 'equipment')"),
                  {"o": data["org_A"], "u": data["user_a"]})
    with tenant_session(None, None, factory=factory) as s:   # evento sem organização (ADR-005)
        s.execute(text("INSERT INTO audit_logs (organization_id, action, outcome, entity_type) VALUES (NULL, 'auth.login_failed', 'denied', 'user')"))
    with pytest.raises(DBAPIError):  # organização diferente da ativa
        with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
            s.execute(text("INSERT INTO audit_logs (organization_id, action, entity_type) VALUES (:o, 'x.y', 'x')"), {"o": data["org_B"]})
    with pytest.raises(DBAPIError):
        with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
            s.execute(text("INSERT INTO audit_logs (organization_id, action, outcome, entity_type) VALUES (:o, 'x.y', 'talvez', 'x')"), {"o": data["org_A"]})
    for stmt in ("UPDATE audit_logs SET action = 'adulterado'", "DELETE FROM audit_logs", "TRUNCATE audit_logs"):
        with pytest.raises(DBAPIError):
            with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:
                s.execute(text(stmt))
    with tenant_session(data["org_A"], data["user_a"], factory=factory) as s:  # leitura só da própria organização
        assert [r.action for r in s.execute(text("SELECT action FROM audit_logs"))] == ["equipment.viewed"]


def test_migrator_e_dono_dos_objetos_mas_nao_ignora_rls(db_env):
    eng = create_engine(db_env["migrator_url"])
    try:
        with eng.begin() as c:
            c.execute(text("SET ROLE ii_owner"))
            assert c.execute(text("SELECT count(*) FROM equipment")).scalar_one() == 0  # FORCE RLS vale para o dono
    finally:
        eng.dispose()


def test_migrations_sobem_descem_e_sobem_de_novo(db_env, admin_engine):
    from alembic import command
    cfg = db_env["alembic_cfg"]
    # banco temporário próprio, para não destruir os dados dos demais testes
    import os
    import secrets
    name = f"ii_mig_{secrets.token_hex(3)}"
    base = db_env["base"]
    root = create_engine(base.set(database="postgres"), isolation_level="AUTOCOMMIT")
    with root.connect() as c:
        c.execute(text(f'CREATE DATABASE "{name}"'))
    import subprocess
    p = db_env["passwords"]
    subprocess.run(["psql", "-v", "ON_ERROR_STOP=1", "-q", base.set(drivername="postgresql", database=name).render_as_string(hide_password=False),
                    "-v", "owner_password=", "-v", f"migrator_password={p['migrator']}", "-v", f"app_password={p['app']}",
                    "-v", f"worker_password={p['worker']}", "-v", f"backup_password={p['backup']}",
                    "-f", str(__import__('pathlib').Path(__file__).resolve().parents[3] / "infrastructure/postgres/roles.sql")],
                   check=True, capture_output=True)
    previous = os.environ["DATABASE_URL_MIGRATOR"]
    os.environ["DATABASE_URL_MIGRATOR"] = db_env["migrator_url"].set(database=name).render_as_string(hide_password=False)
    probe = create_engine(base.set(database=name))
    count = text("SELECT count(*) FROM pg_tables WHERE schemaname = 'public' AND tablename <> 'alembic_version'")
    try:
        command.upgrade(cfg, "head")
        with probe.connect() as c:
            assert c.execute(count).scalar_one() == 17
        command.downgrade(cfg, "base")
        with probe.connect() as c:
            assert c.execute(count).scalar_one() == 0
        command.upgrade(cfg, "head")
        with probe.connect() as c:
            assert c.execute(count).scalar_one() == 17
    finally:
        os.environ["DATABASE_URL_MIGRATOR"] = previous
        probe.dispose()
        with root.connect() as c:
            c.execute(text(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)'))
        root.dispose()
