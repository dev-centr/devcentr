module modules.helpers.panel;

import dlangui;
import modules.helpers.model;
import modules.helpers.registry;
import modules.infra.ui : openUrlInBrowser;
import std.array : join;
import std.conv : to;
import std.format : format;
import std.string : strip;

/// Full-page Helpers Status & Audit Board.
/// Supports hierarchical Layer filtering (`system` -> `system/os`, `system/desktop`, `system/shell`)
/// combined with composable Runtime (`daemon`, `hook`, `watcher`) and Role (`fix`, `guard`, `sync`, `diagnostics`) tags.
class HelpersStatusPanel : VerticalLayout
{
    private Window _window;
    private EditLine _searchBox;
    private TextWidget _summaryLabel;
    private ScrollWidget _scroll;
    private VerticalLayout _cardsContainer;
    private HelperEntry[] _allEntries;
    private void delegate(size_t attentionCount) _onAttentionCountChanged;

    this(Window win, void delegate(size_t attentionCount) onAttentionChanged = null)
    {
        super("helpersStatusPanel");
        _window = win;
        _onAttentionCountChanged = onAttentionChanged;
        layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        padding(16).backgroundColor(0x14171C);

        // Header row
        auto header = new HorizontalLayout();
        header.layoutWidth(FILL_PARENT).margins(Rect(0, 0, 0, 8));

        auto titleCol = new VerticalLayout();
        titleCol.layoutWidth(FILL_PARENT);
        auto title = new TextWidget(null, "Helpers"d);
        title.fontSize(18).fontWeight(800).textColor(0xEEF1F5);
        titleCol.addChild(title);

        auto subtitle = new TextWidget(null,
            "Tagged by hierarchical Layer (system, workspace, network, app) + composable Runtime (daemon, hook, watcher) + Role (fix, guard, sync, diagnostics). Damaged helpers pin to the top."d);
        subtitle.fontSize(10).textColor(0x8B949E);
        titleCol.addChild(subtitle);
        header.addChild(titleCol);

        _summaryLabel = new TextWidget(null, ""d);
        _summaryLabel.fontSize(11).fontWeight(700).padding(Rect(10, 6, 10, 6));
        header.addChild(_summaryLabel);

        auto refreshBtn = new Button("btnRefreshHelpers", "Refresh"d);
        refreshBtn.click = delegate(Widget w) {
            refresh();
            return true;
        };
        header.addChild(refreshBtn);
        addChild(header);

        // Search bar + Quick Tag Filter Chips (supports compound queries like `system hook` or `network daemon`)
        auto searchRow = new HorizontalLayout();
        searchRow.layoutWidth(FILL_PARENT).margins(Rect(0, 0, 0, 6));
        auto searchLabel = new TextWidget(null, "Filter:"d);
        searchLabel.fontSize(10).textColor(0x8B949E).padding(Rect(0, 4, 8, 0));
        searchRow.addChild(searchLabel);
        _searchBox = new EditLine("helpersSearchInput", ""d);
        _searchBox.layoutWidth(FILL_PARENT);
        _searchBox.contentChange = delegate(EditableContent content) {
            renderCards();
        };
        searchRow.addChild(_searchBox);
        addChild(searchRow);

        auto chipRow = new HorizontalLayout();
        chipRow.layoutWidth(FILL_PARENT).margins(Rect(0, 0, 0, 10));
        string[] quickFilters = ["All", "system", "workspace", "network", "daemon", "hook", "watcher", "fix", "guard"];
        foreach (f; quickFilters)
        {
            string filterVal = (f == "All") ? "" : f;
            auto chip = new Button(null, to!dstring(f));
            chip.click = delegate(Widget w) {
                _searchBox.text = to!dstring(filterVal);
                renderCards();
                return true;
            };
            chipRow.addChild(chip);
        }
        addChild(chipRow);

        // Scrollable card board
        _scroll = new ScrollWidget();
        _scroll.layoutWidth(FILL_PARENT).layoutHeight(FILL_PARENT);
        _cardsContainer = new VerticalLayout();
        _cardsContainer.layoutWidth(FILL_PARENT);
        _scroll.contentWidget = _cardsContainer;
        addChild(_scroll);

        refresh();
    }

