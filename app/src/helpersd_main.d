/// DevCentr Shared Helper Monitor Daemon (`helpersd`).
///
/// One lightweight user-session background daemon that:
///   - Watches Windows Registry HKCU\Environment via RegNotifyChangeKeyValue (instant PATH-cliff detection)
///   - Periodically sweeps all registered DevCentr Helpers (OS hooks, user daemons, SCM/NSSM services, watchers, guards)
///   - Writes a single unified live snapshot (`live-status.json`) shared by DevCentr -> Helpers and standalone CLIs
///   - Emits deduplicated, fullscreen-safe Windows Toast notifications that deep-link into `DevCentr --mode=helpers --helper=<id>`
module helpersd_main;

import modules.helpers.model;
import modules.helpers.monitor;
import modules.helpers.registry;
import std.conv : to, ConvException;
import std.file : exists, readText, thisExePath;
import std.path : buildPath, dirName;
import std.stdio : writeln, writefln, stderr;
import std.string : strip, toLower;

int main(string[] args)
{
    if (args.length < 2)
    {
        printUsage();
        return 0;
    }

    string cmd = args[1].strip().toLower();
    string[] rest = args.length > 2 ? args[2 .. $] : [];

    string devcentrExe = resolveDevCentrExe();

    try
    {
        switch (cmd)
        {
        case "check":
            return cmdCheck(rest, devcentrExe);
        case "status":
            return cmdStatus(rest);
        case "run":
            return cmdRun(rest, devcentrExe);
        case "notify-state":
            return cmdNotifyState(devcentrExe);
        case "help":
        case "?":
        case "-h":
        case "--help":
            printUsage();
            return 0;
        default:
            stderr.writefln("Unknown command '%s'. Run `helpersd ?` for usage.", cmd);
            return 2;
        }
    }
    catch (Exception e)
    {
        stderr.writefln("helpersd error: %s", e.msg);
        return 1;
    }
}

private void printUsage()
{
    writeln("helpersd — DevCentr Shared Helper Monitor Daemon");
    writeln("Usage:");
    writeln("  helpersd check [--json] [--notify]   Run one live sweep, update live-status.json");
    writeln("  helpersd status [--json]             Read latest live-status.json snapshot");
    writeln("  helpersd run [--interval 30]         Run event-driven + periodic monitor daemon");
    writeln("  helpersd notify-state                Check fullscreen/Focus-Assist state & deep-link target");
}

private string resolveDevCentrExe()
{
    string sibling = buildPath(dirName(thisExePath()), "DevCentr.exe");
    if (exists(sibling))
        return sibling;
    return "DevCentr.exe";
}

private int cmdCheck(string[] args, string devcentrExe)
{
    bool asJson = false;
    bool notify = false;
    foreach (a; args)
    {
        if (a == "--json" || a == "-json") asJson = true;
        else if (a == "--notify") notify = true;
    }

    auto entries = collectAllHelpers();
    auto triggered = runMonitorSweep(notify, devcentrExe);

    if (asJson)
    {
        import std.datetime.systime : Clock;
        writeln(helpersSnapshotToJson(entries, Clock.currTime().toISOExtString(), true).toPrettyString());
        return 0;
    }

    writefln("DevCentr Helper Monitor Sweep (%d helpers, %d need attention)", entries.length, countAttentionHelpers(entries));
    foreach (e; entries)
    {
        writefln("  [%-9s] %-26s  (%s)", e.statusBadge, e.title, e.taxonomy.allTagTokens().joinComma());
        if (e.problemSummary.length > 0)
            writefln("              ! %s", e.problemSummary);
    }
    if (triggered.length > 0)
    {
        writefln("\nNew transition alert(s): %d (deep-link: %s)", triggered.length, triggered[0].deepLinkCommand);
    }
    writefln("\nSnapshot written: %s", liveStatusFilePath());
    return 0;
}

private int cmdStatus(string[] args)
{
    bool asJson = false;
    foreach (a; args)
        if (a == "--json" || a == "-json") asJson = true;

    string path = liveStatusFilePath();
    if (!exists(path))
    {
        writeln("No live-status.json snapshot yet. Run `helpersd check` or `helpersd run`.");
        return 1;
    }
    string text = readText(path);
    if (asJson)
    {
        writeln(text);
        return 0;
    }
    writeln("Live snapshot: ", path);
    writeln(text);
    return 0;
}

private int cmdNotifyState(string devcentrExe)
{
    bool ok = false;
    string state = queryUserNotificationStateName(ok);
    writefln("User Notification State : %s (safe to notify now: %s)", state, ok ? "YES" : "DEFER — fullscreen/busy");
    writefln("DevCentr Deep-Link      : \"%s\" --mode=helpers", devcentrExe);
    writefln("Live Snapshot Path      : %s", liveStatusFilePath());
    return 0;
}

private int cmdRun(string[] args, string devcentrExe)
{
    uint intervalSec = 30;
    for (size_t i = 0; i < args.length; i++)
    {
        if (args[i] == "--interval" && i + 1 < args.length)
        {
            try intervalSec = to!uint(args[++i]);
            catch (ConvException) {}
        }
    }
    if (intervalSec < 5) intervalSec = 5;

    writefln("helpersd monitoring started (interval=%us, snapshot=%s)", intervalSec, liveStatusFilePath());

    version (Windows)
    {
        import core.sys.windows.windows;
        import std.utf : toUTF16z;

        HKEY hEnvKey = null;
        RegOpenKeyExW(HKEY_CURRENT_USER, toUTF16z("Environment"), 0, KEY_NOTIFY, &hEnvKey);
        HANDLE hRegEvent = CreateEventW(null, TRUE, FALSE, null);
        scope (exit)
        {
            if (hRegEvent !is null) CloseHandle(hRegEvent);
            if (hEnvKey !is null) RegCloseKey(hEnvKey);
        }

        while (true)
        {
            runMonitorSweep(true, devcentrExe);

            if (hEnvKey !is null && hRegEvent !is null)
            {
                ResetEvent(hRegEvent);
                RegNotifyChangeKeyValue(hEnvKey, FALSE, REG_NOTIFY_CHANGE_LAST_SET, hRegEvent, TRUE);
                // Sleep cleanly with 0% CPU until either HKCU\Environment changes OR interval expires!
                WaitForSingleObject(hRegEvent, intervalSec * 1000);
            }
            else
            {
                Sleep(intervalSec * 1000);
            }
        }
    }
    else
    {
        import core.thread : Thread;
        import core.time : seconds;

        while (true)
        {
            runMonitorSweep(true, devcentrExe);
            Thread.sleep(intervalSec.seconds);
        }
    }
}

private string joinComma(string[] arr) pure @safe
{
    import std.array : join;
    return arr.join(", ");
}
