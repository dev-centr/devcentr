module modules.helpers.probes;

import modules.helpers.model;
import std.conv : to;
import std.datetime.systime : Clock;
import std.file : append, exists, mkdirRecurse, readText, rename, write;
import std.format : format;
import std.json : JSONType, JSONValue, parseJSON;
import std.path : buildPath, dirName;
import std.process : Config, environment, execute;
import std.string : splitLines, strip;
import std.uri : encodeComponent;

/// Persisted behavioral or human-visual verification attestation, bound to an exact OS build signature.
/// If the OS updates (e.g. Windows UBR increments), the attestation automatically expires to `needs_recheck`.
struct VerificationAttestation
{
    string helperId;
    string kind;            /// "automated_behavioral" | "human_visual"
    bool passed = false;
    string osBuildSignature;
    string verifiedAtIso;
    string note;
}

/// Result returned by the unified probe delegate (`helpersd check-compat` / `helpersd verify`).
struct DelegateProbeResult
{
    string helperId;
    string probeType;        /// "compat" | "verify"
    string evidenceTier;     /// "structural" | "behavioral" | "human_visual"
    string verdict;          /// "compatible" | "untested_build" | "incompatible" | "verified" | "failed" | "needs_recheck"
    string osBuildSignature;
    string summary;
    int exitCode = 0;
    string rawJson;
}

/// Current OS build signature used to bind and invalidate attestations across OS updates.
/// On Windows: "<CurrentBuildNumber>.<UBR>" (e.g. "26300.10075").
string currentOsBuildSignature()
{
    version (Windows)
    {
        import std.windows.registry : Registry, Key, REGSAM;
        try
        {
            Key k = Registry.localMachine.getKey(`SOFTWARE\Microsoft\Windows NT\CurrentVersion`, REGSAM.KEY_READ);
            string buildNum = "";
            uint ubr = 0;
            try buildNum = k.getValue("CurrentBuildNumber").value_SZ().strip(); catch (Exception) {}
            try ubr = k.getValue("UBR").value_DWORD(); catch (Exception) {}
            if (buildNum.length > 0)
                return format("%s.%u", buildNum, ubr);
        }
        catch (Exception)
        {
        }
        return "windows-unknown";
    }
    else
    {
        return "posix";
    }
}

string attestationsFilePath()
{
    version (Windows)
    {
        string base = environment.get("LOCALAPPDATA", "");
        if (base.length == 0)
            base = environment.get("USERPROFILE", ".");
        return buildPath(base, "DevCentr", "helpers", "attestations.json");
    }
    else
    {
        string home = environment.get("HOME", ".");
        return buildPath(home, ".local", "state", "devcentr", "helpers", "attestations.json");
    }
}

/// Append-only JSONL diagnostic log for compat/verify/attestation events (zero telemetry, local Case Reviewer source).
string compatLogFilePath()
{
    return buildPath(dirName(attestationsFilePath()), "compat-log.jsonl");
}

/// Append one structured JSONL line to compat-log.jsonl (never throws).
void appendProbeLogEntry(const ref DelegateProbeResult res, string logPathOverride = "")
{
    try
    {
        string path = logPathOverride.length ? logPathOverride : compatLogFilePath();
        mkdirRecurse(dirName(path));
        JSONValue j = delegateResultToJson(res);
        j["timestampIso"] = Clock.currTime().toISOExtString();
        append(path, j.toString() ~ "\n");
    }
    catch (Exception)
    {
    }
}

/// Read recent human-readable Case Reviewer log lines for a specific Helper.
string[] readProbeLogLinesForHelper(string helperId, size_t maxEntries = 15, string logPathOverride = "")
{
    string path = logPathOverride.length ? logPathOverride : compatLogFilePath();
    if (!exists(path))
        return [];

    string[] matched;
    try
    {
        foreach (line; readText(path).splitLines())
        {
            string s = line.strip();
            if (s.length == 0) continue;
            try
            {
                auto j = parseJSON(s);
                if ("helperId" in j && j["helperId"].type == JSONType.string && j["helperId"].str == helperId)
                {
                    string ts = ("timestampIso" in j && j["timestampIso"].type == JSONType.string) ? j["timestampIso"].str : "";
                    string pt = ("probeType" in j && j["probeType"].type == JSONType.string) ? j["probeType"].str : "probe";
                    string vd = ("verdict" in j && j["verdict"].type == JSONType.string) ? j["verdict"].str : "unknown";
                    string os = ("osBuildSignature" in j && j["osBuildSignature"].type == JSONType.string) ? j["osBuildSignature"].str : "";
                    string sm = ("summary" in j && j["summary"].type == JSONType.string) ? j["summary"].str : "";
                    matched ~= format("[%s] %s -> %s (OS %s): %s", ts, pt, vd, os, sm);
                }
            }
            catch (Exception)
            {
            }
        }
    }
    catch (Exception)
    {
    }

    if (matched.length > maxEntries)
        return matched[$ - maxEntries .. $];
    return matched;
}

