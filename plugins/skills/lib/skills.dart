/// Skills plugin entrypoint (proposal_skills_plugin stage 1).
///
/// The generated `lib/generated/plugins.g.dart` calls [createSkillsPlugin] and
/// hands the instance to the registry in the build-time order.
library;

import 'src/skills_plugin.dart';

export 'src/skills_client.dart'
    show
        SkillDetail,
        SkillSummary,
        SkillsClient,
        isValidSkillId,
        skillIdPattern,
        validateSkillId;
export 'src/skills_edit_dialog.dart'
    show SkillEditResult, SkillsEditDialog, SkillsFilePicker;
export 'src/skills_l10n.dart'
    show
        skillsArbBundles,
        skillsArbNamespace,
        skillsErrorText,
        skillsText;
export 'src/skills_plugin.dart' show SkillsPlugin, createSkillsPlugin;
export 'src/skills_screen.dart' show SkillsScreen;
