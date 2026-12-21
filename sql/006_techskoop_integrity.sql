BEGIN;

CREATE UNIQUE INDEX IF NOT EXISTS uq_pbx_extensions_tenant_ext
  ON pbx_extensions (tenant_code, extension_number);

DO $$
BEGIN
  IF to_regclass('public.pbx_dids') IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM pbx_dids GROUP BY did_number HAVING COUNT(*) > 1
    ) THEN
      CREATE UNIQUE INDEX IF NOT EXISTS uq_pbx_dids_number
        ON pbx_dids (did_number);
    END IF;
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS system_integrations (
  key_name VARCHAR(120) PRIMARY KEY,
  key_value TEXT NOT NULL DEFAULT '',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS billing_packages (
  id SERIAL PRIMARY KEY,
  code VARCHAR(64) UNIQUE NOT NULL,
  name VARCHAR(160) NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  seat_limit INT NOT NULL DEFAULT 5,
  monthly_price_myr NUMERIC(12,2) NOT NULL DEFAULT 99.00,
  setup_fee_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  tax_rate INT NOT NULL DEFAULT 8,
  active BOOLEAN NOT NULL DEFAULT TRUE,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMIT;
