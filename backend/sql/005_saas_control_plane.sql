BEGIN;

CREATE TABLE IF NOT EXISTS pbx_nodes (
    id SERIAL PRIMARY KEY,
    node_code VARCHAR(32) NOT NULL UNIQUE,
    name VARCHAR(128) NOT NULL,
    sip_domain VARCHAR(255) NOT NULL,
    wss_url VARCHAR(255) NOT NULL,
    stun_url VARCHAR(255) NOT NULL,
    turn_url VARCHAR(255) NOT NULL,
    turns_url VARCHAR(255) NOT NULL,
    public_ip INET NOT NULL,
    esl_host VARCHAR(255) NOT NULL DEFAULT '127.0.0.1',
    esl_port INTEGER NOT NULL DEFAULT 8021,
    pg_host VARCHAR(255) NOT NULL DEFAULT '127.0.0.1',
    pg_port INTEGER NOT NULL DEFAULT 5432,
    pg_db VARCHAR(128) NOT NULL DEFAULT 'fusionpbx',
    max_tenants INTEGER NOT NULL DEFAULT 250,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS resellers (
    id SERIAL PRIMARY KEY,
    reseller_code VARCHAR(32) NOT NULL UNIQUE,
    company_name VARCHAR(255) NOT NULL,
    contact_email VARCHAR(255) NOT NULL,
    contact_phone VARCHAR(64),
    custom_portal_domain VARCHAR(255) UNIQUE,
    brand_logo_url TEXT,
    primary_color VARCHAR(32) NOT NULL DEFAULT '#2563EB',
    seat_quota INTEGER NOT NULL DEFAULT 50,
    seats_used INTEGER NOT NULL DEFAULT 0,
    wholesale_plan VARCHAR(64) NOT NULL DEFAULT 'starter_partner',
    status VARCHAR(32) NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'pending')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE tenants
    ADD COLUMN IF NOT EXISTS reseller_id INTEGER REFERENCES resellers(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS pbx_node_id INTEGER REFERENCES pbx_nodes(id) ON DELETE SET NULL,
    ADD COLUMN IF NOT EXISTS fusionpbx_domain_uuid UUID,
    ADD COLUMN IF NOT EXISTS timezone VARCHAR(64) NOT NULL DEFAULT 'Asia/Kuala_Lumpur',
    ADD COLUMN IF NOT EXISTS metadata_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_tenants_reseller_id ON tenants(reseller_id);
CREATE INDEX IF NOT EXISTS idx_tenants_pbx_node_id ON tenants(pbx_node_id);

ALTER TABLE users
    ADD COLUMN IF NOT EXISTS full_name VARCHAR(255) NOT NULL DEFAULT '',
    ADD COLUMN IF NOT EXISTS phone VARCHAR(64),
    ADD COLUMN IF NOT EXISTS reseller_id INTEGER REFERENCES resellers(id) ON DELETE CASCADE,
    ADD COLUMN IF NOT EXISTS extension_number VARCHAR(16),
    ADD COLUMN IF NOT EXISTS fusionpbx_extension_uuid UUID,
    ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS last_login_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_users_tenant_code ON users(tenant_code);
CREATE INDEX IF NOT EXISTS idx_users_reseller_id ON users(reseller_id);

ALTER TABLE pbx_extensions
    ADD COLUMN IF NOT EXISTS fusionpbx_extension_uuid UUID,
    ADD COLUMN IF NOT EXISTS webrtc_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    ADD COLUMN IF NOT EXISTS transport VARCHAR(32) NOT NULL DEFAULT 'wss,tcp';

CREATE TABLE IF NOT EXISTS ai_onboarding_sessions (
    id SERIAL PRIMARY KEY,
    session_code VARCHAR(32) NOT NULL UNIQUE,
    channel VARCHAR(32) NOT NULL CHECK (channel IN ('web', 'whatsapp', 'api')),
    external_contact_id VARCHAR(128),
    contact_name VARCHAR(255),
    contact_phone VARCHAR(64),
    contact_email VARCHAR(255),
    account_type VARCHAR(32) NOT NULL DEFAULT 'end_user' CHECK (account_type IN ('end_user', 'reseller')),
    business_profile_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    generated_pbx_plan_json JSONB NOT NULL DEFAULT '{}'::jsonb,
    provisioning_status VARCHAR(32) NOT NULL DEFAULT 'draft' CHECK (provisioning_status IN ('draft', 'ready', 'provisioning', 'completed', 'failed')),
    tenant_code VARCHAR(32) REFERENCES tenants(code) ON DELETE SET NULL,
    error_message TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ai_sessions_status ON ai_onboarding_sessions(provisioning_status);

CREATE TABLE IF NOT EXISTS device_push_tokens (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_id VARCHAR(255) NOT NULL,
    platform VARCHAR(32) NOT NULL CHECK (platform IN ('android', 'ios', 'windows', 'web')),
    push_token TEXT,
    voip_token TEXT,
    app_version VARCHAR(32),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, device_id)
);

CREATE INDEX IF NOT EXISTS idx_push_tokens_user_id ON device_push_tokens(user_id);

CREATE TABLE IF NOT EXISTS subscriptions (
    id SERIAL PRIMARY KEY,
    tenant_code VARCHAR(32) REFERENCES tenants(code) ON DELETE CASCADE,
    reseller_id INTEGER REFERENCES resellers(id) ON DELETE CASCADE,
    provider VARCHAR(32) NOT NULL DEFAULT 'trial' CHECK (provider IN ('trial', 'manual', 'stripe', 'fpx')),
    provider_customer_id VARCHAR(255),
    provider_subscription_id VARCHAR(255),
    plan_code VARCHAR(64) NOT NULL DEFAULT 'cloud_pbx_starter',
    seat_count INTEGER NOT NULL DEFAULT 5,
    billing_cycle VARCHAR(32) NOT NULL DEFAULT 'trial' CHECK (billing_cycle IN ('trial', 'monthly', 'yearly')),
    status VARCHAR(32) NOT NULL DEFAULT 'trialing' CHECK (status IN ('trialing', 'active', 'past_due', 'suspended', 'cancelled')),
    trial_ends_at TIMESTAMPTZ,
    expires_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (tenant_code IS NOT NULL OR reseller_id IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_subscriptions_tenant_code ON subscriptions(tenant_code);
CREATE INDEX IF NOT EXISTS idx_subscriptions_reseller_id ON subscriptions(reseller_id);

INSERT INTO pbx_nodes (
    node_code, name, sip_domain, wss_url, stun_url, turn_url, turns_url,
    public_ip, esl_host, esl_port, pg_host, pg_port, pg_db, max_tenants, is_active
) VALUES (
    'NODE-01', 'Malaysia Primary Node 01', 'pbx.techskoop.my',
    'wss://pbx.techskoop.my:7443', 'stun:pbx.techskoop.my:3478',
    'turn:pbx.techskoop.my:3478', 'turns:pbx.techskoop.my:5349',
    '217.15.162.79', '127.0.0.1', 8021, '127.0.0.1', 5432, 'fusionpbx', 250, TRUE
)
ON CONFLICT (node_code) DO UPDATE SET
    sip_domain = EXCLUDED.sip_domain, wss_url = EXCLUDED.wss_url,
    stun_url = EXCLUDED.stun_url, turn_url = EXCLUDED.turn_url,
    turns_url = EXCLUDED.turns_url, public_ip = EXCLUDED.public_ip, updated_at = NOW();

UPDATE tenants
SET pbx_node_id = (SELECT id FROM pbx_nodes WHERE node_code = 'NODE-01' LIMIT 1)
WHERE pbx_node_id IS NULL;

COMMIT;
