module modules.helpers.registry;

import modules.helpers.model;
import modules.helpers.scm_adapter : WatchedServiceSpec, probeWindowsService;
import modules.system_overview.windows_path_setup : probeWindowsPathSetup;
import std.algorithm : canFind;
import std.datetime.systime : Clock, SysTime;
import std.file : exists, readText;
import std.format : format;
import std.json : JSONType, parseJSON;
import std.path : buildPath;
import std.process : Config, environment, execute;
import std.string : strip, toLower;

/// Collect live health snapshots for all known system Helpers with 3-axis typology tags:
///   - Hierarchical `layers` (`system/os`, `system/desktop`, `system/shell`, `workspace/git`, `workspace/rules`, `workspace/install`, `network/local-http`)
///   - Composable `runtimes` (`daemon`, `hook`, `watcher`, `static`)
///   - Composable `roles` (`fix`, `guard`, `sync`, `coordinator`, `diagnostics`)
HelperEntry[] collectAllHelpers()
{
    HelperEntry[] items;
    items ~= probeExplorerPathFixHelper();
    items ~= probeEncodingGuardHelper();
    items ~= probeHiveWatchHelper();
    items ~= probeRulesDaemonHelper();
    items ~= probeInstallCoordinatorHelper();
    items ~= probePerfalyzerHelper();
    sortHelpersByUrgency(items);
    return items;
}

/// Probe 1: Windows Explorer PATH Fix (`system/os` + `system/shell` | `hook`, `watcher` | `fix`).
private HelperEntry probeExplorerPathFixHelper()
{
    HelperEntry h;
    h.id = "explorer-path-fix";
    h.title = "Explorer PATH Fix";
    h.taxonomy = HelperTaxonomy(
        ["system/os", "system/shell"],
        [HelperRuntime.hook, HelperRuntime.watcher],
        [HelperRole.fix, HelperRole.diagnostics]
    );
    h.shortDescription = "Keeps Windows Explorer from silently dropping your User PATH past 4,094 characters by wrapping RegenerateUserEnvironment (separate package from dev-centr/pathman).";
    h.playtimePlaybook = `dev-centr/pathman/playbooks/install-explorer-path-fix.cmk`;
    h.docsUrl = "https://docs.devcentr.org/general-knowledge/reference/windows-path-truncation/";

    version (Windows)
    {
        auto st = probeWindowsPathSetup();
        h.installed = st.cliInstalled || st.logonTaskInstalled;
        h.enabled = st.hookActive;
        bool isIncompatible = (st.compatVerdict == "incompatible");
        h.supportsToggle = st.cliInstalled && !isIncompatible;

        h.auditDetails ~= format("Registry PATH: Machine %d + User %d = %d chars (cliff: 4,094)",
            st.machineLength, st.userLength, st.combinedLength);
        h.auditDetails ~= format("Dropped User entries in current process: %d", st.droppedUserEntries);
        h.auditDetails ~= format("Standalone CLI installed: %s | Logon task: %s | Active Explorer hook: %s",
            st.cliInstalled ? "yes" : "no",
            st.logonTaskInstalled ? "yes" : "no",
            st.hookActive ? "yes" : "no");
        if (st.compatVerdict != "unknown")
        {
            h.auditDetails ~= format("Compatibility [%s]: %s", st.compatVerdict, st.compatSummary);
        }

        bool hasCritical = false;
        bool hasWarn = false;
        foreach (w; st.warnings)
        {
            h.auditDetails ~= format("[%s] %s — %s", w.severity, w.title, w.action);
            if (w.severity == "critical") hasCritical = true;
            else if (w.severity == "warning") hasWarn = true;
        }

        if (isIncompatible)
        {
            h.health = HelperHealth.alert;
            h.statusBadge = "INCOMPATIBLE";
            h.problemSummary = st.compatSummary.length ? st.compatSummary : "Explorer hook is incompatible with this Windows build or architecture.";
        }
        else if (hasCritical)
        {
            h.health = HelperHealth.damaged;
            h.statusBadge = "DAMAGED";
            h.problemSummary = st.warnings.length ? st.warnings[0].title : "User PATH is being silently dropped by Windows Explorer.";
        }
        else if (hasWarn)
        {
            h.health = HelperHealth.alert;
            h.statusBadge = "ALERT";
            h.problemSummary = st.warnings.length ? st.warnings[0].title : "PATH is approaching Windows' 4,094-char truncation cliff.";
        }
        else if (st.hookActive)
        {
            h.health = HelperHealth.healthy;
            h.statusBadge = "RUNNING";
        }
        else if (h.installed)
        {
            h.health = HelperHealth.inactive;
            h.statusBadge = "STOPPED";
            h.problemSummary = "Installed, but hook is not active in the current Explorer session.";
        }
        else
        {
            h.health = HelperHealth.available;
            h.statusBadge = "AVAILABLE";
        }
    }
    else
    {
        h.health = HelperHealth.available;
        h.statusBadge = "WINDOWS ONLY";
        h.auditDetails ~= "Not needed on non-Windows operating systems.";
    }
    return h;
}

