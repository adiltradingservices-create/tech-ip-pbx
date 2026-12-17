CREATE TABLE IF NOT EXISTS pbx_extensions (
  id SERIAL PRIMARY KEY,
  tenant_code VARCHAR(32) NOT NULL DEFAULT 'TEN-001',
  tenant_name VARCHAR(255) NOT NULL,
  sip_domain VARCHAR(255) NOT NULL,
  extension_number VARCHAR(16) NOT NULL,
  display_name VARCHAR(128) NOT NULL,
  sip_password VARCHAR(64) NOT NULL,
  outbound_caller_id VARCHAR(32) NOT NULL DEFAULT '',
  device_type VARCHAR(64) NOT NULL DEFAULT 'Softphone (Mobile/Desktop)',
  registration_status VARCHAR(32) NOT NULL DEFAULT 'Registered',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO pbx_extensions (
  tenant_code, tenant_name, sip_domain, extension_number, display_name,
  sip_password, outbound_caller_id, device_type, registration_status
)
VALUES
  ('TEN-001', 'Alpha Tech Networks Sdn. Bhd.', 'alphatech.pbx.techskoop.my', '101', 'NOC Reception Desk', 'TSk#9410Alpha', '+603-3250-8801', 'Yealink T46U IP Phone', 'Registered'),
  ('TEN-001', 'Alpha Tech Networks Sdn. Bhd.', 'alphatech.pbx.techskoop.my', '102', 'Field Dispatch Lead', 'TSk#7721Alpha', '+603-3250-8802', 'Techskoop Mobile App', 'Registered'),
  ('TEN-002', 'Kapar Logistics & Fleet', 'kaparfleet.pbx.techskoop.my', '201', 'Fleet Operations Hotline', 'TSk#5582Kapar', '+603-3250-9100', 'Desktop Softphone', 'Offline')
ON CONFLICT DO NOTHING;