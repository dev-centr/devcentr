module modules.appearance.fonts;

import modules.appearance.settings;
import std.algorithm : equal;
import std.uni : toLower;
import std.array : split;

enum string FONT_PREVIEW_PANGRAM =
    "0O 1lI 8B -- The quick brown fox jumps over the lazy dog.";

enum string FONT_PREVIEW_LIGATURES = "!= === -> |>";

enum string FONT_PREVIEW_D_SAMPLE = q{
void main() {
    import std.stdio : writeln;
    const ids = ["cascadia", "jetbrains"]; // 0 vs O, 1 vs l
    foreach (id; ids)
        writeln("pin ", id);
}
};

/// Default editable preview text (pangram + D sample from font-lock spec).
string defaultFontPreviewText()
{
    import std.conv : to;
    return FONT_PREVIEW_PANGRAM ~ "\n\n" ~ to!string(FONT_PREVIEW_D_SAMPLE);
}

version (Windows)
{
    import core.sys.windows.windows;

    pragma(lib, "gdi32");

    private struct FaceQuery
    {
        wstring wanted;
        bool found;
    }

    private extern (Windows) int onFontFamily(const(LOGFONTW)* lf, const(TEXTMETRICW)* tm, DWORD type, LPARAM lp) nothrow
    {
        auto q = cast(FaceQuery*) lp;
        size_t n;
        while (n < lf.lfFaceName.length && lf.lfFaceName[n] != 0)
            n++;
        if (lf.lfFaceName[0 .. n] == q.wanted)
        {
            q.found = true;
            return 0;
        }
        return 1;
    }
}

/// True when the OS font list has `face` (GDI enumeration on Windows, fc-list elsewhere).
private bool isFaceListed(string face)
{
    version (Windows)
    {
        import std.utf : toUTF16;

        FaceQuery q;
        q.wanted = toUTF16(face);
        if (q.wanted.length >= LF_FACESIZE)
            return false;
        LOGFONTW lf;
        lf.lfCharSet = DEFAULT_CHARSET;
        lf.lfFaceName[0 .. q.wanted.length] = q.wanted[];
        auto dc = GetDC(null);
        scope (exit)
            ReleaseDC(null, dc);
        EnumFontFamiliesExW(dc, &lf, cast(FONTENUMPROCW) &onFontFamily, cast(LPARAM)&q, 0);
        return q.found;
    }
    else
    {
        import std.process : execute, Config;
        import std.string : splitLines, strip;

        try
        {
            auto r = execute(["fc-list", ":", "family"], null, Config.suppressConsole);
            if (r.status != 0)
                return false;
            foreach (line; r.output.splitLines)
                foreach (fam; line.split(","))
                    if (fam.strip.toLower == face.toLower)
                        return true;
        }
        catch (Exception)
        {
        }
        return false;
    }
}

private string[] monaspaceFaceVariants()
{
    return [
        CODE_FONT_MONASPACE,
        "Monaspace Argon",
        "Monaspace Radon",
        "Monaspace Krypton",
        "Monaspace Xenon",
    ];
}

/// True when the OS reports the face by name (no fallback chain).
bool isCodeFontInstalled(string face)
{
    if (!isAllowedCodeFont(face))
        return false;

    if (face == CODE_FONT_MONASPACE)
    {
        foreach (variant; monaspaceFaceVariants())
            if (isFaceListed(variant))
                return true;
        return false;
    }

    return isFaceListed(face);
}

/// Re-enumerate system fonts after an install. Font checks query the OS each
/// time (no cache), so this is a no-op kept for callers.
void refreshCodeFontCache()
{
}

/// Current primary face name (for labels / dialogs).
string currentCodeFontFace()
{
    return loadAppearanceSettings().codeFontFace;
}