/// Probe 2: UTF-8 Encoding Guard (`workspace/git` | `hook` | `guard`).
private HelperEntry probeEncodingGuardHelper()
{
    HelperEntry h;
    h.id = "encoding-guard";
    h.title = "UTF-8 Encoding Guard";
    h.taxonomy = HelperTaxonomy(
        ["workspace/git"],
        [HelperRuntime.hook],
        [HelperRole.guard]
    );
    h.shortDescription = "Global git pre-commit guard that blocks double-encoded UTF-8 mojibake from Windows PowerShell 5.1 writes.";
    h.docsUrl = "https://docs.devcentr.org/";

    try
    {
        auto r = execute(["git", "config", "--global", "core.hooksPath"], null, Config.suppressConsole);
        string hp = r.output.strip();
        if (r.status == 0 && hp.length > 0 && hp.toLower.canFind("encoding-guard"))
        {
            h.installed = true;
            h.enabled = true;
            if (exists(hp))
            {
                h.health = HelperHealth.healthy;
                h.statusBadge = "ACTIVE";
                h.auditDetails ~= "core.hooksPath = " ~ hp;
            }
            else
            {
                h.health = HelperHealth.damaged;
                h.statusBadge = "DAMAGED";
                h.problemSummary = "Global core.hooksPath points to a missing directory.";
                h.auditDetails ~= "Missing hooks directory: " ~ hp;
            }
        }
        else
        {
            h.health = HelperHealth.available;
            h.statusBadge = "AVAILABLE";
            h.auditDetails ~= "git core.hooksPath is not pointed at encoding-guard.";
        }
    }
    catch (Exception e)
    {
        h.health = HelperHealth.inactive;
        h.statusBadge = "UNKNOWN";
        h.auditDetails ~= "git probe error: " ~ e.msg;
    }
    return h;
}

/// Probe 3: Hive Watch (`workspace/git` | `watcher` | `sync`).
private HelperEntry probeHiveWatchHelper()
{
    HelperEntry h;
    h.id = "hive-watch";
    h.title = "Hive Watch";
    h.taxonomy = HelperTaxonomy(
        ["workspace/git"],
        [HelperRuntime.watcher],
        [HelperRole.sync]
    );
    h.shortDescription = "Monitors local git hive remotes on a daily schedule so repos stay fresh without slow fetch-all loops.";
    h.docsUrl = "https://github.com/dev-centr/hive-watch";

    string codeRoot = environment.get("CODE_ROOT", `Z:\code`);
    string statusFile = buildPath(codeRoot, "hive-watch.status.json");
    if (exists(statusFile))
    {
        h.installed = true;
        h.enabled = true;
        try
        {
            auto j = parseJSON(readText(statusFile));
            string checkedAt = ("checkedAt" in j && j["checkedAt"].type == JSONType.string)
                ? j["checkedAt"].str
                : (("lastChecked" in j && j["lastChecked"].type == JSONType.string) ? j["lastChecked"].str : "");
            h.auditDetails ~= "Status file: " ~ statusFile;
            if (checkedAt.length > 0)
            {
                h.auditDetails ~= "Last checked: " ~ checkedAt;
                try
                {
                    auto ts = SysTime.fromISOExtString(checkedAt);
                    auto ageHours = (Clock.currTime() - ts).total!"hours";
                    if (ageHours > 48)
                    {
                        h.health = HelperHealth.alert;
                        h.statusBadge = "STALE";
                        h.problemSummary = format("Hive status is %d hours old — scheduled watch may not be running.", ageHours);
                    }
                    else
                    {
                        h.health = HelperHealth.healthy;
                        h.statusBadge = "HEALTHY";
                    }
                }
                catch (Exception)
                {
                    h.health = HelperHealth.healthy;
                    h.statusBadge = "HEALTHY";
                }
            }
            else
            {
                h.health = HelperHealth.healthy;
                h.statusBadge = "HEALTHY";
            }
        }
        catch (Exception e)
        {
            h.health = HelperHealth.damaged;
            h.statusBadge = "DAMAGED";
            h.problemSummary = "hive-watch.status.json is unreadable or corrupt.";
            h.auditDetails ~= e.msg;
        }
    }
    else
    {
        h.health = HelperHealth.available;
        h.statusBadge = "AVAILABLE";
        h.auditDetails ~= "Expected status file not found: " ~ statusFile;
    }
    return h;
}

/// Probe 4: Rules Manager daemon (`workspace/rules` | `daemon` | `sync`).
private HelperEntry probeRulesDaemonHelper()
{
    HelperEntry h;
    h.id = "rulesd";
    h.title = "Rules Manager (rulesd)";
    h.taxonomy = HelperTaxonomy(
        ["workspace/rules"],
        [HelperRuntime.daemon],
        [HelperRole.sync]
    );
    h.shortDescription = "Composes and syncs shared agent rules and skill links across harnesses when canonical rule repos change.";
    h.docsUrl = "https://github.com/dev-centr/rules-manager";

    bool running = isProcessRunning("rulesd");
    if (running)
    {
        h.installed = true;
        h.enabled = true;
        h.health = HelperHealth.healthy;
        h.statusBadge = "RUNNING";
        h.auditDetails ~= "rulesd process detected.";
    }
    else
    {
        bool installed = isCliAvailable("rulesd");
        h.installed = installed;
        h.health = installed ? HelperHealth.inactive : HelperHealth.available;
        h.statusBadge = installed ? "STOPPED" : "AVAILABLE";
        h.auditDetails ~= installed ? "rulesd binary found on PATH, but daemon is not currently running." : "rulesd not installed on PATH.";
    }
    return h;
}

