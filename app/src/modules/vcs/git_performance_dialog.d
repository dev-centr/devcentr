module modules.vcs.git_performance_dialog;

import dui;
import ui.kit;
import ui.context;
import ui.modal;
import std.process : execute, Config;
import std.string : strip;
import modules.infra.ui : openUrlInBrowser;

/// True when `core.fsmonitor` is enabled in the global Git config.
bool fsMonitorEnabledGlobally()
{
    try
    {
        auto res = execute(["git", "config", "--global", "core.fsmonitor"], null, Config.suppressConsole);
        return res.status == 0 && res.output.strip == "true";
    }
    catch (Exception)
        return false;
}

private final class GitPerformanceModal : Modal
{
    bool checked;
    bool enabled;
    bool busy;

    this()
    {
        super("Git Performance Settings");
        refresh();
    }

    void refresh()
    {
        bool on;
        runAsync("git-fsmonitor", () { on = fsMonitorEnabledGlobally(); }, (string err) {
            enabled = on;
            checked = true;
            busy = false;
        });
    }

    void toggle()
    {
        const wasOn = enabled;
        busy = true;
        runAsync("git-fsmonitor-toggle", () {
            if (!wasOn)
            {
                execute(["git", "config", "--global", "core.fsmonitor", "true"], null, Config.suppressConsole);
                execute(["git", "config", "--global", "--unset-all", "core.useBuiltinFSMonitor"], null, Config.suppressConsole);
            }
            else
                execute(["git", "config", "--global", "--unset-all", "core.fsmonitor"], null, Config.suppressConsole);
        }, (string err) {
            if (err.length)
                uiMessage("Git settings", err);
            refresh();
        });
    }

    override Widget build() @trusted
    {
        Widget status = !checked ? Muted("Checking global Git config…")
            : enabled ? Alert("Global FSMonitor is ENABLED", "git status uses the built-in filesystem monitor.", AlertVariant.success)
            : Alert("Global FSMonitor is NOT enabled", "Enable it to speed up status checks in large repositories.", AlertVariant.warning);
        return LongCol([
            Label("Built-in Filesystem Monitor", LabelStyle.title3),
            Para("Git can use a background daemon to monitor the filesystem for changes, which dramatically speeds up status checks in large repositories."),
            status,
            Label("Technical & Security Considerations", LabelStyle.headline),
            Para("• Spawns background processes (git-fsmonitor--daemon).\n• May hang or fail on Network/Shared drives.\n• Rare security risk in maliciously crafted repositories.\n• Cleanup: Old Git versions may leave orphaned processes on Windows."),
            Row(Btn(enabled ? "Disable Globally" : "Enable Globally", () @trusted { toggle(); },
                ButtonVariant.accent, !checked || busy),
                Btn("Read Full Guide →", () @trusted {
                    openUrlInBrowser("https://docs.devcentr.org/general-knowledge/latest/reference/git-performance.html");
                }, ButtonVariant.plain)),
        ], 10);
    }
}

/// Show the Git performance (FSMonitor) settings page.
void showGitPerformanceDialog()
{
    pushModal(new GitPerformanceModal());
}
