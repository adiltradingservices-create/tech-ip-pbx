import '../../modules/billing_packages/billing_packages_module.dart';
import '../../modules/extensions_did/extensions_did_module.dart';
import '../../modules/sip_trunks/sip_trunks_module.dart';
import '../../modules/automations/automations_module.dart';
import '../../modules/ai_command_center/ai_command_center_module.dart';
import '../../modules/device_provisioning/device_provisioning_module.dart';
import '../../modules/call_queues_ivr/call_queues_ivr_module.dart';
import '../../modules/ai_voicebot/ai_voicebot_module.dart';
import '../../modules/whatsapp_omnichannel/whatsapp_omnichannel_module.dart';
import '../../modules/call_recording/call_recording_module.dart';
import '../../modules/ai_builder/ai_builder_module.dart';
import '../../modules/brand_studio/brand_studio_module.dart';
import '../../modules/overview/overview_module.dart';
import '../../modules/softphone/softphone_module.dart';
import '../../modules/tenant_billing/tenant_billing_module.dart';
import '../../modules/wallboard/wallboard_module.dart';
import 'pbx_module_registry.dart';

/// Single plug-and-play manifest for all installed Techskoop Cloud PBX modules.
/// To add a new feature (e.g., WhatsApp Business, AI Voicebot, Call Recording),
/// create a PbxModule in `lib/modules/<feature>/` and add one entry below.
void installDefaultPbxModules() {
  PbxModuleRegistry.instance.registerAll([
    SoftphoneModule(),
    OverviewModule(),
    WallboardModule(),
    WhatsAppOmnichannelModule(),
    CallRecordingModule(),
    AiBuilderModule(),
    CallQueuesIvrModule(),
    AiVoicebotModule(),
    TenantBillingModule(),
    AiCommandCenterModule(),
    BrandStudioModule(),
    DeviceProvisioningModule(),
    ExtensionsDidModule(),
        SipTrunksModule(),
  AutomationsModule(),
    BillingPackagesModule(),
  ]);
}