    void refresh()
    {
        _allEntries = collectAllHelpers();
        size_t attention = countAttentionHelpers(_allEntries);
        size_t running = 0;
        foreach (e; _allEntries)
            if (e.health == HelperHealth.healthy)
                running++;

        if (attention > 0)
        {
            _summaryLabel.text = to!dstring(format("%d need attention  |  %d running", attention, running));
            _summaryLabel.textColor(0xE85D5D);
        }
        else
        {
            _summaryLabel.text = to!dstring(format("All clear  |  %d running", running));
            _summaryLabel.textColor(0x34C38F);
        }

        if (_onAttentionCountChanged !is null)
            _onAttentionCountChanged(attention);

        renderCards();
    }

    /// Deep-link entry point (e.g. `DevCentr.exe --mode=helpers --helper=explorer-path-fix`).
    void focusHelper(string helperId)
    {
        refresh();
        if (helperId.length == 0)
            return;
        foreach (e; _allEntries)
        {
            if (e.id == helperId)
            {
                if (_searchBox !is null)
                    _searchBox.text = to!dstring(e.title);
                renderCards();
                showAuditDialog(e);
                return;
            }
        }
    }

    private void renderCards()
    {
        _cardsContainer.removeAllChildren();
        string q = _searchBox ? to!string(_searchBox.text).strip() : "";

        HelperEntry[] attention;
        HelperEntry[] installed;
        HelperEntry[] available;

        foreach (e; _allEntries)
        {
            if (!matchesHelperQuery(e, q))
                continue;
            if (e.health == HelperHealth.damaged || e.health == HelperHealth.alert)
                attention ~= e;
            else if (e.installed)
                installed ~= e;
            else
                available ~= e;
        }

        if (attention.length > 0)
            addSection("Needs Attention (Sorted by Severity)", 0xE85D5D, attention);
        if (installed.length > 0)
            addSection("Installed Helpers", 0xEEF1F5, installed);
        if (available.length > 0)
            addSection("Available Helpers", 0x9AA7B8, available);

        if (attention.length == 0 && installed.length == 0 && available.length == 0)
        {
            auto empty = new TextWidget(null, "No helpers match your filter. Try `system`, `workspace`, `daemon`, or `hook`."d);
            empty.fontSize(11).textColor(0x8B949E).padding(20);
            _cardsContainer.addChild(empty);
        }
    }

    private void addSection(string heading, uint headingColor, HelperEntry[] entries)
    {
        auto h = new TextWidget(null, to!dstring(heading));
        h.fontSize(13).fontWeight(700).textColor(headingColor).margins(Rect(4, 10, 4, 6));
        _cardsContainer.addChild(h);

        for (size_t i = 0; i < entries.length; i += 2)
        {
            auto row = new HorizontalLayout();
            row.layoutWidth(FILL_PARENT);
            row.addChild(buildCard(entries[i]));
            if (i + 1 < entries.length)
                row.addChild(buildCard(entries[i + 1]));
            else
            {
                auto spacer = new VerticalLayout();
                spacer.layoutWidth(FILL_PARENT);
                row.addChild(spacer);
            }
            _cardsContainer.addChild(row);
        }
    }

