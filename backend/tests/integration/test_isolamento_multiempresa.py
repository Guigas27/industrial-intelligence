"""T-001 — isolamento multiempresa em PostgreSQL real, com a aplicação conectada como ii_app.

Cenários: 1) A lê o que é seu; 2) A não lê B; 3) A não altera B; 4) A não exclui B;
5) referência cruzada rejeitada; 6) troca de organização respeita vínculos;
7) contexto não vaza entre sessões; 8) ii_app não ignora o RLS.
"""

from __future__ import annotations

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.exc import DBAPIError, IntegrityError, ProgrammingError
from sqlalchemy.orm import sessionmaker

from app.db.session import tenant_session
from app.db.tenancy import get_active_membership

pytestmark = [pytest.mark.integration, pytest.mark.isolation]


def A(data, factory):  # sessão com contexto da organização A
    return tenant_session(data["org_A"], data["user_a"], factory=factory)


# ---------------------------------------------------------------- 1 e 2: leitura
def test_1_org_a_consulta_seus_proprios_equipamentos(data, factory):
    with A(data, factory) as s:
        rows = s.execute(text("SELECT id, name FROM equipment")).all()
    assert [str(r.id) for r in rows] == [data["equip_A"]]
    assert rows[0].name == "Bomba A"


def test_2_org_a_nao_consulta_equipamentos_da_b(data, factory):
    with A(data, factory) as s:
        by_id = s.execute(text("SELECT 1 FROM equipment WHERE id = :i"), {"i": data["equip_B"]}).first()
        by_org = s.execute(text("SELECT 1 FROM equipment WHERE organization_id = :o"), {"o": data["org_B"]}).first()
        total = s.execute(text("SELECT count(*) FROM equipment")).scalar_one()
        orgs = s.execute(text("SELECT count(*) FROM organizations WHERE id = :o"), {"o": data["org_B"]}).scalar_one()
    assert by_id is None and by_org is None
    assert total == 1
    assert orgs == 0  # a própria linha da organização B também é invisível (usuário "a" não tem vínculo com B)


# ---------------------------------------------------------------- 3: alteração
def test_3_org_a_nao_altera_registros_da_b(data, factory, admin_engine):
    with A(data, factory) as s:
        r = s.execute(text("UPDATE equipment SET name = 'invadido' WHERE id = :i"), {"i": data["equip_B"]})
        assert r.rowcount == 0
    with admin_engine.connect() as c:
        assert c.execute(text("SELECT name FROM equipment WHERE id = :i"), {"i": data["equip_B"]}).scalar_one() == "Bomba B"


def test_3b_org_a_nao_move_nem_cria_registro_em_outra_organizacao(data, factory):
    # Mover linha própria para a B: WITH CHECK rejeita.
    with pytest.raises(DBAPIError):
        with A(data, factory) as s:
            s.execute(text("UPDATE equipment SET organization_id = :o WHERE id = :i"),
                      {"o": data["org_B"], "i": data["equip_A"]})
    # Inserir já em nome da B: rejeitado.
    with pytest.raises(DBAPIError):
        with A(data, factory) as s:
            s.execute(text("INSERT INTO industrial_units (organization_id, name, code) VALUES (:o, 'x', 'X-1')"),
                      {"o": data["org_B"]})


