"""O Compose não pode conter senha literal nem expor a aplicação com credencial administrativa (INF-01)."""

from pathlib import Path

import yaml

COMPOSE = yaml.safe_load((Path(__file__).resolve().parents[2] / "docker-compose.yml").read_text(encoding="utf-8"))


def test_nenhuma_senha_literal():
    for nome, svc in COMPOSE["services"].items():
        env = svc.get("environment", {}) or {}
        for chave, valor in env.items():
            if "PASSWORD" in chave.upper() or "DATABASE_URL" in chave.upper():
                assert "${" in str(valor), f"{nome}.{chave} contém valor literal"


def test_aplicacao_conecta_como_ii_app_e_migrations_como_ii_migrator():
    assert "ii_app:" in COMPOSE["services"]["backend"]["environment"]["DATABASE_URL"]
    migrate_env = COMPOSE["services"]["migrate"]["environment"]
    assert "ii_migrator:" in migrate_env["DATABASE_URL_MIGRATOR"]
    assert "DATABASE_URL" not in COMPOSE["services"]["migrate"]["environment"]  # migrate não recebe a conexão de runtime


def test_superusuario_so_existe_no_servico_db():
    for nome in ("backend", "migrate"):
        texto = str(COMPOSE["services"][nome])
        assert "POSTGRES_ADMIN" not in texto and "postgres:" not in texto, nome


def test_banco_nao_e_publicado_para_toda_a_rede():
    for porta in COMPOSE["services"]["db"].get("ports", []):
        assert str(porta).startswith("127.0.0.1:")
