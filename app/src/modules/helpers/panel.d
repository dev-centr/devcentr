module modules.helpers.panel;

import dlangui;
import modules.helpers.model;
import modules.helpers.probes;
import modules.helpers.registry;
import modules.infra.ui : openUrlInBrowser;
import std.array : join;
import std.conv : to;
import std.format : format;
import std.string : strip;

/// Full-page Helpers Status, System Conditions & Case Reviewer Board.
/// Separates underlying System Conditions (OS flaws / thresholds) from Helper operational status,
/// supports 3-axis typology filtering, and includes an inline Case Reviewer with local JSONL logs
/// and one-click pre-filled GitHub compatibility issue reporting.
class HelpersStatusPanel : VerticalLayout
{
    private Window _window;
    private EditLine _searchBox;
    private TextWidget _summaryLabel;
    private VerticalLayout _reviewerHost;
    private ScrollWidget _scroll;
    private VerticalLayout _cardsContainer;
    private SystemCondition[] _conditions;
    private HelperEntry[] _allEntries;
    private string _activeReviewerHelperId;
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
        auto title = new TextWidget(null, "Helpers & System Conditions"d);
        title.fontSize(18).fontWeight(800).textColor(0xEEF1F5);
        titleCol.addChild(title);

        auto subtitle = new TextWidget(null,
            "System conditions (OS flaws/thresholds) are tracked separately from Helper operational health. Open Case Reviewer on any Helper to inspect compat logs or report status on GitHub."d);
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

        // Search bar + Quick Tag Filter Chips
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
        chipRow.layoutWidth(FILL_PARENT).margins(Rect(0, 0, 0, 8));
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

        // Inline Case Reviewer host (hidden until user opens Case Reviewer on a Helper)
        _reviewerHost = new VerticalLayout("caseReviewerHost");
        _reviewerHost.layoutWidth(FILL_PARENT);
        addChild(_reviewerHost);

        // Scrollable board (System Conditions strip + Helper cards)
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
        _conditions = collectSystemConditions();
        _allEntries = collectAllHelpers();

        size_t condAlerts = countAttentionConditions(_conditions);
        size_t helperAlerts = countAttentionHelpers(_allEntries);
        size_t totalAttention = condAlerts + helperAlerts;
        size_t running = 0;
        foreach (e; _allEntries)
            if (e.health == HelperHealth.healthy)
                running++;

        if (totalAttention > 0)
        {
            _summaryLabel.text = to!dstring(format("%d condition(s)  |  %d helper alert(s)  |  %d running",
                condAlerts, helperAlerts, running));
            _summaryLabel.textColor(0xE85D5D);
        }
        else
        {
            _summaryLabel.text = to!dstring(format("All clear  |  %d running  |  OS %s",
                running, currentOsBuildSignature()));
            _summaryLabel.textColor(0x34C38F);
        }

        if (_onAttentionCountChanged !is null)
            _onAttentionCountChanged(totalAttention);

