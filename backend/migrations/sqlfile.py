"""Executa arquivos SQL de migrations/sql/ (SQL explícito, sem autogeração)."""

from pathlib import Path

from alembic import op

SQL_DIR = Path(__file__).resolve().parent / "sql"


def run_sql_file(name: str) -> None:
    sql = (SQL_DIR / name).read_text(encoding="utf-8")
    # Cursor do driver SEM parâmetros: o psycopg aceita vários comandos e não interpreta '%' (ex.: format('%I')).
    cursor = op.get_bind().connection.cursor()
    try:
        cursor.execute(sql)
    finally:
        cursor.close()
