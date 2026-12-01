module modules.helpers.tripwire;

import modules.helpers.model;
import modules.helpers.registry;
import ui.context;

/// Damaged helpers relevant to an action (all damaged helpers when `relevantHelperIds` is empty).
HelperEntry[] damagedHelpersFor(string[] relevantHelperIds)
{
    auto all = collectAllHelpers();
    HelperEntry[] tripped;
    foreach (h; all)
    {
        if (h.health != HelperHealth.damaged)
            continue;
        if (relevantHelperIds.length == 0)
        {
            tripped ~= h;
            continue;
        }
        foreach (wanted; relevantHelperIds)
        {
            if (h.id == wanted)
            {
                tripped ~= h;
                break;
            }
        }
    }
    return tripped;
}

/// In-context DevCentr tripwire warning: call right before an action that would trip over a
/// damaged OS/system state (e.g. launching a repo terminal or running an installer while
/// Windows Explorer PATH truncation is active and unprotected).
///
/// Unlike transient VS Code toast notifications, this surfaces the exact breaking condition
/// inline and offers a direct jump to the full-page Helpers audit board. The helper sweep runs
/// in the background so opening a page never blocks the window.
void warnIfDamagedHelperBlocksAction(string actionDescription, string[] relevantHelperIds,
    void delegate() openHelpersPage = null)
{
    HelperEntry[] tripped;
    runAsync("helper-tripwire", () { tripped = damagedHelpersFor(relevantHelperIds); }, (string err) {
        if (err.length || tripped.length == 0)
            return;
        string msg = "Before " ~ actionDescription ~ ", DevCentr detected a system issue that may break this action:\n\n";
        foreach (t; tripped)
            msg ~= "• " ~ t.title ~ " [" ~ t.statusBadge ~ "]: " ~ t.problemSummary ~ "\n";
        if (openHelpersPage is null)
        {
            uiMessage("System Helper Alert", msg);
            return;
        }
        msg ~= "\nOpen the Helpers page to audit the full status and launch the PlayTime fix?";
        if (uiConfirm("System Helper Alert", msg))
            openHelpersPage();
    });
}
