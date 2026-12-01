module modules.content_create.project_create;

import dui;
import ui.kit;
import ui.context;
import ui.modal;
import modules.content_create.ecosystem_tags : resolveInitialTags;
import std.array : join;
import std.file : exists, mkdirRecurse, write;
import std.path : buildPath;
import std.string : strip;

/// Lightweight New Project: folder + README + empty .gitignore.
private final class NewProjectModal : Modal
{
    State!string parentDir;
    State!string name;
    string[] tags;
    string hint;

    this(string parentDir, string[] initialTags)
    {
        super("New Project");
        if (parentDir.length == 0)
            parentDir = ".";
        this.parentDir = parentDir;
        name = "my-project";
        auto inferred = resolveInitialTags(parentDir, initialTags);
        tags = inferred.tags;
        hint = inferred.hint;
    }

    override Widget[] actions() @trusted
    {
        return [PrimaryBtn("Create", () @trusted { create(); })];
    }

    override Widget build() @trusted
    {
        return LongCol([
            formRow("Parent folder", Field(&parentDir)),
            formRow("Project name", Field(&name, "my-project", () @trusted { create(); })),
            Muted("Ecosystem tags: " ~ tags.join(", ") ~ " (" ~ hint ~ ")"),
            Row(PrimaryBtn("Create", () @trusted { create(); }), Btn("Cancel", () @trusted { closeModal(this); })),
        ], 10);
    }

    private void create()
    {
        auto parentPath = parentDir.value.strip();
        auto n = name.value.strip();
        if (n.length == 0)
        {
            uiMessage("New Project", "Enter a project name.");
            return;
        }
        auto dest = buildPath(parentPath, n);
        try
        {
            if (!exists(parentPath))
                mkdirRecurse(parentPath);
            if (exists(dest))
            {
                uiMessage("New Project", "Already exists: " ~ dest);
                return;
            }
            mkdirRecurse(dest);
            bool preferCmk = false;
            foreach (t; tags)
                if (t == "docs" || t == "d")
                    preferCmk = true;
            if (preferCmk)
                write(buildPath(dest, "README.cmk"), "# " ~ n ~ "\n\nNew project.\n\n:: toc\n");
            else
                write(buildPath(dest, "README.md"), "# " ~ n ~ "\n\nNew project.\n");
            write(buildPath(dest, ".gitignore"), "# Add ignore rules\n");
        }
        catch (Exception e)
        {
            uiMessage("New Project failed", e.msg);
            return;
        }
        closeModal(this);
        uiMessage("Created", "Created " ~ dest ~ ". Open it from Browse Projects or Explorer → Open folder in DevCentr.");
    }
}

void showNewProjectDialog(string parentDir, string[] initialTags = null)
{
    pushModal(new NewProjectModal(parentDir, initialTags));
}