/// Build a pre-filled GitHub New Issue URL for reporting a Helper's compatibility/verification result.
/// Contains only OS build, architecture, status, and diagnostic check lines (zero secrets).
string buildGitHubCompatIssueUrl(const ref HelperEntry entry, string osBuild, const(string)[] recentLogs = null)
{
    string repoBase = entry.issueRepoUrl.length ? entry.issueRepoUrl : "https://github.com/dev-centr/devcentr";
    while (repoBase.length > 0 && repoBase[$ - 1] == '/')
        repoBase = repoBase[0 .. $ - 1];

    string title = format("[Compat Report] %s (%s) on OS %s — %s",
        entry.title, entry.id, osBuild, entry.statusBadge);

    string bodyText = "## Compatibility & Verification Report\n\n";
    bodyText ~= format("- **Helper:** `%s` (%s)\n", entry.id, entry.title);
    bodyText ~= format("- **OS Build Signature:** `%s`\n", osBuild);
    bodyText ~= format("- **Helper Status Badge:** `%s`\n", entry.statusBadge);
    bodyText ~= format("- **Verification Kind / State:** `%s` / `%s`\n",
        cast(string) entry.verificationKind, cast(string) entry.verificationState);
    if (entry.verificationSummary.length > 0)
        bodyText ~= format("- **Verification Summary:** %s\n", entry.verificationSummary);
    if (entry.problemSummary.length > 0)
        bodyText ~= format("- **Alert / Problem:** %s\n", entry.problemSummary);

    if (entry.auditDetails.length > 0)
    {
        bodyText ~= "\n### Audit Details\n```text\n";
        foreach (d; entry.auditDetails)
            bodyText ~= d ~ "\n";
        bodyText ~= "```\n";
    }

    if (recentLogs.length > 0)
    {
        bodyText ~= "\n### Recent Probe Log (`compat-log.jsonl`)\n```text\n";
        foreach (l; recentLogs)
            bodyText ~= l ~ "\n";
        bodyText ~= "```\n";
    }

    bodyText ~= "\n### Notes (Optional)\n_Describe what you observed when testing this Helper:_\n";

    // Keep URL well below browser/GitHub ~8KB query limits
    if (bodyText.length > 3500)
        bodyText = bodyText[0 .. 3500] ~ "\n... (truncated — full log in %LOCALAPPDATA%\\DevCentr\\helpers\\compat-log.jsonl)\n";

    return format("%s/issues/new?labels=compatibility&title=%s&body=%s",
        repoBase, encodeComponent(title), encodeComponent(bodyText));
}

/// Load all persisted behavioral & visual attestations.
VerificationAttestation[string] loadAttestations(string pathOverride = "")
{
    VerificationAttestation[string] map;
    string path = pathOverride.length ? pathOverride : attestationsFilePath();
    if (!exists(path))
        return map;
    try
    {
        auto root = parseJSON(readText(path));
        if ("attestations" in root && root["attestations"].type == JSONType.object)
        {
            foreach (k, v; root["attestations"].object)
            {
                VerificationAttestation a;
                a.helperId = k;
                if ("kind" in v && v["kind"].type == JSONType.string) a.kind = v["kind"].str;
                if ("passed" in v) a.passed = (v["passed"].type == JSONType.true_);
                if ("osBuildSignature" in v && v["osBuildSignature"].type == JSONType.string) a.osBuildSignature = v["osBuildSignature"].str;
                if ("verifiedAtIso" in v && v["verifiedAtIso"].type == JSONType.string) a.verifiedAtIso = v["verifiedAtIso"].str;
                if ("note" in v && v["note"].type == JSONType.string) a.note = v["note"].str;
                map[k] = a;
            }
        }
    }
    catch (Exception)
    {
    }
    return map;
}

