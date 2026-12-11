# Point WoW's AddOns folders at this checkout, so an edit here is in the game after /reload.
#
#   powershell -File guild-addons\link_addons.ps1              every add-on in guild-addons\addons.py
#   powershell -File guild-addons\link_addons.ps1 DezzStreak   one (its title works too: "Service Inviter")
#
# A name that is no add-on stops the run before anything is linked.
#
# For each add-on: if AddOns\<Name> is already a link to the checkout, nothing happens. If it is an ordinary
# folder, every file in it (except *.bak) must match the checkout, ignoring line endings; any difference stops
# that add-on with a list, and nothing is moved. Otherwise the folder is renamed <Name>.bak (WoW does not load
# it, the name no longer matches its .toc) and replaced by a junction. Delete the .bak once the owner has played.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Names)
$ErrorActionPreference = 'Stop'
$WowAddOns = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns'
$Repo = Split-Path $PSScriptRoot -Parent

$list = python -c "import sys; sys.path.insert(0, r'$PSScriptRoot'); from addons import ADDONS; print('\n'.join(a.name + '|' + a.folder + '|' + a.title for a in ADDONS))"
$wanted = @($list | Where-Object { $_ } | ForEach-Object { $n, $f, $t = $_ -split '\|'; [pscustomobject]@{ Name = $n; Title = $t; Folder = (Join-Path $Repo ($f -replace '/', '\')) } })
if ($LASTEXITCODE -ne 0 -or -not $wanted) { 'could not read the add-on list (guild-addons\addons.json, with python)'; exit 1 }
$Names = @($Names | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })   # one two, or one,two
if ($Names) {
    # by folder name or title, spaces and hyphens aside: "Service Inviter" is ServiceInviter
    $plain = { param($s) ($s -replace '[ -]', '').ToLower() }
    $unknown = @($Names | Where-Object { $w = & $plain $_; -not ($wanted | Where-Object { (& $plain $_.Name) -eq $w -or (& $plain $_.Title) -eq $w }) })
    if ($unknown) { $unknown | ForEach-Object { "no add-on named $_" }; exit 1 }
    $asked = @($Names | ForEach-Object { & $plain $_ })
    $wanted = @($wanted | Where-Object { $asked -contains (& $plain $_.Name) -or $asked -contains (& $plain $_.Title) })
}

function Read-Normalized($path) { ([IO.File]::ReadAllText($path) -replace "`r`n", "`n").TrimEnd() }

$failed = 0
foreach ($a in $wanted) {
    $live = Join-Path $WowAddOns $a.Name
    $item = Get-Item -LiteralPath $live -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'Junction') {
        $target = @($item.Target)[0]
        if ((Resolve-Path $target).Path -eq (Resolve-Path $a.Folder).Path) { "$($a.Name): already linked"; continue }
        "$($a.Name): STOP, linked somewhere else: $target"; $failed++; continue
    }
    if ($item) {
        $diff = @()
        foreach ($f in Get-ChildItem -LiteralPath $live -Recurse -File | Where-Object { $_.Name -notlike '*.bak' }) {
            $rel = $f.FullName.Substring($live.Length + 1)
            $mine = Join-Path $a.Folder $rel
            if (-not (Test-Path -LiteralPath $mine)) { $diff += "only in AddOns: $rel" }
            elseif ((Read-Normalized $f.FullName) -ne (Read-Normalized $mine)) { $diff += "differs: $rel" }
        }
        foreach ($f in Get-ChildItem -LiteralPath $a.Folder -Recurse -File) {
            $rel = $f.FullName.Substring($a.Folder.Length + 1)
            if (-not (Test-Path -LiteralPath (Join-Path $live $rel))) { $diff += "only in the checkout: $rel" }
        }
        if ($diff) { "$($a.Name): STOP, AddOns and the checkout differ, nothing moved:"; $diff | ForEach-Object { "   $_" }; $failed++; continue }
        $bak = "$($a.Name).bak"
        if (Test-Path -LiteralPath (Join-Path $WowAddOns $bak)) { "$($a.Name): STOP, $bak already exists"; $failed++; continue }
        Rename-Item -LiteralPath $live -NewName $bak
    }
    New-Item -ItemType Junction -Path $live -Target $a.Folder | Out-Null
    $toc = Join-Path $live "$($a.Name).toc"
    if (-not (Test-Path -LiteralPath $toc)) { "$($a.Name): STOP, linked but no $($a.Name).toc through the link"; $failed++; continue }
    "$($a.Name): linked to $($a.Folder)" + $(if ($item) { " (old folder kept as $($a.Name).bak)" } else { '' })
}
if ($failed) { exit 1 }
