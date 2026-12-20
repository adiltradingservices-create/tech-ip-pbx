const crypto = require('crypto');
const db = require('../db');
const { getPbxConfig } = require('../config/pbxEnv');
const { generatePromptWav } = require('./ttsGenerator');
const provisioner = require('./provisioner');

function slugifyDomain(companyName, baseDomain) {
  const slug = String(companyName || 'client')
    .toLowerCase()
    .replace(/[^a-z0-9]/g, '')
    .slice(0, 14) || 'client';
  return `${slug}.${baseDomain}`;
}

function buildRuleBasedPlan(input = {}) {
  const cfg = getPbxConfig();
  const promptText = String(input.prompt || input.requirements || '').trim();
  const companyName = String(input.company_name || 'New Cloud PBX Client').trim();
  const contactEmail = String(input.contact_email || '').trim().toLowerCase();
  const sipDomain = (input.sip_domain && input.sip_domain.trim())
    ? input.sip_domain.trim().toLowerCase()
    : slugifyDomain(companyName, cfg.pbxDomain);

  // Extract requested seat/extension count from prompt (default 3)
  const countMatch = promptText.match(/(\d{1,2})\s*(extensions?|users?|staff|seats?|agents?)/i);
  const targetCount = Math.min(Math.max(countMatch ? Number(countMatch[1]) : 3, 2), 25);

  const deptKeywords = [
    { key: 'sales', label: 'Sales Team', digit: '1', rgExt: '601' },
    { key: 'support', label: 'Customer Support', digit: '2', rgExt: '602' },
    { key: 'billing', label: 'Billing & Accounts', digit: '3', rgExt: '603' },
    { key: 'dispatch', label: 'Operations Dispatch', digit: '4', rgExt: '604' },
  ];

  const matchedDepts = deptKeywords.filter((d) => new RegExp(`\\b${d.key}\\b`, 'i').test(promptText));
  const activeDepts = matchedDepts.length > 0
    ? matchedDepts
    : [deptKeywords[0], deptKeywords[1]];

  const extensions = [];
  for (let i = 0; i < targetCount; i++) {
    const extNum = String(101 + i);
    const dept = activeDepts[i % activeDepts.length];
    extensions.push({
      extension: extNum,
      display_name: i === 0 ? 'Reception Desk' : `${dept.label} ${Math.floor(i / activeDepts.length) + 1}`,
      email: i === 0 && contactEmail ? contactEmail : `ext${extNum}@${sipDomain}`,
    });
  }

  const ringGroups = activeDepts.map((dept, idx) => {
    const members = extensions
      .filter((_, extIdx) => extIdx % activeDepts.length === idx)
      .map((e) => e.extension);
    return {
      name: dept.label,
      extension: dept.rgExt,
      strategy: 'simultaneous',
      timeout: 25,
      members: members.length > 0 ? members : [extensions[0].extension],
    };
  });

  const menuLines = activeDepts.map((d) => `press ${d.digit} for ${d.label}`).join(', ');
  const greetingText = `Thank you for calling ${companyName}. Please ${menuLines}, or hold the line to speak with our reception desk.`;

  const ivrMenus = [
    {
      name: `${companyName} Main IVR`,
      extension: '800',
      greeting_text: greetingText,
      options: activeDepts.map((d, idx) => ({
        digit: d.digit,
        destination: ringGroups[idx].extension,
        description: d.label,
      })),
    },
  ];

  return {
    architect_engine: 'rule-based-v1',
    company_name: companyName,
    contact_email: contactEmail,
    sip_domain: sipDomain,
    timezone: input.timezone || 'Asia/Kuala_Lumpur',
    caller_id_number: input.caller_id_number || '+603-3250-8800',
    extensions,
    ring_groups: ringGroups,
    ivr_menus: ivrMenus,
  };
}

async function generatePlanWithOptionalLlm(input) {
  const basePlan = buildRuleBasedPlan(input);
  const openAiKey = (process.env.OPENAI_API_KEY || '').trim();
  const promptText = String(input.prompt || input.requirements || '').trim();

  if (!openAiKey || !promptText || process.env.AI_ARCHITECT_MODE === 'local') {
    return basePlan;
  }

  try {
    const res = await fetch('https://api.openai.com/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${openAiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: process.env.OPENAI_MODEL || 'gpt-4o-mini',
        response_format: { type: 'json_object' },
        messages: [
          {
            role: 'system',
            content:
              'You are a Cloud IP PBX Architect. Return valid JSON with keys: company_name, sip_domain, extensions (array of {extension, display_name}), ring_groups (array of {name, extension, strategy, timeout, members}), ivr_menus (array of {name, extension, greeting_text, options: [{digit, destination, description}]}). Use 3-digit extensions starting at 101, ring groups at 601, IVR at 800.',
          },
          {
            role: 'user',
            content: `Company: ${basePlan.company_name}\nDomain: ${basePlan.sip_domain}\nRequirements: ${promptText}`,
          },
        ],
      }),
    });

    if (!res.ok) return basePlan;
    const data = await res.json();
    const parsed = JSON.parse(data.choices?.[0]?.message?.content || '{}');
    if (Array.isArray(parsed.extensions) && parsed.extensions.length > 0) {
      return {
        ...basePlan,
        ...parsed,
        architect_engine: 'openai-json-v1',
        contact_email: basePlan.contact_email,
        sip_domain: basePlan.sip_domain,
      };
    }
  } catch (err) {
    console.warn('AI Architect LLM fallback to deterministic planner:', err.message);
  }
  return basePlan;
}

