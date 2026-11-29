module modules.helpers.model;

import std.algorithm : sort;

/// Live operational health of a background Helper (sorted damaged-first on the Helpers page).
enum HelperHealth : int
{
    damaged = 0,    /// Broken, crashing, or critical OS failure active
    alert = 1,      /// Warning / approaching breaking edge case / stale state
    inactive = 2,   /// Installed but currently stopped or disabled
    healthy = 3,    /// Running / active and passing checks
    available = 4,  /// Not installed yet (featured / installable via PlayTime)
}

/// Broad taxonomy expanding past "daemons" to OS hooks, watchers, guards, and extensions.
enum HelperKind : string
{
    osHook = "OS Hook",
    daemon = "Daemon",
    watcher = "Watcher",
    guard = "Guard",
    extension = "Extension",
}

/// One card on DevCentr's full-page Helpers status & audit board.
struct HelperEntry
{
    string id;
    string title;
    HelperKind kind = HelperKind.daemon;
    string shortDescription;    /// 1-2 sentence human summary (Windhawk-card style)
    HelperHealth health = HelperHealth.available;
    string statusBadge;         /// e.g. "DAMAGED", "ALERT", "RUNNING", "STOPPED", "AVAILABLE"
    string problemSummary;      /// Non-empty when damaged or alerted (shown inline on card)
    string[] auditDetails;      /// Structured diagnostic lines for the Details audit view
    bool installed = false;
    bool enabled = false;
    bool supportsToggle = false;
    string playtimePlaybook;    /// PlayTime (.cmk) playbook for install/resume/retry
    string docsUrl;
}

/// Sort helpers so damaged and alerted items always pin to the top, followed by installed then available.
void sortHelpersByUrgency(HelperEntry[] entries) pure @safe
{
    entries.sort!((a, b) {
        if (a.health != b.health)
            return cast(int) a.health < cast(int) b.health;
        return a.title < b.title;
    });
}

/// Count helpers that are currently damaged or alerted (drives sidebar indicator badge).
size_t countAttentionHelpers(const(HelperEntry)[] entries) pure nothrow @safe
{
    size_t n = 0;
    foreach (e; entries)
    {
        if (e.health == HelperHealth.damaged || e.health == HelperHealth.alert)
            n++;
    }
    return n;
}

unittest
{
    HelperEntry[] list = [
        HelperEntry("a", "Zebra Healthy", HelperKind.daemon, "ok", HelperHealth.healthy),
        HelperEntry("b", "Alpha Available", HelperKind.watcher, "avail", HelperHealth.available),
        HelperEntry("c", "Beta Damaged", HelperKind.osHook, "broken", HelperHealth.damaged),
        HelperEntry("d", "Gamma Alert", HelperKind.guard, "warn", HelperHealth.alert),
    ];
    sortHelpersByUrgency(list);
    assert(list[0].id == "c");
    assert(list[1].id == "d");
    assert(list[2].id == "a");
    assert(list[3].id == "b");
    assert(countAttentionHelpers(list) == 2);
}