        renderCaseReviewer();
        renderCards();
    }

    /// Deep-link entry point (e.g. `DevCentr.exe --mode=helpers --helper=explorer-path-fix`).
    void focusHelper(string helperId)
    {
        _activeReviewerHelperId = helperId;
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
                return;
            }
        }
    }

    private void renderCaseReviewer()
    {
        _reviewerHost.removeAllChildren();
        if (_activeReviewerHelperId.length == 0)
            return;

        HelperEntry entry;
        bool found = false;
        foreach (e; _allEntries)
        {
            if (e.id == _activeReviewerHelperId)
            {
                entry = e;
                found = true;
                break;
            }
        }
        if (!found)
            return;

        string osBuild = currentOsBuildSignature();
        auto recentLogs = readProbeLogLinesForHelper(entry.id, 10);

        auto box = new VerticalLayout("caseReviewerBox");
        box.layoutWidth(FILL_PARENT).padding(12).margins(Rect(0, 0, 0, 10)).backgroundColor(0x1C222D);

        auto top = new HorizontalLayout();
        top.layoutWidth(FILL_PARENT).margins(Rect(0, 0, 0, 6));
        auto heading = new TextWidget(null, to!dstring(format("Case Reviewer — %s  [%s | OS %s]",
            entry.title, entry.statusBadge, osBuild)));
        heading.fontSize(12).fontWeight(700).textColor(0xEEF1F5).layoutWidth(FILL_PARENT);
        top.addChild(heading);

        auto closeBtn = new Button(null, "Close"d);
        closeBtn.click = delegate(Widget w) {
            _activeReviewerHelperId = "";
            renderCaseReviewer();
            return true;
        };
        top.addChild(closeBtn);
        box.addChild(top);

        auto meta = new TextWidget(null, to!dstring(format("Verification: %s (%s)  |  Log: %s",
            cast(string) entry.verificationKind, cast(string) entry.verificationState, compatLogFilePath())));
        meta.fontSize(9).textColor(0x7FA8D6).margins(Rect(0, 0, 0, 6));
        box.addChild(meta);

        if (entry.verificationSummary.length > 0)
        {
            auto vs = new TextWidget(null, to!dstring("Status: " ~ entry.verificationSummary));
            vs.fontSize(10).textColor(0xD8E1EC).margins(Rect(0, 0, 0, 4));
            box.addChild(vs);
        }

        if (entry.auditDetails.length > 0)
        {
            auto ah = new TextWidget(null, "Audit Details:"d);
            ah.fontSize(10).fontWeight(700).textColor(0xA6B0BE).margins(Rect(0, 4, 0, 2));
            box.addChild(ah);
            foreach (line; entry.auditDetails)
            {
                auto ln = new TextWidget(null, to!dstring("  • " ~ line));
                ln.fontSize(9).textColor(0xC5D0DC);
                box.addChild(ln);
            }
        }

        auto lh = new TextWidget(null, to!dstring(format("Recent Compatibility & Verification Log (%d entries):", recentLogs.length)));
        lh.fontSize(10).fontWeight(700).textColor(0xA6B0BE).margins(Rect(0, 6, 0, 2));
        box.addChild(lh);

        if (recentLogs.length == 0)
        {
            auto none = new TextWidget(null, "  (No probe runs logged yet — click Run Compat Probe or Run Self-Test below.)"d);
            none.fontSize(9).textColor(0x8B949E);
            box.addChild(none);
        }
        else
        {
            foreach (l; recentLogs)
            {
                auto ln = new TextWidget(null, to!dstring("  " ~ l));
                ln.fontSize(9).textColor(0x9EC2E6);
                box.addChild(ln);
            }
        }

        if (entry.verificationKind == VerificationKind.humanVisual && entry.visualCheckPrompt.length > 0)
        {
            auto vp = new TextWidget(null, to!dstring("Visual Check Prompt: " ~ entry.visualCheckPrompt));
            vp.fontSize(10).fontWeight(600).textColor(0xE5B567).margins(Rect(0, 6, 0, 4));
            box.addChild(vp);
        }

        // Case Reviewer Action Bar
        auto bar = new HorizontalLayout();
        bar.layoutWidth(FILL_PARENT).margins(Rect(0, 8, 0, 0));

        if (entry.compatCommand.length > 0)
        {
            auto compatBtn = new Button(null, "Run Compat Probe"d);
            compatBtn.click = delegate(Widget w) {
                runCompatDelegate(entry);
                refresh();
                return true;
            };
            bar.addChild(compatBtn);
        }

        if (entry.verifyCommand.length > 0)
        {
            auto verifyBtn = new Button(null, "Run Self-Test"d);
            verifyBtn.click = delegate(Widget w) {
                runVerifyDelegate(entry);
                refresh();
                return true;
            };
            bar.addChild(verifyBtn);
        }

        if (entry.verificationKind == VerificationKind.humanVisual)
        {
            auto passBtn = new Button(null, "Visual: Works"d);
            passBtn.click = delegate(Widget w) {
                recordHumanAttestation(entry.id, true, "Confirmed via DevCentr Case Reviewer");
                refresh();
                return true;
            };
            bar.addChild(passBtn);

            auto failBtn = new Button(null, "Visual: Broken"d);
            failBtn.click = delegate(Widget w) {
                recordHumanAttestation(entry.id, false, "Reported broken via DevCentr Case Reviewer");
                refresh();
                return true;
            };
            bar.addChild(failBtn);
        }

        auto sp = new HSpacer();
        sp.layoutWidth(FILL_PARENT);
        bar.addChild(sp);

        auto ghBtn = new Button(null, "Report on GitHub"d);
        ghBtn.click = delegate(Widget w) {
            auto latestLogs = readProbeLogLinesForHelper(entry.id, 10);
            string url = buildGitHubCompatIssueUrl(entry, currentOsBuildSignature(), latestLogs);
            openUrlInBrowser(url);
            return true;
        };
        bar.addChild(ghBtn);

        box.addChild(bar);
        _reviewerHost.addChild(box);
    }

    private void renderCards()
    {
        _cardsContainer.removeAllChildren();
        string q = _searchBox ? to!string(_searchBox.text).strip() : "";

        // 1. System Conditions Strip (separate from Helper operational health!)
        if (_conditions.length > 0 && q.length == 0)
        {
            auto ch = new TextWidget(null, "System Conditions (OS Flaws & Thresholds)"d);
            ch.fontSize(13).fontWeight(700).textColor(0xE59A38).margins(Rect(4, 6, 4, 6));
            _cardsContainer.addChild(ch);

            foreach (c; _conditions)
                _cardsContainer.addChild(buildConditionBanner(c));
        }

        // 2. Helper Cards (Operational & Verification Health)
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
            addSection("Helpers Needing Attention", 0xE85D5D, attention);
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

    private Widget buildConditionBanner(SystemCondition c)
    {
        uint bg = (c.severity == ConditionSeverity.critical) ? 0x2B191C
            : (c.severity == ConditionSeverity.warning ? 0x282217
            : (c.severity == ConditionSeverity.mitigated ? 0x172620 : 0x1A2029));
        uint fg = (c.severity == ConditionSeverity.critical) ? 0xE85D5D
            : (c.severity == ConditionSeverity.warning ? 0xE59A38
            : (c.severity == ConditionSeverity.mitigated ? 0x34C38F : 0x7FA8D6));

        auto card = new VerticalLayout("condition_" ~ c.id);
        card.layoutWidth(FILL_PARENT).padding(12).margins(Rect(4, 2, 4, 8)).backgroundColor(bg);

        auto top = new HorizontalLayout();
        top.layoutWidth(FILL_PARENT);
        auto t = new TextWidget(null, to!dstring(c.title));
        t.fontSize(12).fontWeight(700).textColor(0xEEF1F5).layoutWidth(FILL_PARENT);
        top.addChild(t);
        auto b = new TextWidget(null, to!dstring("[" ~ c.badge ~ "]"));
        b.fontSize(9).fontWeight(700).textColor(fg);
        top.addChild(b);
        card.addChild(top);

        auto s = new TextWidget(null, to!dstring(c.summary));
        s.fontSize(10).fontWeight(600).textColor(fg).margins(Rect(0, 3, 0, 3));
        card.addChild(s);

        auto fb = new TextWidget(null, to!dstring("Fallback: " ~ c.fallbackAction));
        fb.fontSize(9).textColor(0xA6B0BE);
        card.addChild(fb);

        auto bar = new HorizontalLayout();
        bar.layoutWidth(FILL_PARENT).margins(Rect(0, 6, 0, 0));
        if (c.remediationHelperIds.length > 0)
        {
            string targetId = c.remediationHelperIds[0];
            auto inspectBtn = new Button(null, to!dstring("Inspect Helper (" ~ targetId ~ ")"));
            inspectBtn.click = delegate(Widget w) {
                _activeReviewerHelperId = targetId;
                renderCaseReviewer();
                return true;
            };
            bar.addChild(inspectBtn);
        }
        if (c.docsUrl.length > 0)
        {
            auto docsBtn = new Button(null, "Read Docs"d);
            docsBtn.click = delegate(Widget w) {
                openUrlInBrowser(c.docsUrl);
                return true;
            };
            bar.addChild(docsBtn);
        }
        card.addChild(bar);
        return card;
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
        card.layoutWidth(FILL_PARENT).minHeight(176);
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

        // 3-Axis Taxonomy Strip
        string[] runChips;
        foreach (r; entry.taxonomy.runtimes) runChips ~= cast(string) r;
        string[] roleChips;
        foreach (rl; entry.taxonomy.roles) roleChips ~= cast(string) rl;

        string tagLine = "Layer: " ~ entry.taxonomy.layers.join(", ")
            ~ "  |  Runtime: " ~ runChips.join(", ")
            ~ "  |  Role: " ~ roleChips.join(", ");
        auto tagsWidget = new TextWidget(null, to!dstring(tagLine));
        tagsWidget.fontSize(9).textColor(0x7FA8D6).margins(Rect(0, 4, 0, 4));
        card.addChild(tagsWidget);

        // Short plain-English description
        auto desc = new TextWidget(null, to!dstring(entry.shortDescription));
        desc.fontSize(10).textColor(0xA6B0BE).margins(Rect(0, 2, 0, 4));
        card.addChild(desc);

        // Verification tier & state line
        if (entry.verificationSummary.length > 0)
        {
            uint vColor = (entry.verificationState == VerificationState.verified) ? 0x34C38F
                : (entry.verificationState == VerificationState.failed ? 0xE85D5D : 0x9EC2E6);
            auto vLine = new TextWidget(null, to!dstring("Check: " ~ entry.verificationSummary));
            vLine.fontSize(9).textColor(vColor).margins(Rect(0, 0, 0, 4));
            card.addChild(vLine);
        }

        // Inline problem summary when the Helper itself is broken/stale/incompatible
        if (entry.problemSummary.length > 0)
        {
            auto prob = new TextWidget(null, to!dstring("! " ~ entry.problemSummary));
            prob.fontSize(10).fontWeight(600).textColor(badgeColor).margins(Rect(0, 0, 0, 6));
            card.addChild(prob);
        }

        auto pushDown = new VSpacer();
        pushDown.layoutHeight(FILL_PARENT);
        card.addChild(pushDown);

        // Bottom controls: Case Reviewer | Verify / PlayTime / Docs | Enable Toggle
        auto actions = new HorizontalLayout();
        actions.layoutWidth(FILL_PARENT);

        auto reviewBtn = new Button(null, "Case Reviewer"d);
        reviewBtn.click = delegate(Widget w) {
            _activeReviewerHelperId = entry.id;
            renderCaseReviewer();
            return true;
        };
        actions.addChild(reviewBtn);

        if (entry.verifyCommand.length > 0)
        {
            auto vBtn = new Button(null, "Verify"d);
            vBtn.click = delegate(Widget w) {
                runVerifyDelegate(entry);
                _activeReviewerHelperId = entry.id;
                refresh();
                return true;
            };
            actions.addChild(vBtn);
        }
        else if (entry.playtimePlaybook.length > 0)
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
}
