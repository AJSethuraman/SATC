# Run by Setup.bat. Makes sure Python and Tailscale are installed and Tailscale is signed in, then hands over to
# setup_gamepc.py, which does the rest. Windows asks before anything is installed; signing in is yours to do.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$tailscale = 'C:\Program Files\Tailscale\tailscale.exe'

# Windows PowerShell 5.1 under 'Stop' ends the script when a program writes to its error stream while that stream is
# redirected (2>`$null). So the functions that run a program quietly turn 'Stop' off for themselves (the setting is
# theirs alone and ends with them) and judge by the exit code and what was printed.
function Find-Python {
    $ErrorActionPreference = 'Continue'
    foreach ($v in '313', '312', '311', '310') {
        $p = Join-Path $env:LOCALAPPDATA "Programs\Python\Python$v\python.exe"
        if (Test-Path $p) { return $p }
    }
    $py = Get-Command py -ErrorAction SilentlyContinue
    if ($py) {
        $p = & $py.Source -3 -c "import sys; print(sys.executable)" 2>$null
        if ($LASTEXITCODE -eq 0 -and $p) { return $p.Trim() }
    }
    # the Microsoft Store's stand-in "python" in WindowsApps only opens the Store
    $p = Get-Command python -ErrorAction SilentlyContinue
    if ($p -and $p.Source -notlike '*WindowsApps*') { return $p.Source }
    return $null
}

function Install-WithWinget($id, $name, $page) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Host "  $name isn't installed, and this PC has no winget to install it. Get it from $page, then run Setup again."
        Start-Process $page
        exit 1
    }
    Write-Host "  Installing $name. Windows may ask you to allow it."
    winget install -e --id $id @args
}

Write-Host 'Python'
$python = Find-Python
if (-not $python) {
    Install-WithWinget 'Python.Python.3.12' 'Python' 'https://www.python.org/downloads/' --scope user
    $python = Find-Python
    if (-not $python) { Write-Host '  Python still not found. Run Setup again; if it says this twice, install it from python.org.'; exit 1 }
}
Write-Host "  $python"

Write-Host 'Tailscale'
if (-not (Test-Path $tailscale)) {
    Install-WithWinget 'Tailscale.Tailscale' 'Tailscale' 'https://tailscale.com/download/windows'
    if (-not (Test-Path $tailscale)) { Write-Host '  Tailscale still not found. Run Setup again.'; exit 1 }
}
function Get-TailscaleState {
    $ErrorActionPreference = 'Continue'
    try { return ((& $tailscale status --json 2>$null) | Out-String | ConvertFrom-Json).BackendState } catch { return '' }
}
$state = Get-TailscaleState
if ($state -ne 'Running') {
    Write-Host '  Sign in to Tailscale in the browser window that opens, with the same account as the Forge.'
    $ipn = 'C:\Program Files\Tailscale\tailscale-ipn.exe'
    if (Test-Path $ipn) { Start-Process $ipn }
    & $tailscale login
    $state = Get-TailscaleState
}
Write-Host "  $state"

Write-Host ''
& $python -I (Join-Path $here 'setup_gamepc.py') @Rest
exit $LASTEXITCODE
