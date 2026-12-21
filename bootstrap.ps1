# Installs my usual apps on a fresh Windows machine. Skips anything already installed.
# Run directly from GitHub:
#   irm https://raw.githubusercontent.com/pradishb/bootstrap/master/bootstrap.ps1 | iex
# or locally:
#   powershell -ExecutionPolicy Bypass -File .\bootstrap.ps1
# Uses `return` rather than `exit` so an `irm | iex` run doesn't close the caller's shell.

$scriptUrl = 'https://raw.githubusercontent.com/pradishb/bootstrap/master/bootstrap.ps1'

# --- Relaunch elevated (UAC prompt) if not already admin ---
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Requesting administrator rights...' -ForegroundColor Yellow
    # $PSCommandPath is empty when run via `irm | iex`, so re-download in the elevated shell instead
    if ($PSCommandPath) { $launch = "-File `"$PSCommandPath`"" }
    else { $launch = "-Command `"irm $scriptUrl | iex`"" }
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass $launch" -ErrorAction Stop
    } catch {
        Write-Host 'Administrator rights were declined. Exiting.' -ForegroundColor Red
    }
    return
}

$ErrorActionPreference = 'Continue'

$apps = [ordered]@{
    'Brave'                 = 'Brave.Brave'
    'Cloudflare One Client' = 'Cloudflare.Warp'
    'Discord'               = 'Discord.Discord'
    'Google Drive'          = 'Google.GoogleDrive'
    'VS Code'               ='Microsoft.VisualStudioCode'
    'uv'                    = 'astral-sh.uv'
    'qBittorrent'           = 'qBittorrent.qBittorrent'
    'AnyDesk'               = 'AnyDesk.AnyDesk'
    'VLC'                   = 'VideoLAN.VLC'
    'Git'                   = 'Git.Git'
    'Clink'                 = 'chrisant996.Clink'
    'GitHub CLI'            = 'GitHub.cli'
    'Claude Code'           = 'Anthropic.ClaudeCode'
    'Node.js LTS'           = 'OpenJS.NodeJS.LTS'   # needed for wrangler
    'AutoHotkey'            = 'AutoHotkey.AutoHotkey'
    'ShareX'                = 'ShareX.ShareX'
    'Task'                  = 'Task.Task'           # taskfile.dev
    'Tailscale'             = 'Tailscale.Tailscale'
    'Syncthing'             = 'Syncthing.Syncthing'
    '7-Zip'                 = '7zip.7zip'
    'Viber'                 = 'Rakuten.Viber'
    'LibreOffice'           = 'TheDocumentFoundation.LibreOffice'
    'PostgreSQL 18'         = 'PostgreSQL.PostgreSQL.18'
    'Bitwarden CLI'         = 'Bitwarden.CLI'
}

$installed = @(); $skipped = @(); $failed = @()

# --- Make sure winget is available (on a brand-new install it may not be registered yet) ---
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host 'winget not found, registering App Installer...' -ForegroundColor Yellow
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
    } catch {}
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Host 'winget is still unavailable. Update "App Installer" from the Microsoft Store and re-run.' -ForegroundColor Red
        return
    }
}

winget source update | Out-Null

# --- winget apps ---
foreach ($name in $apps.Keys) {
    $id = $apps[$name]
    winget list --id $id -e --accept-source-agreements | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "[skip]    $name already installed" -ForegroundColor DarkGray
        $skipped += $name
        continue
    }

    Write-Host "[install] $name ($id)..." -ForegroundColor Cyan
    winget install --id $id -e --silent --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -eq 0) { $installed += $name } else { $failed += "$name (exit $LASTEXITCODE)" }
}

# Pick up PATH changes from the installs above (e.g. node/npm) without reopening the shell
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')

