ALTER TABLE tenants
  ADD COLUMN IF NOT EXISTS sip_domain VARCHAR(255) NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS extension_count INT NOT NULL DEFAULT 10,
  ADD COLUMN IF NOT EXISTS did_count INT NOT NULL DEFAULT 2,
  ADD COLUMN IF NOT EXISTS voice_channels INT NOT NULL DEFAULT 4,
  ADD COLUMN IF NOT EXISTS trunk_status VARCHAR(32) NOT NULL DEFAULT 'Provisioning';

UPDATE tenants
SET sip_domain = 'alphatech.pbx.techskoop.my',
    extension_count = 45,
    did_count = 30,
    voice_channels = 10,
    trunk_status = 'Registered'
WHERE code = 'TEN-001';

UPDATE tenants
SET sip_domain = 'kaparfleet.pbx.techskoop.my',
    extension_count = 20,
    did_count = 10,
    voice_channels = 5,
    trunk_status = 'Testing'
WHERE code = 'TEN-002';

UPDATE tenants
SET sip_domain = 'smartretail.pbx.techskoop.my',
    extension_count = 12,
    did_count = 5,
    voice_channels = 4,
    trunk_status = 'Provisioning'
WHERE code = 'TEN-003';