# ---------------------------------------------------------------- 4: exclusão
def test_4_org_a_nao_exclui_registros_da_b(data, factory, admin_engine, db_env):
    # (a) ii_app não tem DELETE em tabelas de negócio: a exclusão é lógica.
    with pytest.raises(ProgrammingError):
        with A(data, factory) as s:
            s.execute(text("DELETE FROM equipment WHERE id = :i"), {"i": data["equip_B"]})
    # (b) Mesmo se um papel tivesse DELETE, o RLS impediria. Prova com um papel de sonda só neste teste.
    with admin_engine.begin() as c:
        c.execute(text("DROP ROLE IF EXISTS ii_probe_delete"))
        c.execute(text("CREATE ROLE ii_probe_delete LOGIN PASSWORD 'sonda' NOSUPERUSER NOBYPASSRLS"))
        c.execute(text(f'GRANT CONNECT ON DATABASE "{db_env["name"]}" TO ii_probe_delete'))
        c.execute(text("GRANT USAGE ON SCHEMA public TO ii_probe_delete"))
        c.execute(text("GRANT SELECT, DELETE ON equipment TO ii_probe_delete"))
        c.execute(text("GRANT EXECUTE ON FUNCTION app_current_organization_id() TO ii_probe_delete"))
    probe = create_engine(db_env["app_url"].set(username="ii_probe_delete", password="sonda"))
    try:
        sess = sessionmaker(bind=probe, expire_on_commit=False)
        with tenant_session(data["org_A"], data["user_a"], factory=sess) as s:
            assert s.execute(text("DELETE FROM equipment WHERE id = :i"), {"i": data["equip_B"]}).rowcount == 0
    finally:
        probe.dispose()
        with admin_engine.begin() as c:
            c.execute(text("DROP OWNED BY ii_probe_delete"))
            c.execute(text("DROP ROLE ii_probe_delete"))
    with admin_engine.connect() as c:
        assert c.execute(text("SELECT count(*) FROM equipment WHERE id = :i"), {"i": data["equip_B"]}).scalar_one() == 1


# ---------------------------------------------------------------- 5: referência cruzada
def test_5_referencia_a_equipamento_da_b_nao_vale_em_operacao_da_a(data, factory):
    insert = text("INSERT INTO occurrences (organization_id, equipment_id, reported_by, title, occurred_at) "
                  "VALUES (:org, :eq, :usr, 'Vazamento', now())")
    # (a) em nome da A apontando para equipamento da B: a FK composta (equipment_id, organization_id) rejeita.
    with pytest.raises(IntegrityError):
        with A(data, factory) as s:
            s.execute(insert, {"org": data["org_A"], "eq": data["equip_B"], "usr": data["user_a"]})
    # (b) em nome da B, estando no contexto da A: o RLS rejeita.
    with pytest.raises(DBAPIError):
        with A(data, factory) as s:
            s.execute(insert, {"org": data["org_B"], "eq": data["equip_B"], "usr": data["user_a"]})
    # (c) referência legítima (equipamento da própria A) funciona.
    with A(data, factory) as s:
        s.execute(insert, {"org": data["org_A"], "eq": data["equip_A"], "usr": data["user_a"]})
        assert s.execute(text("SELECT count(*) FROM occurrences")).scalar_one() == 1
        s.rollback()


# ---------------------------------------------------------------- 6: troca de organização
def test_6_troca_de_organizacao_respeita_os_vinculos(data, factory, admin_engine):
    assert get_active_membership(data["user_ab"], data["org_A"], factory=factory) == "manager"
    assert get_active_membership(data["user_ab"], data["org_B"], factory=factory) == "analyst"
    assert get_active_membership(data["user_a"], data["org_A"], factory=factory) == "owner"
    assert get_active_membership(data["user_a"], data["org_B"], factory=factory) is None  # sem vínculo com B
    assert get_active_membership(data["user_b"], data["org_A"], factory=factory) is None

    # Vínculo suspenso ou organização inativa deixam de valer na revalidação seguinte.
    with admin_engine.begin() as c:
        c.execute(text("UPDATE organization_memberships SET status = 'suspended' WHERE user_id = :u AND organization_id = :o"),
                  {"u": data["user_ab"], "o": data["org_B"]})
    try:
        assert get_active_membership(data["user_ab"], data["org_B"], factory=factory) is None
        with tenant_session(None, data["user_ab"], factory=factory) as s:  # e a linha da organização B some do seletor
            assert {str(r.id) for r in s.execute(text("SELECT id FROM organizations"))} == {data["org_A"]}
    finally:
        with admin_engine.begin() as c:
            c.execute(text("UPDATE organization_memberships SET status = 'active' WHERE user_id = :u AND organization_id = :o"),
                      {"u": data["user_ab"], "o": data["org_B"]})

    # O mesmo usuário alterna entre A e B e enxerga somente os dados da organização ativa.
    for org, esperado in (("org_A", "Bomba A"), ("org_B", "Bomba B")):
        with tenant_session(data[org], data["user_ab"], factory=factory) as s:
            assert s.execute(text("SELECT name FROM equipment")).scalar_one() == esperado