/// Persist an attestation atomically.
void saveAttestation(const ref VerificationAttestation att, string pathOverride = "")
{
    string path = pathOverride.length ? pathOverride : attestationsFilePath();
    auto map = loadAttestations(path);
    map[att.helperId] = att;

    mkdirRecurse(dirName(path));
    JSONValue root = JSONValue.emptyObject;
    root["schemaVersion"] = "1.0.0";
    JSONValue obj = JSONValue.emptyObject;
    foreach (k, a; map)
    {
        JSONValue o = JSONValue.emptyObject;
        o["kind"] = a.kind;
        o["passed"] = a.passed;
        o["osBuildSignature"] = a.osBuildSignature;
        o["verifiedAtIso"] = a.verifiedAtIso;
        o["note"] = a.note;
        obj[k] = o;
    }
    root["attestations"] = obj;

    string tmp = path ~ ".tmp";
    write(tmp, root.toPrettyString());
    rename(tmp, path);
}

/// Record a human visual (or manual) attestation bound to the current OS build.
VerificationAttestation recordHumanAttestation(string helperId, bool passed, string note = "", string pathOverride = "")
{
    VerificationAttestation att;
    att.helperId = helperId;
    att.kind = cast(string) VerificationKind.humanVisual;
    att.passed = passed;
    att.osBuildSignature = currentOsBuildSignature();
    att.verifiedAtIso = Clock.currTime().toISOExtString();
    att.note = note;
    saveAttestation(att, pathOverride);
    DelegateProbeResult logRes;
    logRes.helperId = helperId;
    logRes.probeType = "attest";
    logRes.evidenceTier = cast(string) VerificationKind.humanVisual;
    logRes.verdict = passed ? "verified" : "failed";
    logRes.osBuildSignature = att.osBuildSignature;
    logRes.summary = note.length ? note : (passed ? "User confirmed visual check passed." : "User reported visual check failed.");
    logRes.exitCode = passed ? 0 : 1;
    appendProbeLogEntry(logRes);
    return att;
}

/// Apply any persisted behavioral or visual attestation to a HelperEntry,
/// automatically flipping to `needs_recheck` if the OS build/UBR changed since verification!
void applyPersistedVerification(ref HelperEntry entry, const ref VerificationAttestation[string] attestations, string curOsBuild) pure @safe
{
    auto p = entry.id in attestations;
    if (p is null)
        return;

    entry.attestedOsBuild = p.osBuildSignature;
    if (p.osBuildSignature != curOsBuild)
    {
        entry.verificationState = VerificationState.needsRecheck;
        entry.verificationSummary = format("Verified on OS %s; OS is now %s — re-verify recommended.",
            p.osBuildSignature, curOsBuild);
        if (entry.installed && entry.health == HelperHealth.healthy)
        {
            entry.health = HelperHealth.alert;
            entry.statusBadge = "NEEDS RECHECK";
            entry.problemSummary = entry.verificationSummary;
        }
    }
    else if (p.passed)
    {
        entry.verificationState = VerificationState.verified;
        entry.verificationSummary = format("Verified (%s) on OS %s%s",
            p.kind == cast(string) VerificationKind.humanVisual ? "human visual" : "behavioral",
            p.osBuildSignature,
            p.note.length ? " — " ~ p.note : "");
    }
    else
    {
        entry.verificationState = VerificationState.failed;
        entry.verificationSummary = format("Verification FAILED (%s) on OS %s%s",
            p.kind, p.osBuildSignature, p.note.length ? ": " ~ p.note : "");
        if (entry.installed)
        {
            entry.health = HelperHealth.damaged;
            entry.statusBadge = "FAILED CHECK";
            entry.problemSummary = entry.verificationSummary;
        }
    }
}

/// Unified Delegate Runner: runs a Helper's decoupled `compatCommand` (built-in CLI or external script/PlayTime).
DelegateProbeResult runCompatDelegate(const ref HelperEntry entry)
{
    DelegateProbeResult res;
    res.helperId = entry.id;
    res.probeType = "compat";
    res.evidenceTier = "structural";
    res.osBuildSignature = currentOsBuildSignature();

    if (entry.compatCommand.length == 0)
    {
        res.verdict = "compatible";
        res.summary = entry.title ~ " has no OS-specific binary hook restrictions (standard helper).";
        res.exitCode = 0;
        return res;
    }

    try
    {
        auto r = execute(entry.compatCommand, null, Config.suppressConsole);
        res.exitCode = r.status;
        res.rawJson = r.output.strip();
        auto j = parseJSON(res.rawJson);
        if ("verdict" in j && j["verdict"].type == JSONType.string) res.verdict = j["verdict"].str;
        if ("evidenceTier" in j && j["evidenceTier"].type == JSONType.string) res.evidenceTier = j["evidenceTier"].str;
        if ("osBuildSignature" in j && j["osBuildSignature"].type == JSONType.string) res.osBuildSignature = j["osBuildSignature"].str;
        if ("summary" in j && j["summary"].type == JSONType.string) res.summary = j["summary"].str;
    }
    catch (Exception e)
    {
        res.exitCode = 1;
        res.verdict = "incompatible";
        res.summary = "Compat delegate failed to execute: " ~ e.msg;
    }
    appendProbeLogEntry(res);
    return res;
}

