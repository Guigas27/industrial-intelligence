-- =============================================================================
-- Industrial Intelligence — Script de criação do banco PostgreSQL (17 entidades)
-- Complemento do Dicionário de Dados (ver Industrial_Intelligence_Dicionario_de_Dados.docx)
-- Plataforma SaaS B2B multiempresa (multi-tenant) — PostgreSQL 16
--
-- Convenções:
--   * UUID (gen_random_uuid) para entidades de negócio; BIGINT identity para
--     alto volume (telemetry_readings, audit_logs).
--   * Toda entidade operacional possui organization_id e UNIQUE (id, organization_id),
--     usado como alvo de chaves estrangeiras COMPOSTAS (x_id, organization_id).
--     Assim, o próprio banco impede vínculos entre organizações diferentes.
--   * Todas as FKs usam ON DELETE RESTRICT e ON UPDATE RESTRICT (explícito): dados
--     não são apagados em cascata e identificadores não mudam. Em FKs compostas
--     opcionais não se usa SET NULL (anularia também organization_id); com a coluna
--     opcional NULL, a FK (MATCH SIMPLE) simplesmente não é verificada.
--   * RLS, papéis e privilégios: ver migração 0002 (0002_rls_roles_grants.sql).
-- =============================================================================


-- -----------------------------------------------------------------------------
-- 1. GESTÃO DE EMPRESAS E USUÁRIOS
-- -----------------------------------------------------------------------------

CREATE TABLE organizations (
    id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    name          VARCHAR(150) NOT NULL,
    legal_name    VARCHAR(200) NOT NULL,
    tax_identifier VARCHAR(32) NOT NULL,
    status        VARCHAR(20)  NOT NULL DEFAULT 'active',
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_organizations_tax_identifier UNIQUE (tax_identifier),
    CONSTRAINT ck_organizations_status CHECK (status IN ('active', 'suspended', 'inactive'))
);

-- Tabela global (identidade do usuário); o vínculo com empresas é feito por
-- organization_memberships (relação N:N entre users e organizations).
CREATE TABLE users (
    id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name     VARCHAR(150) NOT NULL,
    email         VARCHAR(254) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    status        VARCHAR(20)  NOT NULL DEFAULT 'active',
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT ck_users_status CHECK (status IN ('active', 'inactive', 'blocked')),
    CONSTRAINT ck_users_email_lower CHECK (email = lower(email))
);
CREATE UNIQUE INDEX uq_users_email ON users (email);

CREATE TABLE organization_memberships (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID        NOT NULL REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    user_id         UUID        NOT NULL REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    role            VARCHAR(20) NOT NULL DEFAULT 'viewer',
    status          VARCHAR(20) NOT NULL DEFAULT 'active',
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_memberships_org_user UNIQUE (organization_id, user_id),
    CONSTRAINT ck_memberships_role   CHECK (role IN ('owner', 'admin', 'manager', 'analyst', 'technician', 'viewer')),
    CONSTRAINT ck_memberships_status CHECK (status IN ('active', 'invited', 'suspended', 'removed'))
);
CREATE INDEX ix_memberships_user ON organization_memberships (user_id);

-- -----------------------------------------------------------------------------
-- 2. ESTRUTURA INDUSTRIAL
-- -----------------------------------------------------------------------------

CREATE TABLE industrial_units (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    name            VARCHAR(150) NOT NULL,
    code            VARCHAR(50)  NOT NULL,
    address         TEXT,
    timezone        VARCHAR(64)  NOT NULL DEFAULT 'UTC',
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_units_id_org  UNIQUE (id, organization_id),
    CONSTRAINT uq_units_org_code UNIQUE (organization_id, code)
);

