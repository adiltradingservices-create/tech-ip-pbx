-- Techskoop SDN BHD — Malaysia-Compliant Corporate Accounts, SST & LHDN MyInvois Schema

CREATE TABLE IF NOT EXISTS billing_company_profile (
  id SMALLINT PRIMARY KEY DEFAULT 1,
  legal_name VARCHAR(200) NOT NULL DEFAULT 'Techskoop SDN BHD',
  ssm_reg_no VARCHAR(40) NOT NULL DEFAULT '202501016216', -- 12-digit SSM format
  old_reg_no VARCHAR(40) DEFAULT '1617630-U',
  tin_no VARCHAR(40) NOT NULL DEFAULT '',
  sst_reg_no VARCHAR(40) DEFAULT 'NA',
  sst_registered BOOLEAN NOT NULL DEFAULT FALSE,
  msic_code VARCHAR(10) NOT NULL DEFAULT '61909',
  business_activity VARCHAR(200) DEFAULT 'Cloud IP PBX, Telecommunications & IT Solutions',
  email VARCHAR(160) DEFAULT 'contact@techskoop.my',
  phone VARCHAR(40) DEFAULT '0129444583',
  address_line1 VARCHAR(200) DEFAULT '',
  city VARCHAR(80) DEFAULT '',
  state VARCHAR(80) DEFAULT 'Selangor',
  postcode VARCHAR(16) DEFAULT '',
  country_code VARCHAR(4) DEFAULT 'MYS',
  bank_name VARCHAR(120) DEFAULT '',
  bank_account_no VARCHAR(60) DEFAULT '',
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO billing_company_profile (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS billing_customers (
  id BIGSERIAL PRIMARY KEY,
  tenant_code VARCHAR(64) UNIQUE NOT NULL,
  reseller_id VARCHAR(64),
  legal_name VARCHAR(200) NOT NULL,
  id_type VARCHAR(16) NOT NULL DEFAULT 'BRN', -- BRN | NRIC | PASSPORT | ARMY
  id_number VARCHAR(60) DEFAULT '',
  tin_no VARCHAR(40) DEFAULT 'EI00000000010', -- LHDN default for General Public B2C
  sst_reg_no VARCHAR(40) DEFAULT 'NA',
  email VARCHAR(160),
  phone VARCHAR(40),
  address_line1 VARCHAR(200),
  city VARCHAR(80),
  state VARCHAR(80),
  postcode VARCHAR(16),
  country_code VARCHAR(4) DEFAULT 'MYS',
  payment_terms_days INT NOT NULL DEFAULT 14,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS billing_quotations (
  id BIGSERIAL PRIMARY KEY,
  quote_no VARCHAR(40) UNIQUE NOT NULL,
  tenant_code VARCHAR(64),
  reseller_id VARCHAR(64),
  company_name VARCHAR(200) NOT NULL,
  contact_email VARCHAR(160),
  currency_code VARCHAR(4) NOT NULL DEFAULT 'MYR',
  items_json JSONB NOT NULL DEFAULT '[]'::jsonb, -- each item: {desc, qty, unit_price, tax_type, tax_rate}
  subtotal_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  tax_6_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  tax_8_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  total_tax_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  total_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  status VARCHAR(24) NOT NULL DEFAULT 'Draft', -- Draft | Sent | Approved | Converted | Expired
  valid_until DATE,
  notes TEXT,
  created_by VARCHAR(120),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS billing_invoices (
  id BIGSERIAL PRIMARY KEY,
  invoice_no VARCHAR(40) UNIQUE NOT NULL,
  myinvois_type_code VARCHAR(4) NOT NULL DEFAULT '01', -- 01 = Invoice
  quote_id BIGINT REFERENCES billing_quotations(id) ON DELETE SET NULL,
  tenant_code VARCHAR(64) NOT NULL,
  reseller_id VARCHAR(64),
  company_name VARCHAR(200) NOT NULL,
  invoice_type VARCHAR(24) NOT NULL DEFAULT 'TaxInvoice', -- TaxInvoice | Recurring | TopUp
  currency_code VARCHAR(4) NOT NULL DEFAULT 'MYR',
  exchange_rate NUMERIC(12,6) NOT NULL DEFAULT 1.000000,
  items_json JSONB NOT NULL DEFAULT '[]'::jsonb,
  subtotal_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  tax_6_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00, -- Telecom Service Tax (6%)
  tax_8_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00, -- General Service Tax (8%)
  total_tax_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  rounding_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  total_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  paid_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  credited_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  debited_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  balance_due_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  status VARCHAR(24) NOT NULL DEFAULT 'Unpaid', -- Unpaid | Partial | Paid | Void | Overdue
  due_date DATE,
  is_consolidated BOOLEAN NOT NULL DEFAULT FALSE,
  myinvois_uuid VARCHAR(100),
  myinvois_status VARCHAR(24) DEFAULT 'Pending', -- Pending | Validated | Rejected | Exempt
  myinvois_json JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Unified Credit Note (02), Debit Note (03), and Refund Note (04)
CREATE TABLE IF NOT EXISTS billing_adjustments (
  id BIGSERIAL PRIMARY KEY,
  doc_no VARCHAR(40) UNIQUE NOT NULL,
  myinvois_type_code VARCHAR(4) NOT NULL, -- 02 = Credit Note | 03 = Debit Note | 04 = Refund Note
  invoice_id BIGINT REFERENCES billing_invoices(id) ON DELETE SET NULL,
  original_invoice_no VARCHAR(40),
  tenant_code VARCHAR(64) NOT NULL,
  reason TEXT NOT NULL,
  subtotal_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  tax_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  total_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  status VARCHAR(24) NOT NULL DEFAULT 'Issued', -- Draft | Issued | Applied | Void
  myinvois_uuid VARCHAR(100),
  created_by VARCHAR(120),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS billing_payments (
  id BIGSERIAL PRIMARY KEY,
  payment_no VARCHAR(40) UNIQUE NOT NULL,
  invoice_id BIGINT REFERENCES billing_invoices(id) ON DELETE SET NULL,
  tenant_code VARCHAR(64) NOT NULL,
  method VARCHAR(32) NOT NULL, -- FPX | DuitNow | Stripe | BankTransfer | Cash | Cheque | CreditNote
  reference_no VARCHAR(120),
  amount_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  paid_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  verified_by VARCHAR(120),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS billing_wallet_ledger (
  id BIGSERIAL PRIMARY KEY,
  tenant_code VARCHAR(64) NOT NULL,
  entry_type VARCHAR(24) NOT NULL, -- TopUp | CdrDebit | CreditNote | Refund | Adjustment
  amount_myr NUMERIC(12,2) NOT NULL,
  balance_after_myr NUMERIC(12,2) NOT NULL DEFAULT 0.00,
  reference_id VARCHAR(120),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_billing_customers_tenant ON billing_customers(tenant_code);
CREATE INDEX IF NOT EXISTS idx_billing_quotes_tenant ON billing_quotations(tenant_code);
CREATE INDEX IF NOT EXISTS idx_billing_invoices_tenant ON billing_invoices(tenant_code);
CREATE INDEX IF NOT EXISTS idx_billing_adj_tenant ON billing_adjustments(tenant_code);
CREATE INDEX IF NOT EXISTS idx_billing_payments_tenant ON billing_payments(tenant_code);
CREATE INDEX IF NOT EXISTS idx_billing_wallet_tenant ON billing_wallet_ledger(tenant_code);
