module modules.repo_tools.repo_init;

import dui;
import ui.kit;
import ui.context;
import ui.modal;
import std.algorithm;
import std.conv;
import std.file;
import std.path;
import std.process : execute, Config;
import std.string;
import modules.template_installer.installer;
import modules.repo_tools.gitignore_template_sources;
import modules.vcs.git_performance_dialog : showGitPerformanceDialog, fsMonitorEnabledGlobally;

private enum whitelistHeader = "# Whitelist strategy\n*\n!.gitignore\n!README.adoc\n!LICENSE\n";
private enum defaultEditorConfig = "[*]\nend_of_line = lf\ninsert_final_newline = true\n\n[*.bat]\nend_of_line = crlf\n\n[*.cmd]\nend_of_line = crlf\n\n[*.reg]\nend_of_line = crlf\n";
private immutable string[] fileTabs = [".gitattributes", ".gitignore", ".editorconfig"];

/// Initialize a repository with .gitattributes, .gitignore and .editorconfig.
private final class RepoInitModal : Modal
{
    string repoRoot;
    TemplateInstaller installer;
    string templatesPath;
    State!size_t vcs;
    size_t source; /// 0 DevCentr, 1 GitHub
    size_t tab = 1;
    string[] ecosystems;
    bool[string] ecoOn;
    GitIgnoreTemplate[] ghTemplates;
    bool[string] ghOn;
    bool ghLoading, ghLoaded, ghFailed;
    State!string filter;
    State!string attrs;
    State!string ignore;
    State!string editorConfig;
    int fsMonitor = -1; /// -1 unknown

    this(string repoRoot, TemplateInstaller installer)
    {
        super("Initialize Repository");
        this.repoRoot = repoRoot;
        this.installer = installer;
        attrs = "* text=auto eol=lf\n";
        ignore = whitelistHeader;
        editorConfig = defaultEditorConfig;
        templatesPath = buildPath(installer.cachePath, "repo", "workspaces");
        try
            if (exists(templatesPath))
                foreach (entry; dirEntries(templatesPath, SpanMode.shallow))
                    if (entry.isDir && baseName(entry.name)[0] != '_')
                        ecosystems ~= baseName(entry.name);
        catch (Exception)
        {
        }
        ecosystems.sort();
        bool on;
        runAsync("fsmonitor-check", () { on = fsMonitorEnabledGlobally(); }, (string err) { fsMonitor = on ? 1 : 0; });
    }

    private void loadGitHub()
    {
        if (ghLoaded || ghLoading)
            return;
        ghLoading = true;
        GitIgnoreTemplate[] list;
        bool ok;
        auto inst = installer;
        runAsync("github-gitignore", () {
            ok = inst.ensureGitHubGitIgnoreCache();
            if (ok)
                list = listFromGitHub(inst.githubGitIgnorePath);
        }, (string err) {
            ghLoading = false;
            ghLoaded = ok && !err.length;
            ghFailed = !ghLoaded;
            ghTemplates = list;
        });
    }

    private void refreshFromTemplates()
    {
        string merged;
        if (source == 0)
        {
            merged = whitelistHeader ~ "\n";
            auto common = buildPath(templatesPath, "_common", ".gitignore");
            if (exists(common))
                merged ~= "# From _common\n" ~ readText(common) ~ "\n";
            foreach (eco; ecosystems)
                if (ecoOn.get(eco, false))
                {
                    auto p = buildPath(templatesPath, eco, ".gitignore");
                    if (exists(p))
                        merged ~= "# From " ~ eco ~ "\n" ~ readText(p) ~ "\n";
                }
        }
        else
        {
            if (!ghLoaded)
            {
                uiMessage("GitHub Templates", "Could not fetch github/gitignore. Check network or try again.");
                return;
            }
            merged = "# From github/gitignore\n\n";
            foreach (t; ghTemplates)
                if (ghOn.get(t.id, false))
                {
                    auto c = readTemplateContent(t.path);
                    if (c.length)
                        merged ~= "# From " ~ t.name ~ " (" ~ t.category ~ ")\n" ~ c ~ "\n";
                }
            if (merged == "# From github/gitignore\n\n")
                merged = whitelistHeader ~ "\n# Select GitHub templates above and click Refresh.";
        }
        ignore = merged;
        tab = 1;
        uiRebuild();
    }

