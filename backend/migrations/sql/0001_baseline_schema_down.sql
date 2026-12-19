-- Reverte a migration 0001: remove as 17 tabelas (ordem inversa de dependência) e a função de trigger.
DROP TABLE IF EXISTS
    alerts, ai_analysis_runs, ai_model_versions, ai_models, maintenance_work_orders, occurrences,
    telemetry_readings, data_imports, ingestion_sources, equipment_sensors, equipment,
    industrial_areas, industrial_units, audit_logs, organization_memberships, users, organizations
    CASCADE;
DROP FUNCTION IF EXISTS set_updated_at();
