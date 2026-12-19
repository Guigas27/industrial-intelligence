-- =============================================================================
-- Industrial Intelligence — Papéis do PostgreSQL (ADR-006)
--
-- Executar COMO SUPERUSUÁRIO, uma vez por banco/ambiente, ANTES das migrations:
--   psql -v ON_ERROR_STOP=1 -d <banco> \
--        -v owner_password=... -v migrator_password=... -v app_password=... \
--        -v worker_password=... -v backup_password=... -f roles.sql
-- (o Docker Compose chama este arquivo por infrastructure/postgres/init/01-roles.sh)
--
-- Idempotente: pode ser reexecutado; senhas são redefinidas a cada execução.
-- Os papéis são globais no cluster; privilégios sobre objetos ficam na migration 0002.
-- =============================================================================
\set ON_ERROR_STOP on

-- ---- criação (somente se não existir) ---------------------------------------
SELECT 'CREATE ROLE ii_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_owner') \gexec
SELECT 'CREATE ROLE ii_definer NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_definer') \gexec
SELECT 'CREATE ROLE ii_migrator LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_migrator') \gexec
SELECT 'CREATE ROLE ii_app LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_app') \gexec
SELECT 'CREATE ROLE ii_worker LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_worker') \gexec
SELECT 'CREATE ROLE ii_backup LOGIN NOSUPERUSER BYPASSRLS NOCREATEDB NOCREATEROLE'
 WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ii_backup') \gexec

-- ---- atributos e senhas (reaplicados sempre) --------------------------------
ALTER ROLE ii_owner    NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
ALTER ROLE ii_definer  NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
ALTER ROLE ii_migrator LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
ALTER ROLE ii_app      LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
ALTER ROLE ii_worker   LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
ALTER ROLE ii_backup   LOGIN NOSUPERUSER BYPASSRLS   NOCREATEDB NOCREATEROLE;   -- único com BYPASSRLS (pg_dump)

SELECT format('ALTER ROLE ii_migrator PASSWORD %L', :'migrator_password') \gexec
SELECT format('ALTER ROLE ii_app      PASSWORD %L', :'app_password')      \gexec
SELECT format('ALTER ROLE ii_worker   PASSWORD %L', :'worker_password')   \gexec
SELECT format('ALTER ROLE ii_backup   PASSWORD %L', :'backup_password')   \gexec

-- ---- membros ----------------------------------------------------------------
-- O migrator executa DDL como ii_owner (SET ROLE) e precisa poder transferir a
-- propriedade das funções SECURITY DEFINER para ii_definer.
GRANT ii_owner   TO ii_migrator;
GRANT ii_definer TO ii_owner;

-- ---- banco e schema ---------------------------------------------------------
SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database()) \gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO ii_migrator, ii_app, ii_worker, ii_backup', current_database()) \gexec

ALTER SCHEMA public OWNER TO ii_owner;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO ii_migrator, ii_app, ii_worker, ii_backup, ii_definer;
