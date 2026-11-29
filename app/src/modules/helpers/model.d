module modules.helpers.model;

import std.algorithm : canFind, sort, startsWith;
import std.array : split;
import std.string : strip, toLower;

/// Live operational health of a Helper (sorted damaged-first on the Helpers page).
enum HelperHealth : int
{
    damaged = 0,    /// Broken, crashing, or critical OS failure active
    alert = 1,      /// Warning / approaching breaking edge case / stale state
    inactive = 2,   /// Installed but currently stopped or disabled
    healthy = 3,    /// Running / active and passing checks
    available = 4,  /// Not installed yet (installable via PlayTime / WinGet)
}

/// Composable Axis 2: Execution model / lifecycle (*how* a Helper runs).
enum HelperRuntime : string
{
    daemon = "daemon",      /// Long-running background process
    hook = "hook",          /// In-process or event-driven intercept (Explorer IAT, git hook)
    watcher = "watcher",    /// Periodic or live telemetry monitor
    static_ = "static",     /// Zero-runtime declarative shim / config artifact
}

/// Composable Axis 3: Purpose / job (*what* a Helper does for the user).
enum HelperRole : string
{
    fix = "fix",                 /// Mitigates an OS or platform defect
    guard = "guard",             /// Prevents bad state or regressions
    sync = "sync",               /// Keeps rules, repos, or state aligned
    coordinator = "coordinator", /// Serializes or orchestrates multi-step work
    diagnostics = "diagnostics", /// Observes, measures, and explains health/performance
}

/// 3-axis Helper typology combining:
///   1. Hierarchical `layers` (where it operates: e.g. `system/os`, `system/desktop`, `system/shell`,
///      `workspace/git`, `workspace/rules`, `workspace/install`, `network/local-http`, `network/web`, `app/ide`)
///   2. Composable `runtimes` (`daemon`, `hook`, `watcher`, `static`)
///   3. Composable `roles` (`fix`, `guard`, `sync`, `coordinator`, `diagnostics`)
///
/// Example: `system/os` + `hook` + `fix` (Explorer PATH Fix) vs. `workspace/install` + `network/local-http` + `daemon` + `coordinator`.
struct HelperTaxonomy
{
    string[] layers;          /// Hierarchical slash-separated paths (e.g. "system/os", "network/local-http")
    HelperRuntime[] runtimes; /// Composable execution models
    HelperRole[] roles;       /// Composable user-facing roles

    /// Human-readable compact tag string for card chips.
    string[] allTagTokens() const pure @safe
    {
        string[] tags;
        foreach (l; layers) tags ~= l;
        foreach (r; runtimes) tags ~= cast(string) r;
        foreach (rl; roles) tags ~= cast(string) rl;
        return tags;
    }

    /// True if `token` matches a hierarchical layer prefix (`system` matches `system/os`),
    /// an exact layer (`system/os`), a runtime (`daemon`), or a role (`fix`).
    bool matchesToken(string rawToken) const pure @safe
    {
        string t = rawToken.strip().toLower();
        if (t.length == 0) return true;
        foreach (l; layers)
        {
            string ll = l.toLower();
            if (ll == t || ll.startsWith(t ~ "/"))
                return true;
        }
        foreach (r; runtimes)
        {
            if ((cast(string) r).toLower() == t)
                return true;
        }
        foreach (rl; roles)
        {
            if ((cast(string) rl).toLower() == t)
                return true;
        }
        return false;
    }
}

/// One card on DevCentr's full-page Helpers status & audit board.
struct HelperEntry
{
    string id;
    string title;
    HelperTaxonomy taxonomy;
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

/// Space-separated AND search across title, description, problem summary, AND hierarchical/composable tags.
/// Example: `system daemon` matches only helpers in `system/*` that run as a `daemon`.
bool matchesHelperQuery(const ref HelperEntry entry, string rawQuery) pure @safe
{
    string q = rawQuery.strip().toLower();
    if (q.length == 0) return true;

    foreach (tok; q.split(" "))
    {
        string t = tok.strip();
        if (t.length == 0) continue;
        bool hit = entry.taxonomy.matchesToken(t)
            || entry.title.toLower().canFind(t)
            || entry.shortDescription.toLower().canFind(t)
            || entry.problemSummary.toLower().canFind(t)
            || entry.statusBadge.toLower().canFind(t);
        if (!hit) return false;
    }
    return true;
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
    HelperEntry sysFix;
    sysFix.id = "explorer-path-fix";
    sysFix.title = "Explorer PATH Fix";
    sysFix.taxonomy = HelperTaxonomy(["system/os"], [HelperRuntime.hook, HelperRuntime.watcher], [HelperRole.fix]);
    sysFix.health = HelperHealth.damaged;

    HelperEntry webDaemon;
    webDaemon.id = "web-svc";
    webDaemon.title = "Local API Service";
    webDaemon.taxonomy = HelperTaxonomy(["network/local-http"], [HelperRuntime.daemon], [HelperRole.coordinator]);
    webDaemon.health = HelperHealth.healthy;

    // Hierarchical prefix match: `system` matches `system/os`, does NOT match `network/local-http`
    assert(matchesHelperQuery(sysFix, "system"));
    assert(matchesHelperQuery(sysFix, "system/os"));
    assert(matchesHelperQuery(sysFix, "system hook"));
    assert(!matchesHelperQuery(sysFix, "system daemon"));
    assert(matchesHelperQuery(webDaemon, "network daemon"));
    assert(!matchesHelperQuery(webDaemon, "system daemon"));

    auto arr = [webDaemon, sysFix];
    sortHelpersByUrgency(arr);
    assert(arr[0].id == "explorer-path-fix");
    assert(countAttentionHelpers(arr) == 1);
}
