CREATE TABLE IF NOT EXISTS tenants (
  id SERIAL PRIMARY KEY,
  code VARCHAR(32) UNIQUE NOT NULL,
  company_name VARCHAR(255) NOT NULL,
  contact_email VARCHAR(255) NOT NULL,
  platforms TEXT[] NOT NULL DEFAULT ARRAY['Web'],
  status VARCHAR(32) NOT NULL DEFAULT 'Setup',
  brand_color VARCHAR(16) NOT NULL DEFAULT '#2563EB',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS users (
  id SERIAL PRIMARY KEY,
  tenant_code VARCHAR(32) NOT NULL DEFAULT 'techskoop_master',
  email VARCHAR(255) UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  role VARCHAR(32) NOT NULL DEFAULT 'admin',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS tickets (
  id SERIAL PRIMARY KEY,
  ticket_code VARCHAR(32) UNIQUE NOT NULL,
  client_name VARCHAR(255) NOT NULL,
  title TEXT NOT NULL,
  platform VARCHAR(64) NOT NULL DEFAULT 'Android',
  priority VARCHAR(32) NOT NULL DEFAULT 'Normal',
  status VARCHAR(32) NOT NULL DEFAULT 'Open',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Seed default agency admin (admin@techskoop.my / Techskoop@2026)
INSERT INTO users (tenant_code, email, password_hash, role)
VALUES (
  'techskoop_master',
  'admin@techskoop.my',
  '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy',
  'super_admin'
)
ON CONFLICT (email) DO NOTHING;

-- Seed initial client workspaces
INSERT INTO tenants (code, company_name, contact_email, platforms, status, brand_color)
VALUES
  ('TEN-001', 'Alpha Tech Networks Sdn. Bhd.', 'ops@alphatechnetworks.com', ARRAY['Android','iOS','Windows','Web'], 'Live', '#2563EB'),
  ('TEN-002', 'Kapar Logistics & Fleet', 'it@kaparfleet.my', ARRAY['Android','iOS','Web'], 'Staging', '#0D9488'),
  ('TEN-003', 'Selangor Smart Retail Group', 'admin@smartretail.my', ARRAY['Windows','Web'], 'Setup', '#7C3AED')
ON CONFLICT (code) DO NOTHING;
