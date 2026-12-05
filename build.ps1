<#
.SYNOPSIS
    Builds c:\Users\bevan\Documents\BeverlyHub\eldforge\main.lua from modular files in src\*.lua.
    Verifies Luau block structure and reports UI coverage metrics.
#>
param(
    [switch]$Quiet
)

$ErrorActionPreference = "Stop"

$Root = $PSScriptRoot
$SrcDir = Join-Path $Root "src"
$OutPath = Join-Path $Root "main.lua"
$FreeOutPath = Join-Path $Root "main_free.lua"

if (-not (Test-Path $SrcDir)) {
    throw "Source directory not found: $SrcDir"
}

$Files = Get-ChildItem -Path $SrcDir -Filter "*.lua" | Sort-Object Name
if ($Files.Count -eq 0) {
    throw "No .lua files found in $SrcDir"
}

# Concatenate modules cleanly with LF line endings
$Sb = New-Object System.Text.StringBuilder
foreach ($File in $Files) {
    $Raw = [System.IO.File]::ReadAllText($File.FullName, [System.Text.Encoding]::UTF8)
    $Norm = $Raw.Replace("`r`n", "`n").Replace("`r", "`n").TrimEnd("`n", "`r")
    [void]$Sb.Append($Norm)
    [void]$Sb.Append("`n`n")
}

$Bundle = $Sb.ToString().TrimEnd("`n") + "`n"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutPath, $Bundle, $Utf8NoBom)

# Build Free edition clone (main_free.lua) with InstaKill hard-disabled
$FreeBundle = $Bundle `
    -replace 'Edition\s*=\s*"Premium"', 'Edition       = "Free"' `
    -replace 'AllowInstaKill\s*=\s*true', 'AllowInstaKill = false'
if ($FreeBundle -eq $Bundle -or $FreeBundle -notmatch 'AllowInstaKill = false') {
    throw "Failed to generate Free edition flags for main_free.lua"
}
[System.IO.File]::WriteAllText($FreeOutPath, $FreeBundle, $Utf8NoBom)

# Luau block-balance verifier (strips strings & comments accurately before counting openers/closers)
$CSharpSource = @'
using System;
using System.Collections.Generic;
using System.Text;