    private Widget buildCard(HelperEntry entry)
    {
        uint bgColor = (entry.health == HelperHealth.damaged) ? 0x261B1D
            : (entry.health == HelperHealth.alert ? 0x252119 : 0x1B2028);
        uint badgeColor = (entry.health == HelperHealth.damaged) ? 0xE85D5D
            : (entry.health == HelperHealth.alert ? 0xE59A38
            : (entry.health == HelperHealth.healthy ? 0x34C38F : 0x8B949E));

        auto card = new VerticalLayout("helper_card_" ~ entry.id);
        card.layoutWidth(FILL_PARENT).minHeight(164);
        card.padding(14).margins(Rect(4, 4, 4, 4)).backgroundColor(bgColor);

        // Top line: Title + Status badge
        auto top = new HorizontalLayout();
        top.layoutWidth(FILL_PARENT);

        auto title = new TextWidget(null, to!dstring(entry.title));
        title.fontSize(13).fontWeight(700).textColor(0xEEF1F5).layoutWidth(FILL_PARENT);
        top.addChild(title);

        auto badge = new TextWidget(null, to!dstring("[" ~ entry.statusBadge ~ "]"));
        badge.fontSize(9).fontWeight(700).textColor(badgeColor).padding(Rect(6, 2, 0, 0));
        top.addChild(badge);
        card.addChild(top);

        // 3-Axis Taxonomy Strip: Layer(s) · Runtime(s) · Role(s)
        string[] layerChips = entry.taxonomy.layers;
        string[] runChips;
        foreach (r; entry.taxonomy.runtimes) runChips ~= cast(string) r;
        string[] roleChips;
        foreach (rl; entry.taxonomy.roles) roleChips ~= cast(string) rl;

        string tagLine = "Layer: " ~ layerChips.join(", ")
            ~ "  |  Runtime: " ~ runChips.join(", ")
            ~ "  |  Role: " ~ roleChips.join(", ");
        auto tagsWidget = new TextWidget(null, to!dstring(tagLine));
        tagsWidget.fontSize(9).textColor(0x7FA8D6).margins(Rect(0, 4, 0, 4));
        card.addChild(tagsWidget);

        // Short plain-English description
        auto desc = new TextWidget(null, to!dstring(entry.shortDescription));
        desc.fontSize(10).textColor(0xA6B0BE).margins(Rect(0, 2, 0, 6));
        card.addChild(desc);

        // Inline problem summary when damaged/alerted
        if (entry.problemSummary.length > 0)
        {
            auto prob = new TextWidget(null, to!dstring("! " ~ entry.problemSummary));
            prob.fontSize(10).fontWeight(600).textColor(badgeColor).margins(Rect(0, 0, 0, 8));
            card.addChild(prob);
        }

        auto pushDown = new VSpacer();
        pushDown.layoutHeight(FILL_PARENT);
        card.addChild(pushDown);

        // Bottom controls: Details | PlayTime/Docs | Enable Toggle
        auto actions = new HorizontalLayout();
        actions.layoutWidth(FILL_PARENT);

        auto detailsBtn = new Button(null, "Details"d);
        detailsBtn.click = delegate(Widget w) {
            showAuditDialog(entry);
            return true;
        };
        actions.addChild(detailsBtn);

        if (entry.playtimePlaybook.length > 0)
        {
            auto ptBtn = new Button(null, entry.installed ? "Re-run PlayTime"d : "Install (PlayTime)"d);
            ptBtn.click = delegate(Widget w) {
                if (_window !is null)
                {
                    _window.showMessageBox(
                        to!dstring("PlayTime Setup — " ~ entry.title),
                        to!dstring(
                            "PlayTime handles resumable installation and retries.\n\n" ~
                            "Playbook: " ~ entry.playtimePlaybook ~ "\n\n" ~
                            "After PlayTime completes, click Refresh on the Helpers page to audit live status."
                        )
                    );
                }
                return true;
            };
            actions.addChild(ptBtn);
        }
        else if (entry.docsUrl.length > 0)
        {
            auto docsBtn = new Button(null, "Docs"d);
            docsBtn.click = delegate(Widget w) {
                openUrlInBrowser(entry.docsUrl);
                return true;
            };
            actions.addChild(docsBtn);
        }

        auto hSpacer = new HSpacer();
        hSpacer.layoutWidth(FILL_PARENT);
        actions.addChild(hSpacer);

        if (entry.supportsToggle)
        {
            auto toggle = new CheckBox(null, entry.enabled ? "Enabled"d : "Disabled"d);
            toggle.checked = entry.enabled;
            toggle.checkChange = delegate(Widget src, bool checked) {
                string msg = toggleHelperEnabled(entry, checked);
                refresh();
                if (_window !is null && msg.length > 0)
                    _window.showMessageBox(to!dstring(entry.title), to!dstring(msg));
                return true;
            };
            actions.addChild(toggle);
        }

        card.addChild(actions);
        return card;
    }

    private void showAuditDialog(HelperEntry entry)
    {
        if (_window is null) return;
        string bodyText = entry.shortDescription ~ "\n\n";
        bodyText ~= "Tags: " ~ entry.taxonomy.allTagTokens().join(", ") ~ "\n";
        bodyText ~= "Status: " ~ entry.statusBadge ~ "\n";
        if (entry.problemSummary.length > 0)
            bodyText ~= "Alert: " ~ entry.problemSummary ~ "\n";
        if (entry.auditDetails.length > 0)
        {
            bodyText ~= "\nAudit Trail:\n";
            foreach (line; entry.auditDetails)
                bodyText ~= "  - " ~ line ~ "\n";
        }
        if (entry.playtimePlaybook.length > 0)
            bodyText ~= "\nPlayTime Playbook: " ~ entry.playtimePlaybook ~ "\n";
        if (entry.docsUrl.length > 0)
            bodyText ~= "Docs: " ~ entry.docsUrl ~ "\n";

        _window.showMessageBox(to!dstring(entry.title ~ " — Audit Details"), to!dstring(bodyText));
    }
}
