module modules.helpers.tripwire;

import dlangui;
import modules.helpers.model;
import modules.helpers.registry;
import std.conv : to;

/// In-context DevCentr tripwire warning: call right before an action that would trip over a
/// damaged OS/system state (e.g. launching a repo terminal or running an installer while
/// Windows Explorer PATH truncation is active and unprotected).
///
/// Unlike transient VS Code toast notifications, this surfaces the exact breaking condition
/// inline and offers a direct jump to the full-page Helpers audit board.
bool warnIfDamagedHelperBlocksAction(
    Window win,
    string actionDescription,
    string[] relevantHelperIds,
    void delegate() openHelpersPage = null
)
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

    if (tripped.length == 0)
        return false;

    if (win !is null)
    {
        string msg = "Before " ~ actionDescription ~ ", DevCentr detected a system issue that may break this action:\n\n";
        foreach (t; tripped)
        {
            msg ~= "• " ~ t.title ~ " [" ~ t.statusBadge ~ "]: " ~ t.problemSummary ~ "\n";
        }
        msg ~= "\nOpen the Helpers page in DevCentr to audit the full status and launch the PlayTime fix.";
        win.showMessageBox(to!dstring("System Helper Alert"), to!dstring(msg));
        if (openHelpersPage !is null)
            openHelpersPage();
    }
    return true;
}