public static class LuauBlockVerifier
{
    public static string Check(string src)
    {
        int n = src.Length;
        var clean = new StringBuilder(n);
        int i = 0;
        int line = 1;

        while (i < n)
        {
            char c = src[i];
            if (c == '\n') { line++; clean.Append('\n'); i++; continue; }

            // Comments: -- or --[=*[
            if (c == '-' && i + 1 < n && src[i + 1] == '-')
            {
                i += 2;
                int eqs = -1;
                if (i < n && src[i] == '[')
                {
                    int j = i + 1;
                    while (j < n && src[j] == '=') j++;
                    if (j < n && src[j] == '[')
                    {
                        eqs = j - (i + 1);
                        i = j + 1;
                    }
                }
                if (eqs >= 0)
                {
                    while (i < n)
                    {
                        if (src[i] == '\n') { line++; clean.Append('\n'); }
                        if (src[i] == ']')
                        {
                            int k = i + 1;
                            int count = 0;
                            while (k < n && src[k] == '=' && count < eqs) { k++; count++; }
                            if (count == eqs && k < n && src[k] == ']')
                            {
                                i = k + 1;
                                break;
                            }
                        }
                        i++;
                    }
                }
                else
                {
                    while (i < n && src[i] != '\n') i++;
                }
                clean.Append(' ');
                continue;
            }

            // Long strings [=*[ ... ]=*]
            if (c == '[')
            {
                int j = i + 1;
                while (j < n && src[j] == '=') j++;
                if (j < n && src[j] == '[')
                {
                    int eqs = j - (i + 1);
                    i = j + 1;
                    while (i < n)
                    {
                        if (src[i] == '\n') { line++; clean.Append('\n'); }
                        if (src[i] == ']')
                        {
                            int k = i + 1;
                            int count = 0;
                            while (k < n && src[k] == '=' && count < eqs) { k++; count++; }
                            if (count == eqs && k < n && src[k] == ']')
                            {
                                i = k + 1;
                                break;
                            }
                        }
                        i++;
                    }
                    clean.Append(" \"\" ");
                    continue;
                }
            }

            // Quoted strings '...' or "..."
            if (c == '"' || c == '\'')
            {
                char q = c;
                i++;
                while (i < n)
                {
                    char sc = src[i];
                    if (sc == '\\') { i += 2; continue; }
                    if (sc == '\n') { line++; clean.Append('\n'); i++; break; }
                    if (sc == q) { i++; break; }
                    i++;
                }
                clean.Append(" \"\" ");
                continue;
            }

            // Backtick interpolated strings `...`
            if (c == '`')
            {
                i++;
                while (i < n)
                {
                    char sc = src[i];
                    if (sc == '\\') { i += 2; continue; }
                    if (sc == '\n') { line++; clean.Append('\n'); i++; break; }
                    if (sc == '`') { i++; break; }
                    i++;
                }
                clean.Append(" \"\" ");
                continue;
            }

            clean.Append(c);
            i++;
        }

        string code = clean.ToString();
        var stack = new Stack<Tuple<string, int>>();
        int curLine = 1;
        int len = code.Length;
        int idx = 0;

        string prevWord = "";
        char prevNonSpace = '\0';

        while (idx < len)
        {
            char ch = code[idx];
            if (ch == '\n') { curLine++; idx++; continue; }
            if (char.IsWhiteSpace(ch)) { idx++; continue; }

            if (char.IsLetter(ch) || ch == '_')
            {
                int start = idx;
                while (idx < len && (char.IsLetterOrDigit(code[idx]) || code[idx] == '_')) idx++;
                string w = code.Substring(start, idx - start);

                bool isField = (prevNonSpace == '.' || prevNonSpace == ':');
                // Check next non-whitespace char to ignore table key assignments like { function = ... } or { do = ... } or { end = ... }
                int nextIdx = idx;
                while (nextIdx < len && char.IsWhiteSpace(code[nextIdx]) && code[nextIdx] != '\n') nextIdx++;
                bool nextIsAssign = (nextIdx < len && code[nextIdx] == '=' && (nextIdx + 1 >= len || code[nextIdx + 1] != '='));

                if (!isField && !nextIsAssign)
                {
                    if (w == "function" || w == "if" || w == "repeat")
                    {
                        // "if" only pushes inside expressions? Wait: Luau inline "if cond then x else y" has NO "end"!
                        if (w == "if")
                        {
                            // Detect Luau inline if-then-else expression vs statement if:
                            // Statement if NEVER follows '=' or '(' etc., while expression if follows '=', '(', ',', '{', '[', operators, 'return', 'and', 'or', 'not'.
                            bool isExprIf = (prevNonSpace == '=' || prevNonSpace == '(' || prevNonSpace == ',' || prevNonSpace == '{' || prevNonSpace == '[' ||
                                prevNonSpace == '+' || prevNonSpace == '-' || prevNonSpace == '*' || prevNonSpace == '/' || prevNonSpace == '%' ||
                                prevWord == "return" || prevWord == "and" || prevWord == "or" || prevWord == "not");
                            if (!isExprIf)
                            {
                                stack.Push(Tuple.Create("if", curLine));
                            }
                        }
                        else
                        {
                            stack.Push(Tuple.Create(w, curLine));
                        }
                    }
                    else if (w == "do")
                    {
                        stack.Push(Tuple.Create("do", curLine));
                    }
                    else if (w == "then")
                    {
                        // no-op; opener already pushed by if
                    }
                    else if (w == "end")
                    {
                        if (stack.Count == 0)
                            return string.Format("Unexpected 'end' at line {0} (stack empty)", curLine);
                        var top = stack.Pop();
                        if (top.Item1 == "repeat")
                            return string.Format("'repeat' at line {0} closed by 'end' at line {1}", top.Item2, curLine);
                    }
                    else if (w == "until")
                    {
                        if (stack.Count == 0)
                            return string.Format("Unexpected 'until' at line {0} (stack empty)", curLine);
                        var top = stack.Pop();
                        if (top.Item1 != "repeat")
                            return string.Format("'{0}' at line {1} closed by 'until' at line {2}", top.Item1, top.Item2, curLine);
                    }
                }

                prevWord = w;
                prevNonSpace = ch;
                continue;
            }

            // Advance digits / symbols
            if (char.IsDigit(ch))
            {
                while (idx < len && (char.IsLetterOrDigit(code[idx]) || code[idx] == '.' || code[idx] == '_')) idx++;
                prevWord = "";
                prevNonSpace = '0';
                continue;
            }

            prevWord = "";
            prevNonSpace = ch;
            idx++;
        }

        if (stack.Count > 0)
        {
            var top = stack.Peek();
            return string.Format("Unclosed '{0}' opened at line {1} ({2} unclosed)", top.Item1, top.Item2, stack.Count);
        }

        return "OK";
    }
}
'@

Add-Type -TypeDefinition $CSharpSource -Language CSharp -ErrorAction SilentlyContinue | Out-Null

foreach ($File in $Files) {
    $SrcText = [System.IO.File]::ReadAllText($File.FullName, $Utf8NoBom)
    $Res = [LuauBlockVerifier]::Check($SrcText)
    if ($Res -ne "OK") {
        throw "Syntax/block error in $($File.Name): $Res"
    }
}

$BundleRes = [LuauBlockVerifier]::Check($Bundle)
if ($BundleRes -ne "OK") {
    throw "Syntax/block error in bundled main.lua: $BundleRes"
}

$FreeBundleRes = [LuauBlockVerifier]::Check($FreeBundle)
if ($FreeBundleRes -ne "OK") {
    throw "Syntax/block error in bundled main_free.lua: $FreeBundleRes"
}

$UiPath = Join-Path $SrcDir "10_ui_builder.lua"
$TabCount = 0
$ToggleCount = 0
$BindMultiCount = 0
$DepBoxCount = 0
if (Test-Path $UiPath) {
    $UiText = [System.IO.File]::ReadAllText($UiPath, $Utf8NoBom)
    $TabCount = ([regex]::Matches($UiText, '\bcat\w+:AddTab\(')).Count
    $ToggleCount = ([regex]::Matches($UiText, ':AddToggle\(')).Count
    $BindMultiCount = ([regex]::Matches($UiText, '\bbindMulti\(')).Count
    $DepBoxCount = ([regex]::Matches($UiText, ':AddDependencyBox\(')).Count
}

if (-not $Quiet) {
    $TotalLines = ($Bundle -split "`n").Count
    $Kb = [Math]::Round($Bundle.Length / 1024.0, 1)
    $FreeKb = [Math]::Round($FreeBundle.Length / 1024.0, 1)
    Write-Host "[Fluffy] Built main.lua (Premium): $TotalLines lines ($Kb KB) & main_free.lua (Free): $FreeKb KB | Block check: OK"
    Write-Host "[Fluffy] UI metrics: $TabCount tabs | $ToggleCount toggles | $BindMultiCount multi-binds | $DepBoxCount dependency boxes"
}