/// Probe 5: Install Coordinator (`workspace/install`, `network/local-http` | `daemon` | `coordinator`).
/// Checks both user-session daemon process AND Windows SCM/NSSM service (`DevCentrInstallCoordinator`).
private HelperEntry probeInstallCoordinatorHelper()
{
    auto scmSpec = WatchedServiceSpec(
        "install-coordinator",
        "DevCentrInstallCoordinator",
        "Install Coordinator",
        "Serializes Windows MSI installations in a background queue (with local UI on 127.0.0.1:17420) so parallel installs never collide on error 1618.",
        ["workspace/install", "network/local-http"],
        [HelperRole.coordinator],
        "https://github.com/dev-centr/install-coordinator"
    );
    auto h = probeWindowsService(scmSpec);
    if (h.installed)
        return h;

    // Fall back to user-session process detection if not registered as an SCM/NSSM service
    bool running = isProcessRunning("install-coordinator");
    if (running)
    {
        h.installed = true;
        h.enabled = true;
        h.health = HelperHealth.healthy;
        h.statusBadge = "RUNNING";
        h.auditDetails ~= "install-coordinator user-session daemon active (UI: http://127.0.0.1:17420/ui).";
    }
    else
    {
        bool installed = isCliAvailable("install-coordinator");
        h.installed = installed;
        h.health = installed ? HelperHealth.inactive : HelperHealth.available;
        h.statusBadge = installed ? "STOPPED" : "AVAILABLE";
        h.auditDetails ~= installed ? "install-coordinator binary present, daemon currently idle/stopped." : "Not installed on PATH or SCM.";
    }
    return h;
}

/// Probe 6: Perfalyzer (`system/desktop` | `watcher` | `diagnostics`).
private HelperEntry probePerfalyzerHelper()
{
    HelperEntry h;
    h.id = "perfalyzer";
    h.title = "Perfalyzer Frame Watch";
    h.taxonomy = HelperTaxonomy(
        ["system/desktop"],
        [HelperRuntime.watcher],
        [HelperRole.diagnostics]
    );
    h.shortDescription = "Analyzes screen recordings and Vanguard-safe Windows display telemetry to diagnose frame-time stutters and capture hook conflicts.";
    h.docsUrl = "https://github.com/Desktop-Tooling/perfalyzer";

    bool installed = isCliAvailable("perfalyzer") || exists(`Z:\code\github.com\Desktop-Tooling\perfalyzer\bin\perfalyzer.exe`);
    h.installed = installed;
    h.health = installed ? HelperHealth.inactive : HelperHealth.available;
    h.statusBadge = installed ? "READY" : "AVAILABLE";
    h.auditDetails ~= installed
        ? "Perfalyzer CLI ready (Phase 2 live ETW watcher plugs directly into this Helper card)."
        : "Install Desktop-Tooling/perfalyzer to enable recording and live frame-timing diagnostics.";
    return h;
}

/// Toggle a helper that supports live enable/disable (e.g. `explorer-path-fix`).
string toggleHelperEnabled(const ref HelperEntry entry, bool enable)
{
    if (entry.id == "explorer-path-fix")
    {
        try
        {
            auto cmd = enable ? ["explorer-path-fix", "apply"] : ["explorer-path-fix", "remove-hook"];
            auto r = execute(cmd, null, Config.suppressConsole);
            return r.output.strip.length ? r.output.strip : (r.status == 0 ? "Updated." : "Command failed.");
        }
        catch (Exception e)
        {
            return "Toggle failed: " ~ e.msg;
        }
    }
    return "Live toggle is not yet wired for " ~ entry.title ~ ". Use PlayTime or the helper CLI.";
}

private bool isCliAvailable(string name)
{
    try
    {
        version (Windows)
            auto r = execute(["where", name], null, Config.suppressConsole);
        else
            auto r = execute(["which", name]);
        return r.status == 0 && r.output.strip.length > 0;
    }
    catch (Exception)
    {
        return false;
    }
}

private bool isProcessRunning(string exeBase)
{
    version (Windows)
    {
        try
        {
            auto r = execute(["tasklist", "/FI", "IMAGENAME eq " ~ exeBase ~ ".exe", "/NH"], null, Config.suppressConsole);
            return r.status == 0 && r.output.toLower.canFind(exeBase.toLower ~ ".exe");
        }
        catch (Exception)
        {
            return false;
        }
    }
    else
    {
        try
        {
            auto r = execute(["pgrep", "-x", exeBase]);
            return r.status == 0;
        }
        catch (Exception)
        {
            return false;
        }
    }
}