async function createOnboardingPlan(input = {}) {
  const channel = ['web', 'whatsapp', 'api'].includes(input.channel) ? input.channel : 'web';
  const accountType = input.account_type === 'reseller' ? 'reseller' : 'end_user';
  const sessionCode = `AI-${Date.now().toString(36).toUpperCase()}-${crypto.randomBytes(2).toString('hex').toUpperCase()}`;

  const plan = await generatePlanWithOptionalLlm(input);

  const inserted = await db.query(
    `INSERT INTO ai_onboarding_sessions (
      session_code, channel, external_contact_id, contact_name, contact_phone,
      contact_email, account_type, business_profile_json, generated_pbx_plan_json, provisioning_status
    ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9::jsonb, 'ready')
    RETURNING *`,
    [
      sessionCode,
      channel,
      input.external_contact_id || null,
      input.contact_name || plan.company_name,
      input.contact_phone || null,
      plan.contact_email || null,
      accountType,
      JSON.stringify({
        company_name: plan.company_name,
        prompt: input.prompt || input.requirements || '',
        timezone: plan.timezone,
      }),
      JSON.stringify(plan),
    ]
  );

  return inserted.rows[0];
}

async function executeOnboardingSession({ sessionCode, overrides = {} }) {
  const sessRes = await db.query(
    'SELECT * FROM ai_onboarding_sessions WHERE session_code = $1 LIMIT 1',
    [sessionCode]
  );
  if (sessRes.rows.length === 0) {
    throw new Error(`Onboarding session ${sessionCode} not found.`);
  }

  const session = sessRes.rows[0];
  const plan = { ...(session.generated_pbx_plan_json || {}), ...overrides };
  const contactEmail = (overrides.contact_email || session.contact_email || plan.contact_email || '').trim();
  if (!contactEmail) {
    throw new Error('contact_email is required before provisioning.');
  }

  await db.query(
    "UPDATE ai_onboarding_sessions SET provisioning_status = 'provisioning', updated_at = NOW() WHERE id = $1",
    [session.id]
  );

  try {
    // Synthesize custom IVR .wav greetings before creating FusionPBX IVR menus
    const ivrMenus = Array.isArray(plan.ivr_menus) ? [...plan.ivr_menus] : [];
    const generatedAudio = [];

    for (let i = 0; i < ivrMenus.length; i++) {
      const ivr = { ...ivrMenus[i] };
      if (ivr.greeting_text) {
        const wav = await generatePromptWav({
          sipDomain: plan.sip_domain,
          fileName: `ivr_${ivr.extension || 800}_welcome`,
          text: ivr.greeting_text,
        });
        ivr.greet_long = wav.full_path;
        generatedAudio.push(wav);
      }
      ivrMenus[i] = ivr;
    }

    const provisioned = await provisioner.provisionTenant({
      company_name: plan.company_name,
      contact_email: contactEmail,
      admin_password: overrides.admin_password,
      sip_domain: plan.sip_domain,
      reseller_id: overrides.reseller_id || null,
      timezone: plan.timezone || 'Asia/Kuala_Lumpur',
      caller_id_number: plan.caller_id_number || '+603-3250-8800',
      billing_provider: overrides.billing_provider || 'trial',
      extensions: plan.extensions || [],
      ring_groups: plan.ring_groups || [],
      ivr_menus: ivrMenus,
    });

    await db.query(
      `UPDATE ai_onboarding_sessions
       SET provisioning_status = 'completed',
           tenant_code = $1,
           contact_email = $2,
           generated_pbx_plan_json = $3::jsonb,
           error_message = NULL,
           updated_at = NOW()
       WHERE id = $4`,
      [provisioned.tenant.code, contactEmail, JSON.stringify({ ...plan, ivr_menus: ivrMenus }), session.id]
    );

    return {
      session_code: session.session_code,
      generated_audio: generatedAudio,
      ...provisioned,
    };
  } catch (err) {
    await db.query(
      "UPDATE ai_onboarding_sessions SET provisioning_status = 'failed', error_message = $1, updated_at = NOW() WHERE id = $2",
      [err.message, session.id]
    );
    throw err;
  }
}

module.exports = {
  createOnboardingPlan,
  executeOnboardingSession,
};
