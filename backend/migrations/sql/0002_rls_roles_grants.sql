-- =============================================================================
-- Migration 0002 — RLS, funções auxiliares, privilégios por papel e auditoria imutável
-- Requer os papéis criados por infrastructure/postgres/roles.sql (ADR-006).
-- Executada pelo Alembic como ii_owner (SET ROLE). ADR-001, ADR-002, ADR-005, ADR-006.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. CONTEXTO TRANSACIONAL (nomes únicos oficiais — ADR-002)
-- -----------------------------------------------------------------------------
-- A aplicação fixa, DENTRO de cada transação:
--   SELECT set_config('app.current_organization_id', '<uuid>', true);
--   SELECT set_config('app.current_user_id',          '<uuid>', true);
-- (true = vale só na transação; nada persiste no pool). Sem contexto: nenhuma linha é visível (falha fechada).
CREATE FUNCTION app_current_organization_id() RETURNS UUID
LANGUAGE sql STABLE AS
$$ SELECT NULLIF(current_setting('app.current_organization_id', true), '')::uuid $$;

CREATE FUNCTION app_current_user_id() RETURNS UUID
LANGUAGE sql STABLE AS
$$ SELECT NULLIF(current_setting('app.current_user_id', true), '')::uuid $$;

-- -----------------------------------------------------------------------------
-- 2. RLS — ENABLE + FORCE em todas as tabelas com organization_id
-- -----------------------------------------------------------------------------
-- 15 tabelas com organization_id. Políticas padrão (tenant_isolation) nas 12 sem regra especial.
DO $$
DECLARE
    t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'industrial_units', 'industrial_areas', 'equipment', 'equipment_sensors',
        'ingestion_sources', 'data_imports', 'telemetry_readings', 'occurrences',
        'maintenance_work_orders', 'ai_models', 'ai_model_versions', 'ai_analysis_runs', 'alerts'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
        EXECUTE format(
            'CREATE POLICY tenant_isolation ON %I USING (organization_id = app_current_organization_id()) '
            'WITH CHECK (organization_id = app_current_organization_id())', t);
    END LOOP;
END
$$;

-- organization_memberships: o usuário enxerga os PRÓPRIOS vínculos em qualquer organização (seletor de
-- organização e revalidação do vínculo — ADR-002) e os da organização ativa; só grava na organização ativa.
ALTER TABLE organization_memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE organization_memberships FORCE ROW LEVEL SECURITY;
CREATE POLICY memberships_select ON organization_memberships FOR SELECT
    USING (organization_id = app_current_organization_id() OR user_id = app_current_user_id());
CREATE POLICY memberships_insert ON organization_memberships FOR INSERT
    WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY memberships_update ON organization_memberships FOR UPDATE
    USING (organization_id = app_current_organization_id())
    WITH CHECK (organization_id = app_current_organization_id());
CREATE POLICY memberships_delete ON organization_memberships FOR DELETE
    USING (organization_id = app_current_organization_id());

-- organizations: a organização ativa e aquelas em que o usuário tem vínculo (seletor).
ALTER TABLE organizations ENABLE ROW LEVEL SECURITY;
ALTER TABLE organizations FORCE ROW LEVEL SECURITY;
CREATE POLICY organizations_select ON organizations FOR SELECT
    USING (id = app_current_organization_id()
           OR EXISTS (SELECT 1 FROM organization_memberships m
                       WHERE m.organization_id = organizations.id AND m.user_id = app_current_user_id()
                          AND m.status = 'active'));   -- vínculo suspenso/removido/convidado não enxerga a organização
CREATE POLICY organizations_update ON organizations FOR UPDATE
    USING (id = app_current_organization_id())
    WITH CHECK (id = app_current_organization_id());

-- users (tabela global): cada usuário vê a si mesmo e os membros da organização ativa; altera só a própria linha.
-- ii_definer lê apenas via função auth_lookup_user (colunas mínimas).
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE users FORCE ROW LEVEL SECURITY;
CREATE POLICY users_select ON users FOR SELECT
    USING (id = app_current_user_id()
           OR EXISTS (SELECT 1 FROM organization_memberships m
                       WHERE m.user_id = users.id AND m.organization_id = app_current_organization_id()));
CREATE POLICY users_update_self ON users FOR UPDATE
    USING (id = app_current_user_id()) WITH CHECK (id = app_current_user_id());
CREATE POLICY users_definer_select ON users FOR SELECT TO ii_definer USING (true);