CREATE TABLE industrial_areas (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL,
    unit_id         UUID         NOT NULL,
    name            VARCHAR(150) NOT NULL,
    code            VARCHAR(50)  NOT NULL,
    description     TEXT,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_areas_id_org    UNIQUE (id, organization_id),
    CONSTRAINT uq_areas_unit_code UNIQUE (unit_id, code),
    CONSTRAINT fk_areas_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_areas_unit FOREIGN KEY (unit_id, organization_id)
        REFERENCES industrial_units (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE INDEX ix_areas_unit ON industrial_areas (unit_id, organization_id);

CREATE TABLE equipment (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL,
    area_id         UUID         NOT NULL,
    name            VARCHAR(150) NOT NULL,
    asset_tag       VARCHAR(80)  NOT NULL,
    equipment_type  VARCHAR(80)  NOT NULL,
    manufacturer    VARCHAR(120),
    model           VARCHAR(120),
    serial_number   VARCHAR(120),
    criticality     VARCHAR(20)  NOT NULL DEFAULT 'medium',
    status          VARCHAR(20)  NOT NULL DEFAULT 'operational',
    installed_at    DATE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_equipment_id_org    UNIQUE (id, organization_id),
    CONSTRAINT uq_equipment_org_asset UNIQUE (organization_id, asset_tag),
    CONSTRAINT fk_equipment_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_equipment_area FOREIGN KEY (area_id, organization_id)
        REFERENCES industrial_areas (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_equipment_criticality CHECK (criticality IN ('low', 'medium', 'high', 'critical')),
    CONSTRAINT ck_equipment_status CHECK (status IN ('operational', 'stopped', 'under_maintenance', 'decommissioned'))
);
CREATE INDEX ix_equipment_area ON equipment (area_id, organization_id);

CREATE TABLE equipment_sensors (
    id               UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id  UUID         NOT NULL,
    equipment_id     UUID         NOT NULL,
    name             VARCHAR(150) NOT NULL,
    metric_key       VARCHAR(80)  NOT NULL,
    unit_of_measure  VARCHAR(30)  NOT NULL,
    min_valid_value  NUMERIC(18,6),
    max_valid_value  NUMERIC(18,6),
    status           VARCHAR(20)  NOT NULL DEFAULT 'active',
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_sensors_id_org       UNIQUE (id, organization_id),
    -- alvo para FKs que exigem que o sensor pertença ao equipamento informado
    CONSTRAINT uq_sensors_id_eq_org    UNIQUE (id, equipment_id, organization_id),
    CONSTRAINT uq_sensors_eq_metric    UNIQUE (equipment_id, metric_key),
    CONSTRAINT fk_sensors_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_sensors_equipment FOREIGN KEY (equipment_id, organization_id)
        REFERENCES equipment (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_sensors_valid_range CHECK (
        min_valid_value IS NULL OR max_valid_value IS NULL OR min_valid_value <= max_valid_value),
    CONSTRAINT ck_sensors_metric_key CHECK (metric_key ~ '^[a-z][a-z0-9_]*$'),
    CONSTRAINT ck_sensors_status CHECK (status IN ('active', 'inactive', 'faulty'))
);
CREATE INDEX ix_sensors_equipment ON equipment_sensors (equipment_id, organization_id);

-- -----------------------------------------------------------------------------
-- 3. INTEGRAÇÃO E ARMAZENAMENTO DE DADOS
-- -----------------------------------------------------------------------------

CREATE TABLE ingestion_sources (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    name            VARCHAR(150) NOT NULL,
    source_type     VARCHAR(20)  NOT NULL,
    description     TEXT,
    status          VARCHAR(20)  NOT NULL DEFAULT 'active',
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_sources_id_org   UNIQUE (id, organization_id),
    CONSTRAINT uq_sources_org_name UNIQUE (organization_id, name),
    CONSTRAINT ck_sources_type   CHECK (source_type IN ('csv_import', 'api')),
    CONSTRAINT ck_sources_status CHECK (status IN ('active', 'inactive'))
);

-- Cada lote recebido (upload de CSV ou chamada/lote de integração via API)
-- gera um registro em data_imports; uploaded_by é NULL em lotes automáticos.
CREATE TABLE data_imports (
    id               UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id  UUID         NOT NULL,
    source_id        UUID         NOT NULL,
    uploaded_by      UUID         REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    file_name        VARCHAR(255),
    status           VARCHAR(30)  NOT NULL DEFAULT 'pending',
    records_received INTEGER      NOT NULL DEFAULT 0,
    records_imported INTEGER      NOT NULL DEFAULT 0,
    error_summary    TEXT,
    started_at       TIMESTAMPTZ,
    finished_at      TIMESTAMPTZ,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_imports_id_org UNIQUE (id, organization_id),
    CONSTRAINT fk_imports_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_imports_source FOREIGN KEY (source_id, organization_id)
        REFERENCES ingestion_sources (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_imports_status CHECK (status IN ('pending', 'processing', 'completed', 'completed_with_errors', 'failed')),
    CONSTRAINT ck_imports_counts CHECK (records_received >= 0 AND records_imported >= 0 AND records_imported <= records_received),
    CONSTRAINT ck_imports_period CHECK (finished_at IS NULL OR started_at IS NULL OR finished_at >= started_at)
);
CREATE INDEX ix_imports_source ON data_imports (source_id, organization_id, created_at DESC);
CREATE INDEX ix_imports_org_status ON data_imports (organization_id, status, created_at DESC);
CREATE INDEX ix_imports_uploaded_by ON data_imports (uploaded_by) WHERE uploaded_by IS NOT NULL;

-- Tabela de maior volume. Em produção, avaliar particionamento por measured_at
-- (a chave primária/única passaria a incluir a coluna de particionamento).
CREATE TABLE telemetry_readings (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_id UUID             NOT NULL,
    sensor_id       UUID             NOT NULL,
    import_id       UUID             NOT NULL,
    measured_at     TIMESTAMPTZ      NOT NULL,
    numeric_value   DOUBLE PRECISION NOT NULL,
    quality_status  VARCHAR(20)      NOT NULL DEFAULT 'good',
    received_at     TIMESTAMPTZ      NOT NULL DEFAULT now(),
    CONSTRAINT fk_readings_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_readings_sensor FOREIGN KEY (sensor_id, organization_id)
        REFERENCES equipment_sensors (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_readings_import FOREIGN KEY (import_id, organization_id)
        REFERENCES data_imports (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_readings_finite CHECK (numeric_value <> 'NaN' AND numeric_value <> 'Infinity' AND numeric_value <> '-Infinity'),
    CONSTRAINT ck_readings_quality CHECK (quality_status IN ('good', 'uncertain', 'bad')),
    -- idempotência: uma leitura por sensor e instante; também serve de índice de consulta temporal
    CONSTRAINT uq_readings_sensor_time UNIQUE (organization_id, sensor_id, measured_at)
);
-- (a FK composta do sensor é atendida pelo índice único acima, que começa por organization_id, sensor_id)
CREATE INDEX ix_readings_import ON telemetry_readings (import_id, organization_id);
CREATE INDEX ix_readings_measured_brin ON telemetry_readings USING brin (measured_at);

-- -----------------------------------------------------------------------------
-- 4. OCORRÊNCIAS E MANUTENÇÃO
-- -----------------------------------------------------------------------------

CREATE TABLE occurrences (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL,
    equipment_id    UUID         NOT NULL,
    reported_by     UUID         NOT NULL REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    title           VARCHAR(200) NOT NULL,
    description     TEXT,
    severity        VARCHAR(20)  NOT NULL DEFAULT 'medium',
    status          VARCHAR(20)  NOT NULL DEFAULT 'open',
    occurred_at     TIMESTAMPTZ  NOT NULL,
    resolved_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_occurrences_id_org    UNIQUE (id, organization_id),
    -- alvo para FKs que exigem que a ocorrência pertença ao equipamento informado
    CONSTRAINT uq_occurrences_id_eq_org UNIQUE (id, equipment_id, organization_id),
    CONSTRAINT fk_occurrences_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_occurrences_equipment FOREIGN KEY (equipment_id, organization_id)
        REFERENCES equipment (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_occurrences_severity CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    CONSTRAINT ck_occurrences_status   CHECK (status IN ('open', 'investigating', 'resolved', 'closed')),
    CONSTRAINT ck_occurrences_period   CHECK (resolved_at IS NULL OR resolved_at >= occurred_at)
);
CREATE INDEX ix_occurrences_equipment ON occurrences (equipment_id, organization_id, occurred_at DESC);
CREATE INDEX ix_occurrences_org_status ON occurrences (organization_id, status, occurred_at DESC);
CREATE INDEX ix_occurrences_reported_by ON occurrences (reported_by);

CREATE TABLE maintenance_work_orders (
    id               UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id  UUID         NOT NULL,
    equipment_id     UUID         NOT NULL,
    occurrence_id    UUID,                      -- opcional: OS pode existir sem ocorrência (ex.: preventiva)
    assigned_to      UUID         REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    title            VARCHAR(200) NOT NULL,
    description      TEXT,
    maintenance_type VARCHAR(20)  NOT NULL,
    priority         VARCHAR(20)  NOT NULL DEFAULT 'medium',
    status           VARCHAR(20)  NOT NULL DEFAULT 'scheduled',
    scheduled_at     TIMESTAMPTZ,
    started_at       TIMESTAMPTZ,
    completed_at     TIMESTAMPTZ,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_workorders_id_org UNIQUE (id, organization_id),
    CONSTRAINT fk_workorders_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_workorders_equipment FOREIGN KEY (equipment_id, organization_id)
        REFERENCES equipment (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    -- a ocorrência (quando informada) deve ser da mesma organização E do mesmo equipamento
    CONSTRAINT fk_workorders_occurrence FOREIGN KEY (occurrence_id, equipment_id, organization_id)
        REFERENCES occurrences (id, equipment_id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_workorders_type     CHECK (maintenance_type IN ('preventive', 'corrective', 'predictive', 'inspection')),
    CONSTRAINT ck_workorders_priority CHECK (priority IN ('low', 'medium', 'high', 'urgent')),
    CONSTRAINT ck_workorders_status   CHECK (status IN ('scheduled', 'in_progress', 'completed', 'cancelled')),
    CONSTRAINT ck_workorders_period   CHECK (completed_at IS NULL OR started_at IS NULL OR completed_at >= started_at)
);
CREATE INDEX ix_workorders_equipment ON maintenance_work_orders (equipment_id, organization_id, status);
CREATE INDEX ix_workorders_occurrence ON maintenance_work_orders (occurrence_id, equipment_id, organization_id)
    WHERE occurrence_id IS NOT NULL;
CREATE INDEX ix_workorders_org_status ON maintenance_work_orders (organization_id, status, scheduled_at);
CREATE INDEX ix_workorders_assigned_to ON maintenance_work_orders (assigned_to) WHERE assigned_to IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 5. INTELIGÊNCIA ARTIFICIAL
-- -----------------------------------------------------------------------------

CREATE TABLE ai_models (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    name            VARCHAR(150) NOT NULL,
    purpose         VARCHAR(100) NOT NULL,
    description     TEXT,
    status          VARCHAR(20)  NOT NULL DEFAULT 'active',
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_ai_models_id_org   UNIQUE (id, organization_id),
    CONSTRAINT uq_ai_models_org_name UNIQUE (organization_id, name),
    CONSTRAINT ck_ai_models_status CHECK (status IN ('active', 'inactive', 'archived'))
);

CREATE TABLE ai_model_versions (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL,
    model_id        UUID         NOT NULL,
    version_label   VARCHAR(50)  NOT NULL,
    algorithm       VARCHAR(100) NOT NULL,
    configuration   JSONB        NOT NULL DEFAULT '{}'::jsonb,
    metrics         JSONB        NOT NULL DEFAULT '{}'::jsonb,
    trained_at      TIMESTAMPTZ,
    is_active       BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_ai_versions_id_org      UNIQUE (id, organization_id),
    CONSTRAINT uq_ai_versions_model_label UNIQUE (model_id, version_label),
    CONSTRAINT fk_ai_versions_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_ai_versions_model FOREIGN KEY (model_id, organization_id)
        REFERENCES ai_models (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_ai_versions_config  CHECK (jsonb_typeof(configuration) = 'object'),
    CONSTRAINT ck_ai_versions_metrics CHECK (jsonb_typeof(metrics) = 'object')
);
CREATE INDEX ix_ai_versions_model ON ai_model_versions (model_id, organization_id);
-- no máximo uma versão ativa por modelo
CREATE UNIQUE INDEX uq_ai_versions_one_active ON ai_model_versions (model_id) WHERE is_active;

CREATE TABLE ai_analysis_runs (
    id               UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id  UUID        NOT NULL,
    model_version_id UUID        NOT NULL,
    equipment_id     UUID        NOT NULL,
    sensor_id        UUID,                      -- opcional: análise pode cobrir o equipamento inteiro
    window_start     TIMESTAMPTZ NOT NULL,
    window_end       TIMESTAMPTZ NOT NULL,
    status           VARCHAR(20) NOT NULL DEFAULT 'pending',
    result_summary   JSONB       NOT NULL DEFAULT '{}'::jsonb,
    executed_at      TIMESTAMPTZ,
    CONSTRAINT uq_runs_id_org UNIQUE (id, organization_id),
    CONSTRAINT fk_runs_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_runs_model_version FOREIGN KEY (model_version_id, organization_id)
        REFERENCES ai_model_versions (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_runs_equipment FOREIGN KEY (equipment_id, organization_id)
        REFERENCES equipment (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    -- o sensor (quando informado) deve pertencer ao equipamento da análise
    CONSTRAINT fk_runs_sensor FOREIGN KEY (sensor_id, equipment_id, organization_id)
        REFERENCES equipment_sensors (id, equipment_id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_runs_window  CHECK (window_end > window_start),
    CONSTRAINT ck_runs_status  CHECK (status IN ('pending', 'running', 'completed', 'failed')),
    CONSTRAINT ck_runs_summary CHECK (jsonb_typeof(result_summary) = 'object')
);
CREATE INDEX ix_runs_model_version ON ai_analysis_runs (model_version_id, organization_id);
CREATE INDEX ix_runs_equipment ON ai_analysis_runs (equipment_id, organization_id, executed_at DESC);
CREATE INDEX ix_runs_sensor ON ai_analysis_runs (sensor_id, equipment_id, organization_id) WHERE sensor_id IS NOT NULL;

CREATE TABLE alerts (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    organization_id UUID         NOT NULL,
    equipment_id    UUID         NOT NULL,
    sensor_id       UUID,                       -- opcional
    analysis_run_id UUID,                       -- opcional: alerta pode ser gerado fora de uma análise de IA
    title           VARCHAR(200) NOT NULL,
    message         TEXT         NOT NULL,
    alert_type      VARCHAR(50)  NOT NULL,
    severity        VARCHAR(20)  NOT NULL DEFAULT 'medium',
    status          VARCHAR(20)  NOT NULL DEFAULT 'open',
    detected_at     TIMESTAMPTZ  NOT NULL,
    reviewed_by     UUID         REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    reviewed_at     TIMESTAMPTZ,
    review_notes    TEXT,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT uq_alerts_id_org UNIQUE (id, organization_id),
    CONSTRAINT fk_alerts_organization FOREIGN KEY (organization_id) REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_alerts_equipment FOREIGN KEY (equipment_id, organization_id)
        REFERENCES equipment (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_alerts_sensor FOREIGN KEY (sensor_id, equipment_id, organization_id)
        REFERENCES equipment_sensors (id, equipment_id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT fk_alerts_analysis_run FOREIGN KEY (analysis_run_id, organization_id)
        REFERENCES ai_analysis_runs (id, organization_id) ON DELETE RESTRICT ON UPDATE RESTRICT,
    CONSTRAINT ck_alerts_severity CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    CONSTRAINT ck_alerts_status   CHECK (status IN ('open', 'acknowledged', 'confirmed', 'dismissed', 'resolved')),
    -- revisão humana: revisor e data de revisão andam juntos
    CONSTRAINT ck_alerts_review   CHECK ((reviewed_by IS NULL) = (reviewed_at IS NULL))
);
CREATE INDEX ix_alerts_equipment ON alerts (equipment_id, organization_id, detected_at DESC);
CREATE INDEX ix_alerts_open ON alerts (organization_id, severity, detected_at DESC) WHERE status IN ('open', 'acknowledged');
CREATE INDEX ix_alerts_sensor ON alerts (sensor_id, equipment_id, organization_id) WHERE sensor_id IS NOT NULL;
CREATE INDEX ix_alerts_analysis_run ON alerts (analysis_run_id, organization_id) WHERE analysis_run_id IS NOT NULL;
CREATE INDEX ix_alerts_reviewed_by ON alerts (reviewed_by) WHERE reviewed_by IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 6. AUDITORIA
-- -----------------------------------------------------------------------------

CREATE TABLE audit_logs (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    organization_id UUID         REFERENCES organizations (id) ON DELETE RESTRICT ON UPDATE RESTRICT,   -- NULL = evento sem organização (ex.: login falho)
    actor_user_id   UUID         REFERENCES users (id) ON DELETE RESTRICT ON UPDATE RESTRICT,   -- NULL = ação do sistema/automática
    action          VARCHAR(80)  NOT NULL,                -- catálogo versionado 'recurso.evento' (ADR-005), validado na aplicação
    outcome         VARCHAR(10)  NOT NULL DEFAULT 'success',
    entity_type     VARCHAR(80)  NOT NULL,
    entity_id       VARCHAR(64),                          -- UUID ou BIGINT da entidade, em texto
    details         JSONB        NOT NULL DEFAULT '{}'::jsonb,
    ip_address      INET,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT now(),
    CONSTRAINT ck_audit_details CHECK (jsonb_typeof(details) = 'object'),
    CONSTRAINT ck_audit_outcome CHECK (outcome IN ('success', 'denied', 'failure'))
);
CREATE INDEX ix_audit_org_time ON audit_logs (organization_id, created_at DESC);
CREATE INDEX ix_audit_entity ON audit_logs (organization_id, entity_type, entity_id);
CREATE INDEX ix_audit_actor ON audit_logs (actor_user_id) WHERE actor_user_id IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 7. TRIGGER DE updated_at (organizations, users, equipment)
-- -----------------------------------------------------------------------------

CREATE FUNCTION set_updated_at() RETURNS trigger
LANGUAGE plpgsql AS
$$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END
$$;

CREATE TRIGGER trg_organizations_updated_at BEFORE UPDATE ON organizations FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_users_updated_at         BEFORE UPDATE ON users         FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER trg_equipment_updated_at     BEFORE UPDATE ON equipment     FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- -----------------------------------------------------------------------------
-- 8. COMENTÁRIOS (dicionário embutido no catálogo; consulte com \d+ <tabela>)
-- -----------------------------------------------------------------------------

COMMENT ON TABLE organizations IS 'Empresas clientes da plataforma (tenants). Cada organização é uma unidade de isolamento: todos os dados operacionais pertencem a exatamente uma organização.';
COMMENT ON COLUMN organizations.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN organizations.name IS 'Nome comercial (fantasia) da organização, exibido na plataforma.';
COMMENT ON COLUMN organizations.legal_name IS 'Razão social da organização.';
COMMENT ON COLUMN organizations.tax_identifier IS 'Identificador fiscal da empresa (ex.: CNPJ).';
COMMENT ON COLUMN organizations.status IS 'Situação da conta da organização.';
COMMENT ON COLUMN organizations.created_at IS 'Data e hora de criação do registro (com fuso horário).';
COMMENT ON COLUMN organizations.updated_at IS 'Data e hora da última alteração do registro (com fuso horário).';

COMMENT ON TABLE users IS 'Identidades de pessoas que acessam a plataforma. Um usuário existe uma única vez e pode participar de várias organizações.';
COMMENT ON COLUMN users.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN users.full_name IS 'Nome completo do usuário.';
COMMENT ON COLUMN users.email IS 'E-mail de login, único na plataforma.';
COMMENT ON COLUMN users.password_hash IS 'Hash da senha (ex.: Argon2id ou bcrypt). A senha nunca é armazenada.';
COMMENT ON COLUMN users.status IS 'Situação da conta do usuário.';
COMMENT ON COLUMN users.created_at IS 'Data e hora de criação do registro (com fuso horário).';
COMMENT ON COLUMN users.updated_at IS 'Data e hora da última alteração do registro (com fuso horário).';

COMMENT ON TABLE organization_memberships IS 'Vínculo de um usuário com uma organização, com o papel (role) e a situação do vínculo.';
COMMENT ON COLUMN organization_memberships.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN organization_memberships.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN organization_memberships.user_id IS 'Usuário que participa da organização.';
COMMENT ON COLUMN organization_memberships.role IS 'Papel do usuário na organização, base do controle de acesso (RBAC).';
COMMENT ON COLUMN organization_memberships.status IS 'Situação do vínculo (convite, ativo, suspenso, removido).';
COMMENT ON COLUMN organization_memberships.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE industrial_units IS 'Unidades industriais (plantas, fábricas, sites) de uma organização.';
COMMENT ON COLUMN industrial_units.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN industrial_units.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN industrial_units.name IS 'Nome da unidade industrial.';
COMMENT ON COLUMN industrial_units.code IS 'Código curto da unidade na organização (ex.: PLT-01).';
COMMENT ON COLUMN industrial_units.address IS 'Endereço da unidade em texto livre.';
COMMENT ON COLUMN industrial_units.timezone IS 'Fuso horário local da unidade (nome IANA, ex.: America/Sao_Paulo), usado para exibir horários locais.';
COMMENT ON COLUMN industrial_units.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE industrial_areas IS 'Áreas, setores ou linhas de produção dentro de uma unidade industrial.';
COMMENT ON COLUMN industrial_areas.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN industrial_areas.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN industrial_areas.unit_id IS 'Unidade industrial à qual a área pertence.';
COMMENT ON COLUMN industrial_areas.name IS 'Nome da área/setor.';
COMMENT ON COLUMN industrial_areas.code IS 'Código curto da área dentro da unidade.';
COMMENT ON COLUMN industrial_areas.description IS 'Descrição livre da área.';
COMMENT ON COLUMN industrial_areas.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE equipment IS 'Ativos industriais monitorados (bombas, motores, compressores etc.) localizados em uma área.';
COMMENT ON COLUMN equipment.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN equipment.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN equipment.area_id IS 'Área onde o equipamento está instalado.';
COMMENT ON COLUMN equipment.name IS 'Nome do equipamento.';
COMMENT ON COLUMN equipment.asset_tag IS 'Código de patrimônio/TAG do ativo na organização.';
COMMENT ON COLUMN equipment.equipment_type IS 'Tipo do equipamento (ex.: bomba, motor, compressor).';
COMMENT ON COLUMN equipment.manufacturer IS 'Fabricante do equipamento.';
COMMENT ON COLUMN equipment.model IS 'Modelo do equipamento.';
COMMENT ON COLUMN equipment.serial_number IS 'Número de série informado pelo fabricante.';
COMMENT ON COLUMN equipment.criticality IS 'Criticidade do equipamento para a operação; usada para priorização.';
COMMENT ON COLUMN equipment.status IS 'Situação operacional do equipamento.';
COMMENT ON COLUMN equipment.installed_at IS 'Data de instalação (apenas data, sem hora).';
COMMENT ON COLUMN equipment.created_at IS 'Data e hora de criação do registro (com fuso horário).';
COMMENT ON COLUMN equipment.updated_at IS 'Data e hora da última alteração do registro (com fuso horário).';

COMMENT ON TABLE equipment_sensors IS 'Sensores/pontos de medição instalados em um equipamento, com a métrica medida, a unidade e a faixa de valores válidos.';
COMMENT ON COLUMN equipment_sensors.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN equipment_sensors.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN equipment_sensors.equipment_id IS 'Equipamento no qual o sensor está instalado.';
COMMENT ON COLUMN equipment_sensors.name IS 'Nome descritivo do sensor/ponto de medição.';
COMMENT ON COLUMN equipment_sensors.metric_key IS 'Chave técnica da métrica medida (ex.: temperature, vibration_rms), usada nos arquivos CSV e na API.';
COMMENT ON COLUMN equipment_sensors.unit_of_measure IS 'Unidade de medida da métrica (ex.: °C, bar, mm/s).';
COMMENT ON COLUMN equipment_sensors.min_valid_value IS 'Menor valor fisicamente plausível; leituras abaixo são sinalizadas como suspeitas.';
COMMENT ON COLUMN equipment_sensors.max_valid_value IS 'Maior valor fisicamente plausível; leituras acima são sinalizadas como suspeitas.';
COMMENT ON COLUMN equipment_sensors.status IS 'Situação do sensor.';
COMMENT ON COLUMN equipment_sensors.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE ingestion_sources IS 'Fontes de dados cadastradas pela organização: importação de arquivos CSV ou integração via API.';
COMMENT ON COLUMN ingestion_sources.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN ingestion_sources.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN ingestion_sources.name IS 'Nome da fonte de dados (ex.: ''Exportação SCADA planta 1'').';
COMMENT ON COLUMN ingestion_sources.source_type IS 'Tipo de canal de entrada: importação de CSV ou integração via API.';
COMMENT ON COLUMN ingestion_sources.description IS 'Descrição livre da fonte.';
COMMENT ON COLUMN ingestion_sources.status IS 'Situação da fonte.';
COMMENT ON COLUMN ingestion_sources.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE data_imports IS 'Lotes de dados recebidos: cada upload de CSV ou lote enviado por API gera um registro, com contagens e resumo de erros.';
COMMENT ON COLUMN data_imports.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN data_imports.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN data_imports.source_id IS 'Fonte de dados que originou o lote.';
COMMENT ON COLUMN data_imports.uploaded_by IS 'Usuário que enviou o arquivo. Nulo em lotes enviados automaticamente por API.';
COMMENT ON COLUMN data_imports.file_name IS 'Nome do arquivo CSV recebido. Nulo em lotes de API.';
COMMENT ON COLUMN data_imports.status IS 'Situação do processamento do lote.';
COMMENT ON COLUMN data_imports.records_received IS 'Quantidade de registros recebidos no lote.';
COMMENT ON COLUMN data_imports.records_imported IS 'Quantidade de registros efetivamente gravados em telemetry_readings.';
COMMENT ON COLUMN data_imports.error_summary IS 'Resumo dos erros encontrados (ex.: linhas rejeitadas e motivo).';
COMMENT ON COLUMN data_imports.started_at IS 'Início do processamento do lote.';
COMMENT ON COLUMN data_imports.finished_at IS 'Fim do processamento do lote.';
COMMENT ON COLUMN data_imports.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE telemetry_readings IS 'Leituras numéricas de sensores ao longo do tempo.';
COMMENT ON COLUMN telemetry_readings.id IS 'Identificador sequencial da leitura (BIGINT identity), adequado a alto volume.';
COMMENT ON COLUMN telemetry_readings.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN telemetry_readings.sensor_id IS 'Sensor que produziu a leitura.';
COMMENT ON COLUMN telemetry_readings.import_id IS 'Lote de importação pelo qual a leitura foi recebida (CSV ou API).';
COMMENT ON COLUMN telemetry_readings.measured_at IS 'Instante em que o valor foi medido no equipamento (com fuso horário).';
COMMENT ON COLUMN telemetry_readings.numeric_value IS 'Valor numérico medido, na unidade do sensor.';
COMMENT ON COLUMN telemetry_readings.quality_status IS 'Qualidade da leitura: good, uncertain (fora da faixa ou suspeita) ou bad.';
COMMENT ON COLUMN telemetry_readings.received_at IS 'Instante em que a plataforma recebeu a leitura.';

COMMENT ON TABLE occurrences IS 'Ocorrências registradas para um equipamento (falhas, paradas, anomalias percebidas, eventos).';
COMMENT ON COLUMN occurrences.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN occurrences.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN occurrences.equipment_id IS 'Equipamento ao qual a ocorrência se refere.';
COMMENT ON COLUMN occurrences.reported_by IS 'Usuário que registrou a ocorrência.';
COMMENT ON COLUMN occurrences.title IS 'Título curto da ocorrência.';
COMMENT ON COLUMN occurrences.description IS 'Descrição detalhada do que ocorreu.';
COMMENT ON COLUMN occurrences.severity IS 'Gravidade da ocorrência.';
COMMENT ON COLUMN occurrences.status IS 'Situação da ocorrência no seu ciclo de vida.';
COMMENT ON COLUMN occurrences.occurred_at IS 'Instante em que a ocorrência aconteceu.';
COMMENT ON COLUMN occurrences.resolved_at IS 'Instante em que a ocorrência foi resolvida.';
COMMENT ON COLUMN occurrences.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE maintenance_work_orders IS 'Ordens de manutenção (preventiva, corretiva, preditiva ou inspeção) sobre um equipamento, opcionalmente originadas de uma ocorrência.';
COMMENT ON COLUMN maintenance_work_orders.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN maintenance_work_orders.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN maintenance_work_orders.equipment_id IS 'Equipamento que receberá a manutenção.';
COMMENT ON COLUMN maintenance_work_orders.occurrence_id IS 'Ocorrência que originou a ordem. Nulo para ordens sem ocorrência (ex.: preventivas).';
COMMENT ON COLUMN maintenance_work_orders.assigned_to IS 'Usuário responsável pela execução.';
COMMENT ON COLUMN maintenance_work_orders.title IS 'Título curto da ordem.';
COMMENT ON COLUMN maintenance_work_orders.description IS 'Descrição do serviço a executar.';
COMMENT ON COLUMN maintenance_work_orders.maintenance_type IS 'Tipo de manutenção.';
COMMENT ON COLUMN maintenance_work_orders.priority IS 'Prioridade de atendimento.';
COMMENT ON COLUMN maintenance_work_orders.status IS 'Situação da ordem.';
COMMENT ON COLUMN maintenance_work_orders.scheduled_at IS 'Data/hora programada para execução.';
COMMENT ON COLUMN maintenance_work_orders.started_at IS 'Início efetivo da execução.';
COMMENT ON COLUMN maintenance_work_orders.completed_at IS 'Conclusão efetiva da execução.';
COMMENT ON COLUMN maintenance_work_orders.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE ai_models IS 'Modelos de IA/ML cadastrados pela organização (ex.: detecção de anomalias, apoio à manutenção preditiva).';
COMMENT ON COLUMN ai_models.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN ai_models.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN ai_models.name IS 'Nome do modelo (ex.: ''Anomalias de vibração'').';
COMMENT ON COLUMN ai_models.purpose IS 'Finalidade do modelo (ex.: anomaly_detection, predictive_maintenance).';
COMMENT ON COLUMN ai_models.description IS 'Descrição do modelo, dados de entrada e premissas.';
COMMENT ON COLUMN ai_models.status IS 'Situação do modelo.';
COMMENT ON COLUMN ai_models.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE ai_model_versions IS 'Versões treinadas de um modelo, com algoritmo, configuração, métricas de avaliação e indicação de versão ativa.';
COMMENT ON COLUMN ai_model_versions.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN ai_model_versions.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN ai_model_versions.model_id IS 'Modelo ao qual a versão pertence.';
COMMENT ON COLUMN ai_model_versions.version_label IS 'Rótulo da versão (ex.: v1.0.0).';
COMMENT ON COLUMN ai_model_versions.algorithm IS 'Algoritmo utilizado (ex.: IsolationForest, Scikit-learn).';
COMMENT ON COLUMN ai_model_versions.configuration IS 'Hiperparâmetros e configuração de treino/execução (JSONB).';
COMMENT ON COLUMN ai_model_versions.metrics IS 'Métricas de avaliação da versão (JSONB), ex.: precisão, revocação.';
COMMENT ON COLUMN ai_model_versions.trained_at IS 'Data/hora em que a versão foi treinada.';
COMMENT ON COLUMN ai_model_versions.is_active IS 'Indica a versão em uso do modelo.';
COMMENT ON COLUMN ai_model_versions.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE ai_analysis_runs IS 'Execuções de análise: aplicação de uma versão de modelo a um equipamento (e opcionalmente a um sensor) em uma janela de tempo.';
COMMENT ON COLUMN ai_analysis_runs.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN ai_analysis_runs.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN ai_analysis_runs.model_version_id IS 'Versão específica do modelo usada na execução.';
COMMENT ON COLUMN ai_analysis_runs.equipment_id IS 'Equipamento analisado.';
COMMENT ON COLUMN ai_analysis_runs.sensor_id IS 'Sensor analisado. Nulo quando a análise cobre o equipamento inteiro.';
COMMENT ON COLUMN ai_analysis_runs.window_start IS 'Início da janela de dados analisada.';
COMMENT ON COLUMN ai_analysis_runs.window_end IS 'Fim da janela de dados analisada.';
COMMENT ON COLUMN ai_analysis_runs.status IS 'Situação da execução.';
COMMENT ON COLUMN ai_analysis_runs.result_summary IS 'Resumo dos resultados (JSONB): contagem de anomalias, scores, parâmetros efetivos.';
COMMENT ON COLUMN ai_analysis_runs.executed_at IS 'Data/hora em que a execução terminou.';

COMMENT ON TABLE alerts IS 'Alertas sobre equipamentos/sensores, normalmente gerados por análises de IA, sujeitos a revisão humana.';
COMMENT ON COLUMN alerts.id IS 'Identificador único do registro (UUID gerado pelo banco).';
COMMENT ON COLUMN alerts.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN alerts.equipment_id IS 'Equipamento ao qual o alerta se refere.';
COMMENT ON COLUMN alerts.sensor_id IS 'Sensor relacionado ao alerta, quando houver.';
COMMENT ON COLUMN alerts.analysis_run_id IS 'Execução de análise que gerou o alerta. Nulo se o alerta não veio de uma análise de IA.';
COMMENT ON COLUMN alerts.title IS 'Título curto do alerta.';
COMMENT ON COLUMN alerts.message IS 'Mensagem explicativa exibida ao usuário.';
COMMENT ON COLUMN alerts.alert_type IS 'Tipo do alerta (ex.: anomaly, threshold, drift).';
COMMENT ON COLUMN alerts.severity IS 'Gravidade do alerta.';
COMMENT ON COLUMN alerts.status IS 'Situação do alerta no fluxo de revisão.';
COMMENT ON COLUMN alerts.detected_at IS 'Instante em que a condição foi detectada.';
COMMENT ON COLUMN alerts.reviewed_by IS 'Usuário que revisou o alerta (revisão humana).';
COMMENT ON COLUMN alerts.reviewed_at IS 'Data/hora da revisão humana.';
COMMENT ON COLUMN alerts.review_notes IS 'Observações do revisor (ex.: motivo do descarte ou ação tomada).';
COMMENT ON COLUMN alerts.created_at IS 'Data e hora de criação do registro (com fuso horário).';

COMMENT ON TABLE audit_logs IS 'Trilha de auditoria das operações relevantes realizadas por usuários ou pelo sistema.';
COMMENT ON COLUMN audit_logs.id IS 'Identificador sequencial do evento (BIGINT identity), adequado a alto volume.';
COMMENT ON COLUMN audit_logs.organization_id IS 'Organização proprietária do registro. É a chave de isolamento multiempresa: compõe as FKs compostas e é o filtro das políticas de RLS.';
COMMENT ON COLUMN audit_logs.actor_user_id IS 'Usuário que executou a ação. Nulo para ações do sistema.';
COMMENT ON COLUMN audit_logs.action IS 'Ação realizada (ex.: alert.review, import.create, membership.update).';
COMMENT ON COLUMN audit_logs.entity_type IS 'Tipo da entidade afetada (nome da tabela ou conceito).';
COMMENT ON COLUMN audit_logs.entity_id IS 'Identificador da entidade afetada, em texto (UUID ou BIGINT).';
COMMENT ON COLUMN audit_logs.outcome IS 'Resultado da operação: success, denied (acesso negado) ou failure.';
COMMENT ON COLUMN audit_logs.details IS 'Detalhes do evento (JSONB): valores antes/depois, parâmetros.';
COMMENT ON COLUMN audit_logs.ip_address IS 'Endereço IP de origem da requisição.';
COMMENT ON COLUMN audit_logs.created_at IS 'Data e hora de criação do registro (com fuso horário).';