    private void initialize()
    {
        try
        {
            if (!exists(repoRoot))
                mkdirRecurse(repoRoot);
            write(buildPath(repoRoot, ".gitattributes"), attrs.value);
            write(buildPath(repoRoot, ".gitignore"), ignore.value);
            write(buildPath(repoRoot, ".editorconfig"), editorConfig.value);
            if (!exists(buildPath(repoRoot, ".git")))
                execute(["git", "init", repoRoot], null, Config.suppressConsole);
            closeModal(this);
            uiMessage("Success", "Repository initialized successfully.");
        }
        catch (Exception e)
            uiMessage("Error", "Failed to initialize: " ~ e.msg);
    }

    override Widget[] actions() @trusted
    {
        return [PrimaryBtn("Initialize", () @trusted { initialize(); })];
    }

    override Widget build() @trusted
    {
        Widget[] k = [
            Label("Version control system", LabelStyle.headline),
            RadioGroup(cast(const(char)[][])["Git", "Mercurial (coming soon)"], vcs),
        ];
        if (vcs.value != 0)
            vcs = 0;
        k ~= Para("This flow initializes your repository with sane defaults.\n"
            ~ "• .gitattributes: Forces LF line endings and auto-detection of text files.\n"
            ~ "• .gitignore: Uses the 'Whitelist Strategy' (*). This keeps your repo root clean by ignoring everything by default and only allowing what is explicitly whitelisted.",
            LabelStyle.secondary);
        k ~= fsMonitor < 0 ? Muted("Checking Git performance settings…")
            : Card(HStack(Label(fsMonitor ? "🚀" : "⚠", LabelStyle.title3),
                Label(fsMonitor ? "Git performance optimization (FSMonitor) is active on this machine."
                    : "Recommended: Git performance optimization is not enabled globally.").flexGrow(1),
                Btn("Git Global Settings", () @trusted { showGitPerformanceDialog(); }))
                .spacing(8).alignItems(AlignItems.Center).width(Length.percent(100)));

        k ~= Label("Template source", LabelStyle.headline);
        k ~= Chips(cast(const(char)[][])["DevCentr (whitelist + ecosystems)", "GitHub (github/gitignore)"], source,
            (size_t i) @trusted {
                source = i;
                if (i == 1)
                    loadGitHub();
                uiRebuild();
            });
        if (source == 0)
        {
            k ~= Label("Merge ecosystem templates", LabelStyle.headline);
            if (!ecosystems.length)
                k ~= Muted("No DevCentr templates cached yet (" ~ templatesPath ~ ").");
            Widget[] boxes;
            const(char)[][] labels;
            foreach (eco; ecosystems)
            {
                const e = eco;
                boxes ~= Toggle(eco, ecoOn.get(eco, false), (bool on) @trusted { ecoOn[e] = on; uiRebuild(); });
                labels ~= eco ~ "      ";
            }
            if (boxes.length)
                k ~= ButtonWrap(boxes, labels);
        }
        else
        {
            k ~= Label("Select templates", LabelStyle.headline);
            if (ghLoading)
                k ~= Muted("Fetching github/gitignore…");
            else if (ghFailed)
                k ~= Alert("GitHub templates unavailable", "Could not fetch github/gitignore. Check network or try again.", AlertVariant.warning);
            else
            {
                k ~= Field(&filter, "Filter templates");
                Widget[] rows;
                const f = filter.value.toLower;
                foreach (t; ghTemplates)
                {
                    if (f.length && !(t.name.toLower.canFind(f) || t.category.toLower.canFind(f)) && !ghOn.get(t.id, false))
                        continue;
                    const id = t.id;
                    rows ~= Toggle(t.category ~ ": " ~ t.name, ghOn.get(t.id, false), (bool on) @trusted { ghOn[id] = on; uiRebuild(); });
                }
                k ~= ScrollBox("repo-init-gh", 180, LongCol(rows, 2));
            }
        }
        k ~= Row(Btn("Refresh from Templates", () @trusted { refreshFromTemplates(); }));
        k ~= Chips(cast(const(char)[][]) fileTabs, tab, (size_t i) @trusted { tab = i; uiRebuild(); });
        k ~= MultiField(tab == 0 ? &attrs : tab == 1 ? &ignore : &editorConfig, 260);
        k ~= Muted("Note: .gitattributes in the repo overrides your global Git config.");
        k ~= Row(PrimaryBtn("Initialize", () @trusted { initialize(); }), Btn("Cancel", () @trusted { closeModal(this); }));
        return LongCol(k, 10);
    }
}

/// Flow to initialize a repository with .gitattributes and .gitignore.
void showRepoInitDialog(string repoRoot, TemplateInstaller installer)
{
    pushModal(new RepoInitModal(repoRoot, installer));
}