/// Unified Delegate Runner: runs a Helper's decoupled `verifyCommand` (Tier-3 behavioral self-test)
/// and persists the behavioral attestation keyed to the current OS build!
DelegateProbeResult runVerifyDelegate(const ref HelperEntry entry, string attestPathOverride = "")
{
    DelegateProbeResult res;
    res.helperId = entry.id;
    res.probeType = "verify";
    res.evidenceTier = cast(string) entry.verificationKind;
    res.osBuildSignature = currentOsBuildSignature();

    if (entry.verificationKind == VerificationKind.humanVisual && entry.verifyCommand.length == 0)
    {
        res.verdict = "needs_recheck";
        res.summary = entry.visualCheckPrompt.length
            ? "Visual check required: " ~ entry.visualCheckPrompt ~ " (then run `helpersd attest " ~ entry.id ~ " pass|fail`)"
            : "This Helper requires human visual confirmation via `helpersd attest " ~ entry.id ~ " pass|fail`.";
        res.exitCode = 2;
        return res;
    }

    if (entry.verifyCommand.length == 0)
    {
        res.verdict = "verified";
        res.summary = entry.title ~ " has no behavioral self-test command defined.";
        res.exitCode = 0;
        return res;
    }

    try
    {
        auto r = execute(entry.verifyCommand, null, Config.suppressConsole);
        res.exitCode = r.status;
        res.rawJson = r.output.strip();
        auto j = parseJSON(res.rawJson);
        if ("verdict" in j && j["verdict"].type == JSONType.string) res.verdict = j["verdict"].str;
        if ("evidenceTier" in j && j["evidenceTier"].type == JSONType.string) res.evidenceTier = j["evidenceTier"].str;
        if ("osBuildSignature" in j && j["osBuildSignature"].type == JSONType.string) res.osBuildSignature = j["osBuildSignature"].str;
        if ("summary" in j && j["summary"].type == JSONType.string) res.summary = j["summary"].str;

        // Persist behavioral attestation bound to this exact OS build!
        VerificationAttestation att;
        att.helperId = entry.id;
        att.kind = cast(string) VerificationKind.automatedBehavioral;
        att.passed = (res.verdict == "verified" && res.exitCode == 0);
        att.osBuildSignature = res.osBuildSignature.length ? res.osBuildSignature : currentOsBuildSignature();
        att.verifiedAtIso = Clock.currTime().toISOExtString();
        att.note = res.summary;
        saveAttestation(att, attestPathOverride);
    }
    catch (Exception e)
    {
        res.exitCode = 1;
        res.verdict = "failed";
        res.summary = "Verify delegate failed to execute: " ~ e.msg;
    }
    appendProbeLogEntry(res);
    return res;
}

/// Convert DelegateProbeResult to JSONValue.
JSONValue delegateResultToJson(const ref DelegateProbeResult r)
{
    JSONValue j = JSONValue.emptyObject;
    j["schemaVersion"] = "1.0.0";
    j["helperId"] = r.helperId;
    j["probeType"] = r.probeType;
    j["evidenceTier"] = r.evidenceTier;
    j["verdict"] = r.verdict;
    j["osBuildSignature"] = r.osBuildSignature;
    j["summary"] = r.summary;
    j["exitCode"] = r.exitCode;
    return j;
}

unittest
{
    HelperEntry h;
    h.id = "visual-helper";
    h.installed = true;
    h.health = HelperHealth.healthy;
    h.statusBadge = "RUNNING";

    VerificationAttestation[string] atts;
    atts["visual-helper"] = VerificationAttestation("visual-helper", "human_visual", true, "26300.10075", "2026-11-29T01:00:00Z", "Taskbar middle-click closed window");

    // Same OS build -> verified!
    applyPersistedVerification(h, atts, "26300.10075");
    assert(h.verificationState == VerificationState.verified);
    assert(h.health == HelperHealth.healthy);

    // After Windows Update (UBR changed) -> automatically flips to needs_recheck!
    applyPersistedVerification(h, atts, "26300.10999");
    assert(h.verificationState == VerificationState.needsRecheck);
    assert(h.health == HelperHealth.alert);
    assert(h.statusBadge == "NEEDS RECHECK");
}