# --- Syncthing: run at login (Startup folder shortcut, no console window / browser) ---
# winget installs Syncthing as a portable zip into a versioned folder, so the exe path changes
# on upgrade. The shortcut is rebuilt whenever it doesn't point at the current exe.
$startupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Syncthing.lnk'
$syncthing = (Get-Command syncthing -ErrorAction SilentlyContinue).Source
if (-not $syncthing) {
    $failed += 'Syncthing startup (syncthing.exe not found - install failed?)'
} else {
    $shell = New-Object -ComObject WScript.Shell
    if ((Test-Path $startupLnk) -and $shell.CreateShortcut($startupLnk).TargetPath -eq $syncthing) {
        Write-Host '[skip]    Syncthing startup shortcut already set up' -ForegroundColor DarkGray
        $skipped += 'Syncthing startup'
    } else {
        Write-Host '[install] Syncthing startup shortcut...' -ForegroundColor Cyan
        try {
            $lnk = $shell.CreateShortcut($startupLnk)
            $lnk.TargetPath = $syncthing
            $lnk.Arguments = '--no-console --no-browser'
            $lnk.WorkingDirectory = Split-Path $syncthing
            $lnk.Save()
            # Start it now too, so there's no need to log out and back in. Opened via explorer
            # so it runs un-elevated, like it will at login, rather than inheriting admin rights.
            if (-not (Get-Process syncthing -ErrorAction SilentlyContinue)) {
                Start-Process explorer.exe -ArgumentList "`"$startupLnk`""
            }
            $installed += 'Syncthing startup'
        } catch {
            $failed += "Syncthing startup ($($_.Exception.Message))"
        }
    }
}

# --- Wrangler (Cloudflare CLI; npm package, not in winget) ---
if (Get-Command wrangler -ErrorAction SilentlyContinue) {
    Write-Host '[skip]    Wrangler already installed' -ForegroundColor DarkGray
    $skipped += 'Wrangler'
} elseif (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    $failed += 'Wrangler (npm not found - Node.js install failed?)'
} else {
    Write-Host '[install] Wrangler (npm)...' -ForegroundColor Cyan
    npm install -g wrangler
    if ($LASTEXITCODE -eq 0) { $installed += 'Wrangler' } else { $failed += "Wrangler (npm exit $LASTEXITCODE)" }
}

# --- mbl-xls-to-csv (PyPI package, installed as a uv tool into ~/.local/bin) ---
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    $failed += 'mbl-xls-to-csv (uv not found - uv install failed?)'
} elseif ((uv tool list) -match '^mbl-xls-to-csv ') {
    Write-Host '[skip]    mbl-xls-to-csv already installed' -ForegroundColor DarkGray
    $skipped += 'mbl-xls-to-csv'
} else {
    Write-Host '[install] mbl-xls-to-csv (uv tool)...' -ForegroundColor Cyan
    uv tool install mbl-xls-to-csv
    if ($LASTEXITCODE -eq 0) { $installed += 'mbl-xls-to-csv' } else { $failed += "mbl-xls-to-csv (uv exit $LASTEXITCODE)" }
}

# --- RustDesk (not in winget; install latest MSI from GitHub) ---
$rustdeskPresent = Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
                                    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
                   Where-Object { $_.DisplayName -like 'RustDesk*' }
if ($rustdeskPresent -or (Test-Path "$env:ProgramFiles\RustDesk\rustdesk.exe")) {
    Write-Host '[skip]    RustDesk already installed' -ForegroundColor DarkGray
    $skipped += 'RustDesk'
} else {
    Write-Host '[install] RustDesk (GitHub release)...' -ForegroundColor Cyan
    try {
        $release = Invoke-RestMethod 'https://api.github.com/repos/rustdesk/rustdesk/releases/latest'
        $asset = $release.assets | Where-Object { $_.name -match '^rustdesk-.*-x86_64\.msi$' } | Select-Object -First 1
        $msi = Join-Path $env:TEMP $asset.name
        Invoke-WebRequest $asset.browser_download_url -OutFile $msi -UseBasicParsing
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
        if ($p.ExitCode -in 0, 3010) { $installed += 'RustDesk' } else { $failed += "RustDesk (msiexec $($p.ExitCode))" }
        Remove-Item $msi -ErrorAction SilentlyContinue
    } catch {
        $failed += "RustDesk ($($_.Exception.Message))"
    }
}

# --- Redis (tporadowski/redis, not in winget; MSI installs it as the "Redis" auto-start service) ---
# No firewall rule: it's only used locally. The install folder goes on PATH for redis-cli.
if (Get-Service Redis -ErrorAction SilentlyContinue) {
    Write-Host '[skip]    Redis already installed' -ForegroundColor DarkGray
    $skipped += 'Redis'
} else {
    Write-Host '[install] Redis (GitHub release)...' -ForegroundColor Cyan
    try {
        $release = Invoke-RestMethod 'https://api.github.com/repos/tporadowski/redis/releases/latest'
        $asset = $release.assets | Where-Object { $_.name -match '^Redis-x64-.*\.msi$' } | Select-Object -First 1
        $msi = Join-Path $env:TEMP $asset.name
        Invoke-WebRequest $asset.browser_download_url -OutFile $msi -UseBasicParsing
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart ADD_INSTALLFOLDER_TO_PATH=1 ADD_FIREWALL_RULE=0" -Wait -PassThru
        if ($p.ExitCode -in 0, 3010) { $installed += 'Redis' } else { $failed += "Redis (msiexec $($p.ExitCode))" }
        Remove-Item $msi -ErrorAction SilentlyContinue
    } catch {
        $failed += "Redis ($($_.Exception.Message))"
    }
}

# --- Salt CLI wrappers -> ~/.local/bin (run salt on the remote master over ssh) ---
# Downloaded with CRLF endings: cmd's goto/labels can misbehave on LF-only batch files.
$localBin = Join-Path $env:USERPROFILE '.local\bin'
$saltFiles = 'remotesalt.cmd', 'salt.cmd', 'salt-call.cmd', 'salt-key.cmd', 'salt-run.cmd'
if (-not ($saltFiles | Where-Object { -not (Test-Path (Join-Path $localBin $_)) })) {
    Write-Host '[skip]    Salt scripts already in ~/.local/bin' -ForegroundColor DarkGray
    $skipped += 'Salt scripts'
} else {
    Write-Host '[install] Salt scripts -> ~/.local/bin...' -ForegroundColor Cyan
    try {
        New-Item -ItemType Directory -Force -Path $localBin | Out-Null
        foreach ($f in $saltFiles) {
            $text = (Invoke-WebRequest "https://raw.githubusercontent.com/pradishb/bootstrap/master/bin/$f" -UseBasicParsing).Content
            [IO.File]::WriteAllText((Join-Path $localBin $f), ($text -replace '\r?\n', "`r`n"))
        }
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        if (($userPath -split ';') -notcontains $localBin) {
            [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$localBin").TrimStart(';'), 'User')
        }
        $installed += 'Salt scripts'
    } catch {
        $failed += "Salt scripts ($($_.Exception.Message))"
    }
}

# --- Supabase CLI (not in winget; latest Windows zip from GitHub -> ~/.local/bin) ---
$localBin = Join-Path $env:USERPROFILE '.local\bin'
if (Get-Command supabase -ErrorAction SilentlyContinue) {
    Write-Host '[skip]    Supabase CLI already installed' -ForegroundColor DarkGray
    $skipped += 'Supabase CLI'
} else {
    Write-Host '[install] Supabase CLI (GitHub release)...' -ForegroundColor Cyan
    try {
        $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'amd64' }
        $release = Invoke-RestMethod 'https://api.github.com/repos/supabase/cli/releases/latest'
        $asset = $release.assets | Where-Object { $_.name -match "^supabase_[\d.]+_windows_$arch\.zip$" } | Select-Object -First 1
        $zip = Join-Path $env:TEMP $asset.name
        $tmp = Join-Path $env:TEMP 'supabase-cli'
        Invoke-WebRequest $asset.browser_download_url -OutFile $zip -UseBasicParsing
        Expand-Archive $zip -DestinationPath $tmp -Force
        New-Item -ItemType Directory -Force -Path $localBin | Out-Null
        Copy-Item (Join-Path $tmp 'supabase.exe') $localBin -Force
        Remove-Item $zip, $tmp -Recurse -ErrorAction SilentlyContinue
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        if (($userPath -split ';') -notcontains $localBin) {
            [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$localBin").TrimStart(';'), 'User')
        }
        $installed += 'Supabase CLI'
    } catch {
        $failed += "Supabase CLI ($($_.Exception.Message))"
    }
}

# --- Claude Code: chime when Claude finishes a response (Stop hook) ---
# A loud-but-soft two-note chime, for weak speakers. The .wav lives in this repo;
# the hook is merged into ~/.claude/settings.json, keeping everything else there.
$claudeDir = Join-Path $env:USERPROFILE '.claude'
$wav = Join-Path $claudeDir 'sounds\done.wav'
$settingsPath = Join-Path $claudeDir 'settings.json'
try {
    if (-not (Test-Path $wav)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $wav) | Out-Null
        Invoke-WebRequest 'https://raw.githubusercontent.com/pradishb/bootstrap/master/sounds/done.wav' -OutFile $wav -UseBasicParsing
    }
    $settings = if (Test-Path $settingsPath) { Get-Content $settingsPath -Raw | ConvertFrom-Json } else { $null }
    if (-not $settings) { $settings = [pscustomobject]@{} }
    if ((Get-Content $settingsPath -Raw -ErrorAction SilentlyContinue) -match 'done\.wav') {
        Write-Host '[skip]    Claude Code chime already set up' -ForegroundColor DarkGray
        $skipped += 'Claude Code chime'
    } else {
        Write-Host '[install] Claude Code chime (Stop hook)...' -ForegroundColor Cyan
        $hook = [pscustomobject]@{
            hooks = @([pscustomobject]@{
                type    = 'command'
                command = 'powershell.exe'
                args    = @('-NoProfile', '-Command', "(New-Object Media.SoundPlayer '$wav').PlaySync()")
                async   = $true
            })
        }
        if (-not $settings.hooks) { $settings | Add-Member -NotePropertyName hooks -NotePropertyValue ([pscustomobject]@{}) }
        $stop = @($settings.hooks.Stop | Where-Object { $_ }) + $hook
        $settings.hooks | Add-Member -NotePropertyName Stop -NotePropertyValue $stop -Force
        New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
        # No BOM: Windows PowerShell's UTF8 encoding writes one, and a JSON parser may reject it.
        [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 20))
        $installed += 'Claude Code chime'
    }
} catch {
    $failed += "Claude Code chime ($($_.Exception.Message))"
}

# --- Summary ---
Write-Host "`n===== Summary =====" -ForegroundColor White
Write-Host "Installed: $($installed -join ', ')" -ForegroundColor Green
Write-Host "Skipped:   $($skipped -join ', ')" -ForegroundColor DarkGray
if ($failed) { Write-Host "Failed:    $($failed -join ', ')" -ForegroundColor Red }

Read-Host "`nPress Enter to close"