-- audit_logs (ADR-005): leitura só da organização ativa; inserção na organização ativa OU sem organização.
-- Sem política de UPDATE/DELETE: negados por RLS, além de grants e triggers (seção 6).
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs FORCE ROW LEVEL SECURITY;
CREATE POLICY audit_select ON audit_logs FOR SELECT
    USING (organization_id = app_current_organization_id());
CREATE POLICY audit_insert ON audit_logs FOR INSERT
    WITH CHECK (organization_id IS NULL OR organization_id = app_current_organization_id());

-- -----------------------------------------------------------------------------
-- 3. FUNÇÃO SECURITY DEFINER — login (único caminho para ler o hash da senha)
-- -----------------------------------------------------------------------------
CREATE FUNCTION auth_lookup_user(p_email TEXT)
RETURNS TABLE (id UUID, password_hash TEXT, status TEXT)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS
$$
    SELECT u.id, u.password_hash::text, u.status::text FROM public.users u WHERE u.email = lower(p_email)
$$;

-- Propriedade para ii_definer (precisa de CREATE no schema só durante a troca de dono).
GRANT CREATE ON SCHEMA public TO ii_definer;
ALTER FUNCTION auth_lookup_user(TEXT) OWNER TO ii_definer;
REVOKE CREATE ON SCHEMA public FROM ii_definer;

REVOKE ALL ON FUNCTION auth_lookup_user(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION auth_lookup_user(TEXT) TO ii_app;
REVOKE ALL ON FUNCTION app_current_organization_id(), app_current_user_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_current_organization_id(), app_current_user_id()
    TO ii_app, ii_worker, ii_definer, ii_backup;
-- (as políticas RLS chamam estas funções com os privilégios de quem consulta)

-- -----------------------------------------------------------------------------
-- 4. PRIVILÉGIOS MÍNIMOS POR PAPEL
-- -----------------------------------------------------------------------------
-- Ponto de partida: nada além do dono.
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC;

-- ii_app — API. Sem DELETE (exclusão é lógica, via status), sem DDL, sem TRUNCATE.
GRANT SELECT, INSERT, UPDATE ON
    industrial_units, industrial_areas, equipment, equipment_sensors, ingestion_sources, data_imports,
    occurrences, maintenance_work_orders, ai_models, ai_model_versions, ai_analysis_runs, alerts,
    organization_memberships TO ii_app;
GRANT SELECT, INSERT ON telemetry_readings, audit_logs TO ii_app;      -- imutáveis para a API
GRANT SELECT ON organizations TO ii_app;
GRANT UPDATE (name, legal_name) ON organizations TO ii_app;
GRANT SELECT (id, full_name, email, status, created_at, updated_at) ON users TO ii_app;   -- sem password_hash
GRANT UPDATE (full_name) ON users TO ii_app;
GRANT USAGE ON SEQUENCE telemetry_readings_id_seq, audit_logs_id_seq TO ii_app;

-- ii_worker — processamento assíncrono (importação, IA). Sem acesso a users, memberships e organizations.
GRANT SELECT ON equipment, equipment_sensors, ingestion_sources, ai_models, ai_model_versions TO ii_worker;
GRANT SELECT, UPDATE ON data_imports, ai_analysis_runs TO ii_worker;
GRANT SELECT, INSERT ON telemetry_readings, alerts, audit_logs TO ii_worker;
GRANT USAGE ON SEQUENCE telemetry_readings_id_seq, audit_logs_id_seq TO ii_worker;

-- ii_definer — apenas as colunas de que auth_lookup_user precisa.
GRANT SELECT (id, email, password_hash, status) ON users TO ii_definer;

-- ii_backup — leitura total para pg_dump (único papel BYPASSRLS).
GRANT SELECT ON ALL TABLES IN SCHEMA public TO ii_backup;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA public TO ii_backup;

-- -----------------------------------------------------------------------------
-- 5. AUDITORIA IMUTÁVEL (ADR-005)
-- -----------------------------------------------------------------------------
CREATE FUNCTION audit_logs_block_mutation() RETURNS trigger
LANGUAGE plpgsql AS
$$
BEGIN
    RAISE EXCEPTION 'audit_logs é somente inserção' USING ERRCODE = 'insufficient_privilege';
END
$$;
CREATE TRIGGER trg_audit_logs_immutable BEFORE UPDATE OR DELETE ON audit_logs
    FOR EACH ROW EXECUTE FUNCTION audit_logs_block_mutation();
CREATE TRIGGER trg_audit_logs_no_truncate BEFORE TRUNCATE ON audit_logs
    FOR EACH STATEMENT EXECUTE FUNCTION audit_logs_block_mutation();
