-- Reverte a migration 0002 (políticas, funções, grants, triggers de auditoria).
DROP TRIGGER IF EXISTS trg_audit_logs_no_truncate ON audit_logs;
DROP TRIGGER IF EXISTS trg_audit_logs_immutable ON audit_logs;
DROP FUNCTION IF EXISTS audit_logs_block_mutation();

REVOKE ALL ON ALL TABLES IN SCHEMA public FROM ii_app, ii_worker, ii_definer, ii_backup;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM ii_app, ii_worker, ii_definer, ii_backup;

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT schemaname, tablename, policyname FROM pg_policies WHERE schemaname = 'public' LOOP
        EXECUTE format('DROP POLICY %I ON %I.%I', r.policyname, r.schemaname, r.tablename);
    END LOOP;
    FOR r IN SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
              WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relrowsecurity LOOP
        EXECUTE format('ALTER TABLE %I NO FORCE ROW LEVEL SECURITY', r.relname);
        EXECUTE format('ALTER TABLE %I DISABLE ROW LEVEL SECURITY', r.relname);
    END LOOP;
END
$$;

DROP FUNCTION IF EXISTS auth_lookup_user(TEXT);
DROP FUNCTION IF EXISTS app_current_user_id();
DROP FUNCTION IF EXISTS app_current_organization_id();
