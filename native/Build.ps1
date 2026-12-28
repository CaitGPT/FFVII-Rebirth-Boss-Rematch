# Builds the mod (build\native\BossRematch.mod.dll) and runs its offline tests. -ModBase: the FFVII-Rebirth-Mod-Base folder.
# -Game: game EXEs to run the code search on; nothing of the game is started. -Python: one with `lupa`. -Starter: the mod base's built
# starter. -Packs, -Saves: checkpoint packs and real saves (only read), to compare the rematch's save with 1.0.5's.
param([string]$ModBase = "$env:USERPROFILE\Documents\FFVII-Rebirth-Mod-Base", [string]$VcVars = '', [string]$Python = 'python', [string[]]$Game = @(),
      [string]$Starter = "$ModBase\build\starter", [string]$Packs = '', [string[]]$Saves = @())
$ErrorActionPreference = 'Stop'
(Get-Process -Id $PID).PriorityClass = 'BelowNormal'
if (-not $VcVars) {
    $local = Join-Path $ModBase 'build-config.local.json'
    if (Test-Path $local) { $VcVars = (Get-Content $local -Raw | ConvertFrom-Json).vcvars }
    else { $VcVars = Join-Path (& "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -property installationPath) 'VC\Auxiliary\Build\vcvars64.bat' }
}
$out = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\native'
New-Item -ItemType Directory -Force $out | Out-Null
$bat = Join-Path $out 'build.bat'
Set-Content -LiteralPath $bat -Encoding ascii -Value @"
@echo off
call "$VcVars" >nul 2>nul
cmake -S "$PSScriptRoot" -B "$out" -G Ninja -DCMAKE_BUILD_TYPE=Release "-DMOD_BASE=$($ModBase -replace '\\','/')" >"$out\configure.log" || (type "$out\configure.log" & exit /b 1)
cmake --build "$out" || exit /b 1
"@
& cmd.exe /c $bat
if ($LASTEXITCODE -ne 0) { throw 'build failed' }
$failed = 0
& $Python (Join-Path $PSScriptRoot 'tests\ticket_test.py') "$out\ticket_tool.exe"; $failed += $LASTEXITCODE
& $Python (Join-Path $PSScriptRoot 'tests\files_test.py') "$out\ticket_tool.exe" $(if ($Packs) { $Packs; $Saves }); $failed += $LASTEXITCODE
& $Python (Join-Path $PSScriptRoot '..\tests\machine\run_tests.py'); $failed += $LASTEXITCODE
$made = Join-Path ([IO.Path]::GetTempPath()) "br-script-test-$PID"; New-Item -ItemType Directory $made | Out-Null
& "$out\script_test.exe" "$made\"; $failed += $LASTEXITCODE
Remove-Item -LiteralPath $made -Recurse -Force
if (Test-Path "$Starter\ff7rebirth_.exe") { & $Python (Join-Path $PSScriptRoot 'tests\start_test.py') "$out\BossRematch.mod.dll" "$out\ticket_tool.exe" $Starter; $failed += $LASTEXITCODE }
else { Write-Warning "start test skipped: $Starter isn't built" }
foreach ($g in $Game) { & "$out\sites_test.exe" $g; $failed += $LASTEXITCODE }
if ($failed) { throw "$failed failed" }