# ---------------------------------------------------------------- 7: vazamento de contexto
def test_7_contexto_nao_vaza_entre_sessoes(data, factory, app_engine):
    with A(data, factory) as s:
        pid_a = s.execute(text("SELECT pg_backend_pid()")).scalar_one()
        assert s.execute(text("SELECT count(*) FROM equipment")).scalar_one() == 1

    # Mesma conexão física do pool (pool_size=1), nova transação SEM contexto: zero linhas.
    with factory() as s, s.begin():
        pid_b = s.execute(text("SELECT pg_backend_pid()")).scalar_one()
        assert s.execute(text("SELECT app_current_organization_id() IS NULL")).scalar_one() is True
        assert s.execute(text("SELECT app_current_user_id() IS NULL")).scalar_one() is True
        assert s.execute(text("SELECT count(*) FROM equipment")).scalar_one() == 0
    assert pid_a == pid_b, "o teste só vale se a conexão for reutilizada"

    # Após erro (rollback), o contexto também não permanece.
    with pytest.raises(RuntimeError):
        with A(data, factory) as s:
            raise RuntimeError("falha de negócio")
    with factory() as s, s.begin():
        assert s.execute(text("SELECT count(*) FROM equipment")).scalar_one() == 0

    # Sessões em organizações diferentes, em sequência, na mesma conexão: cada uma vê só a sua.
    with tenant_session(data["org_B"], data["user_b"], factory=factory) as s:
        assert [r.name for r in s.execute(text("SELECT name FROM equipment"))] == ["Bomba B"]
    with A(data, factory) as s:
        assert [r.name for r in s.execute(text("SELECT name FROM equipment"))] == ["Bomba A"]


# ---------------------------------------------------------------- 8: ii_app não ignora o RLS
def test_8_ii_app_nao_ignora_rls(data, factory, admin_engine):
    with admin_engine.connect() as c:
        flags = {r.rolname: (r.rolsuper, r.rolbypassrls, r.rolcanlogin) for r in c.execute(text(
            "SELECT rolname, rolsuper, rolbypassrls, rolcanlogin FROM pg_roles WHERE rolname LIKE 'ii\\_%'"))}
    for role in ("ii_owner", "ii_migrator", "ii_app", "ii_worker", "ii_definer"):
        assert flags[role][0] is False and flags[role][1] is False, role
    assert flags["ii_app"][2] is True and flags["ii_worker"][2] is True
    assert flags["ii_owner"][2] is False and flags["ii_definer"][2] is False  # papéis internos: sem login
    assert flags["ii_backup"] == (False, True, True)  # único com BYPASSRLS (pg_dump); nunca usado pela aplicação

    with A(data, factory) as s:
        assert s.execute(text("SELECT rolsuper OR rolbypassrls FROM pg_roles WHERE rolname = current_user")).scalar_one() is False
    # Desligar o RLS na sessão não ajuda: o PostgreSQL falha em vez de devolver linhas.
    with pytest.raises(DBAPIError):
        with A(data, factory) as s:
            s.execute(text("SET LOCAL row_security = off"))
            s.execute(text("SELECT * FROM equipment")).all()
    # Não consegue assumir papéis privilegiados nem alterar a própria estrutura.
    for stmt in ("SET ROLE ii_owner", "SET ROLE postgres", "SET ROLE ii_backup",
                 "ALTER TABLE equipment DISABLE ROW LEVEL SECURITY", "DROP POLICY tenant_isolation ON equipment",
                 "CREATE TABLE intruso (id int)"):
        with pytest.raises(DBAPIError):
            with A(data, factory) as s:
                s.execute(text(stmt))
