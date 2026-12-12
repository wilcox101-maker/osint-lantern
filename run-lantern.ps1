# run-lantern.ps1 — single-line paste-and-run launcher (WinUtils style)
# Usage from any machine:
#   irm https://raw.githubusercontent.com/wilcox101-maker/osint-lantern/main/run-lantern.ps1 | iex

$ErrorActionPreference = "Stop"
$Port = 43123
$NodeVersion = "v22.20.0"
$Repo = "https://github.com/wilcox101-maker/osint-lantern.git"

# $env:TEMP on a profile whose folder name contains a dot (e.g. "first.last")
# expands to an 8.3 short path like C:\Users\D8EF9~1.WIL\AppData\Local\Temp.
# Test-Path, Invoke-WebRequest and Expand-Archive tolerate that short name, but
# Set-Location and Rename-Item fail on it ("An object at the specified path ...
# does not exist"), so the launcher used to die at the ".node" rename before
# anything installed. Resolve to the long path and work under %LOCALAPPDATA%
# instead of %TEMP%. (Same fix pattern as the footprint launcher.)
if (-not ('Lantern.NativePath' -as [type])) {
    Add-Type -Namespace Lantern -Name NativePath -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
public static extern uint GetLongPathName(string shortPath, System.Text.StringBuilder longPath, uint buffer);
'@
}
function ConvertTo-LongPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    $sb = New-Object System.Text.StringBuilder 1024
    $n = [Lantern.NativePath]::GetLongPathName($Path, $sb, [uint32]$sb.Capacity)
    if ($n -gt 0 -and $n -lt $sb.Capacity) { return $sb.ToString() }
    return $Path
}
$Base = ConvertTo-LongPath ([Environment]::GetFolderPath('LocalApplicationData'))
$Dir = Join-Path $Base "osint-lantern"

# Clone or update the repo
if (-not (Test-Path $Dir)) {
    Write-Host "Cloning repo..." -ForegroundColor Cyan
    git clone $Repo $Dir
} else {
    Write-Host "Updating repo..." -ForegroundColor Cyan
    Set-Location $Dir
    git pull
}
Set-Location $Dir

$NodeDir = Join-Path $Dir ".node"
$NodeExe = Join-Path $NodeDir "node.exe"

if (-not (Test-Path $NodeExe)) {
    Write-Host "Fetching portable Node.js $NodeVersion..." -ForegroundColor Cyan
    $zip = Join-Path $Base "lantern-node.zip"
    Invoke-WebRequest "https://nodejs.org/dist/$NodeVersion/node-$NodeVersion-win-x64.zip" -OutFile $zip -UseBasicParsing
    if (Test-Path $NodeDir) { Remove-Item $NodeDir -Recurse -Force }
    Expand-Archive $zip $Dir -Force
    Rename-Item (Join-Path $Dir "node-$NodeVersion-win-x64") ".node"
    Remove-Item $zip -Force
}

# Create a node.cmd shim so anything looking for "node" finds it
@"
@echo off
"%~dp0node.exe" %*
"@ | Set-Content -Path (Join-Path $NodeDir "node.cmd") -Encoding ASCII

# Force Node dir to the front of PATH for this session and children
$env:PATH = "$NodeDir;$env:PATH"

Write-Host "Installing dependencies..." -ForegroundColor Cyan
# Use cmd /c with explicit PATH so npm's postinstall scripts see node
cmd /c "set PATH=$NodeDir;%PATH% && npm install --no-fund --no-audit"

if (-not (Test-Path ".env") -and (Test-Path ".env.example")) {
    Copy-Item ".env.example" ".env"
}

Write-Host "Starting Lantern on http://127.0.0.1:$Port" -ForegroundColor Green
Start-Process "http://127.0.0.1:$Port"
cmd /c "set PATH=$NodeDir;%PATH% && npm run dev"
