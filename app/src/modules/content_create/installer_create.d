module modules.content_create.installer_create;

import dui;
import ui.kit;
import ui.context;
import ui.modal;
import std.conv : to;
import std.file : exists;
import std.process : executeShell, Config;
import std.string : strip, splitLines;

/// Resolve Ibex (Install Builder EXtension) on PATH or common sibling location.
/// Transitional: also accepts legacy `easy-installer` binary name.
string findEasyInstaller()
{
    version (Windows)
    {
        foreach (name; ["ibex", "easy-installer"])
        {
            auto r = executeShell(`where ` ~ name ~ ` 2>NUL`, null, Config.suppressConsole);
            if (r.status == 0 && r.output.strip.length)
                return r.output.splitLines[0].strip;
        }
        foreach (c; [
            `C:\code\github.com\dev-centr\easy-installer\ibex.exe`,
            `C:\code\github.com\dev-centr\easy-installer\easy-installer.exe`,
        ])
            if (exists(c))
                return c;
    }
    else
    {
        foreach (name; ["ibex", "easy-installer"])
        {
            auto r = executeShell(`command -v ` ~ name, null, Config.suppressConsole);
            if (r.status == 0 && r.output.strip.length)
                return r.output.splitLines[0].strip;
        }
    }
    return "";
}

string runEasyInstaller(string[] args)
{
    auto exe = findEasyInstaller();
    if (!exe.length)
        return "Ibex (ibex) not found on PATH. Install from https://github.com/dev-centr/easy-installer/releases or winget install DevCentr.Ibex";
    string cmd = `"` ~ exe ~ `"`;
    foreach (a; args)
        cmd ~= ` "` ~ a ~ `"`;
    auto r = executeShell(cmd, null, Config.suppressConsole);
    if (r.status != 0)
        return r.output.length ? r.output : ("exit " ~ to!string(r.status));
    return r.output.length ? r.output : "OK";
}

private immutable string[] ciRunnerIds = [
    "github-actions",
    "gitlab-ci",
    "azure-pipelines",
    "jenkins",
    "circleci",
    "bitbucket-pipelines",
];

/// New Installer form. `preferCi` pre-selects CI pipeline only (Explorer `--mode=emit-ci`).
private final class NewInstallerModal : Modal
{
    string folderPath;
    State!size_t intent;
    State!string plugin;
    State!size_t runner;
    State!bool runnerOpen;
    bool running;

    this(string folderPath, bool preferCi)
    {
        super("New Installer Project (Ibex)");
        this.folderPath = folderPath;
        intent = preferCi ? 1 : 0;
        plugin = "portable-zip";
    }

    override Widget[] actions() @trusted
    {
        return [PrimaryBtn(running ? "Creating…" : "Create", () @trusted { create(); }, running)];
    }

    override Widget build() @trusted
    {
        return LongCol([
            Muted("Ibex: Package builds locally; CI pipeline only writes workflow files + CI-INSTALLER.adoc."),
            Muted("Folder: " ~ folderPath),
            Label("Intent", LabelStyle.headline),
            RadioGroup(cast(const(char)[][])["Package (installer.kdl + local build)", "CI pipeline only (emit workflows)"], intent),
            formRow("Plugin id", Field(&plugin, "portable-zip")),
            formRow("CI runner", ComboBox(cast(const(char)[][]) ciRunnerIds, runner, runnerOpen, "Runner")),
            Row(PrimaryBtn(running ? "Creating…" : "Create", () @trusted { create(); }, running),
                Btn("Cancel", () @trusted { closeModal(this); })),
        ], 10);
    }

    private void create()
    {
        auto p = plugin.value.strip;
        if (!p.length)
            p = "portable-zip";
        auto idx = runner.value < ciRunnerIds.length ? runner.value : 0;
        string[] args = intent.value == 1
            ? ["new-project", folderPath, "--plugin=" ~ p, "--intent=ci-pipeline", "--runner=" ~ ciRunnerIds[idx]]
            : ["new-project", folderPath, "--plugin=" ~ p];
        string msg;
        running = true;
        runAsync("ibex-new-project", () { msg = runEasyInstaller(args); }, (string err) {
            running = false;
            closeModal(this);
            uiMessage("Installer Project", err.length ? err : msg);
        });
    }
}

void showNewInstallerDialog(string folderPath, bool preferCi = false)
{
    pushModal(new NewInstallerModal(folderPath, preferCi));
}

/// Add `folderPath` to PATH in place via Ibex (runs in the background, shows a progress page).
void runInPlacePath(string folderPath)
{
    auto m = new FnModal("Install in-place (add to PATH)", () @trusted => Col(
        Muted("Folder: " ~ folderPath), Muted("Running ibex inplace-path add…")));
    pushModal(m);
    string msg;
    runAsync("ibex-inplace-path", () { msg = runEasyInstaller(["inplace-path", "add", folderPath]); }, (string err) {
        uiMessage("Install in-place (add to PATH)", err.length ? err : msg);
        closeModal(m);
    });
}
