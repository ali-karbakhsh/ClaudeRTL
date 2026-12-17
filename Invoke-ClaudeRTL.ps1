#requires -Version 5.1
<#
.SYNOPSIS
    Persian RTL & Typography Tool for Claude Desktop on Windows (Zero External Dependencies, 100% Reversible).
.DESCRIPTION
    Run without parameters to launch the WPF Dark-Theme GUI Manager.
    CLI Modes: -Apply, -Restore, -Status, -DryRun
    Supports both MSIX (WindowsApps) and Standard Squirrel EXE (%LOCALAPPDATA%\AnthropicClaude).
    Never modifies Claude Desktop user chats, profile data, or app settings.
#>
[CmdletBinding(DefaultParameterSetName = 'Gui')]
param(
    [Parameter(ParameterSetName = 'Gui')]
    [switch]$Gui,

    [Parameter(ParameterSetName = 'Apply', Mandatory = $true)]
    [switch]$Apply,

    [Parameter(ParameterSetName = 'Restore', Mandatory = $true)]
    [switch]$Restore,

    [Parameter(ParameterSetName = 'Status', Mandatory = $true)]
    [switch]$Status,

    [Parameter(ParameterSetName = 'DryRun', Mandatory = $true)]
    [switch]$DryRun,

    [int]$InstallIndex = 0,
    [ValidateSet('', 'vazirmatn', 'iranyekan', 'custom')]
    [string]$FontPreset = '',
    [ValidateSet('', 'jetbrains', 'cascadia', 'default', 'custom')]
    [string]$CodeFontPreset = '',
    [switch]$SyncCoworkService,
    [switch]$SkipCoworkSync,
    [switch]$ApplyQuickEntry,
    [string]$LogPath = '',
    [switch]$NoElevate,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$ScriptRoot  = $PSScriptRoot
$LibDir      = Join-Path $ScriptRoot 'lib'
$PayloadDir  = Join-Path $LibDir 'payload'
$BackupsRoot = Join-Path $ScriptRoot 'backups'
$WorkRoot    = Join-Path $ScriptRoot 'work'
$LogsDir     = Join-Path $ScriptRoot 'logs'

$Mode = $PSCmdlet.ParameterSetName
$IsGuiMode = ($Mode -eq 'Gui' -and -not $Apply -and -not $Restore -and -not $Status -and -not $DryRun)

if ($IsGuiMode -and [System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    $null = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-Gui') -PassThru
    exit 0
}

try {
    . (Join-Path $LibDir 'ClaudeRTL.Common.ps1')
    . (Join-Path $LibDir 'ClaudeRTL.Backup.ps1')
    . (Join-Path $LibDir 'ClaudeRTL.Signing.ps1')

    Initialize-AsarEngine -LibDir $LibDir

    if ($IsGuiMode) {
        . (Join-Path $LibDir 'ClaudeRTL.Gui.ps1')
        Show-ClaudeRtlGui -ScriptRoot $ScriptRoot -MainScriptPath $PSCommandPath
        exit 0
    }
} catch {
    if ($IsGuiMode) {
        $alreadyReported = $false
        try {
            if ($_.Exception -and $_.Exception.Data -and $_.Exception.Data.Contains('GuiErrorReported')) {
                $alreadyReported = [bool]$_.Exception.Data['GuiErrorReported']
            }
        } catch {}

        if (-not $alreadyReported -and [Environment]::UserInteractive) {
            $errTime = (Get-Date).ToString('yyyyMMdd-HHmmss')
            $errFile = Join-Path $LogsDir "claude-rtl-gui-error-$errTime.log"
            $errText = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] GUI Startup Error: $($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n$($_.Exception.ToString())"
            try {
                if (-not (Test-Path -LiteralPath $LogsDir)) {
                    New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null
                }
                [System.IO.File]::WriteAllText($errFile, $errText, [System.Text.UTF8Encoding]::new($true))
            } catch {}
            try {
                Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
                [System.Windows.MessageBox]::Show(
                    "خطا در راه‌اندازی رابط کاربری:`n`n$($_.Exception.Message)`n`nفایل لاگ:`n$errFile",
                    'Claude RTL Manager - خطا',
                    [System.Windows.MessageBoxButton]::OK,
                    [System.Windows.MessageBoxImage]::Error
                ) | Out-Null
            } catch {}
        }
        if (-not [Environment]::UserInteractive) {
            throw
        }
        exit 1
    }
    throw
}

if (-not (Test-Path -LiteralPath $LogsDir)) {
    New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null
}
$LogFile = if ($LogPath) { $LogPath } else { Join-Path $LogsDir ("claude-rtl-$Mode-$((Get-Date).ToString('yyyyMMdd-HHmmss')).log") }

function Select-TargetInstallation {
    param([int]$Index)
    $installs = @(Get-ClaudeInstallations)
    if ($installs.Count -eq 0) {
        throw 'Claude Desktop installation was not found (checked MSIX WindowsApps and %LOCALAPPDATA%\AnthropicClaude).'
    }
    if ($Index -lt 0 -or $Index -ge $installs.Count) {
        throw "Invalid -InstallIndex $Index (detected $($installs.Count) installation(s))."
    }
    return @{
        Selected = $installs[$Index]
        All      = $installs
    }
}

function Get-EffectiveRuntimeOptions {
    $cfg = Get-RtlSettings -ScriptRoot $ScriptRoot
    if ($FontPreset) {
        $cfg.fontPreset = $FontPreset.ToLowerInvariant()
    }
    if ($CodeFontPreset) {
        $cfg.codeFontPreset = $CodeFontPreset.ToLowerInvariant()
    }
    $syncCw = [bool]$cfg.syncCoworkService
    if ($SyncCoworkService) { $syncCw = $true }
    if ($SkipCoworkSync) { $syncCw = $false }
    $quick = [bool]$cfg.applyQuickEntry
    if ($ApplyQuickEntry) { $quick = $true }
    $fontPayload = Resolve-EffectiveFontPayload -PayloadDir $PayloadDir -Settings $cfg
    $codePayload = Resolve-EffectiveCodeFontPayload -PayloadDir $PayloadDir -Settings $cfg

    $injectedCfg = ([ordered]@{
        fontPreset       = $fontPayload.FontPreset
        fontName         = $fontPayload.FontName
        isCustomFont     = $fontPayload.IsCustomFont
        fontScale        = [int]$cfg.fontScale
        fontWeight       = [int]$cfg.fontWeight
        lineHeight       = [double]$cfg.lineHeight
        codeFontPreset   = $codePayload.CodeFontPreset
        codeFontName     = $codePayload.CodeFontName
        codeFontCssStack = $codePayload.CodeFontCssStack
        isCustomCodeFont = $codePayload.IsCustomCodeFont
        codeLigatures    = [bool]$cfg.codeLigatures
        codeFontScale    = [int]$cfg.codeFontScale
        enableRtl        = [bool]$cfg.enableRtl
        applyQuickEntry  = $quick
    }) | ConvertTo-Json -Compress

    return [PSCustomObject]@{
        Settings          = $cfg
        SyncCoworkService = $syncCw
        ApplyQuickEntry   = $quick
        FontPayload       = $fontPayload
        CodeFontPayload   = $codePayload
        InjectedJson      = $injectedCfg
    }
}

function Request-ElevatedRelaunchIfNeeded {
    param(
        [string]$CurrentMode,
        [bool]$NeedsAdmin
    )
    if (-not $NeedsAdmin -or (Test-IsAdministrator)) { return $false }
    if ($NoElevate) {
        throw "Administrator privileges are required for -$CurrentMode. Re-run from an elevated PowerShell prompt."
    }
    Write-Log -Message "Requesting Administrator (UAC) elevation for -$CurrentMode..." -Level 'WARN' -LogFile $LogFile
    $argList = @(
        '-NoProfile',
        '-ExecutionPolicy', 'Bypass',
        '-NoExit',
        '-File', "`"$PSCommandPath`"",
        "-$CurrentMode",
        '-InstallIndex', $InstallIndex
    )
    if ($FontPreset) { $argList += @('-FontPreset', $FontPreset) }
    if ($CodeFontPreset) { $argList += @('-CodeFontPreset', $CodeFontPreset) }
    if ($Force) { $argList += '-Force' }
    if ($SyncCoworkService) { $argList += '-SyncCoworkService' }
    if ($SkipCoworkSync) { $argList += '-SkipCoworkSync' }
    if ($ApplyQuickEntry) { $argList += '-ApplyQuickEntry' }
    if ($LogPath) { $argList += @('-LogPath', "`"$LogPath`"") }

    $proc = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argList -PassThru
    Write-Log -Message "Launched elevated PowerShell process (PID $($proc.Id))." -Level 'INFO' -LogFile $LogFile
    return $true
}

function Invoke-StatusCommand {
    Write-Log -Message '=== Claude Desktop RTL Status (Read-Only) ===' -Level 'INFO'
    $tools = Get-ToolsAvailability
    $sel = Select-TargetInstallation -Index $InstallIndex
    $pkg = $sel.Selected

    Write-Host "PowerShell       : $($tools.PsVersion)"
    Write-Host "ASAR Engine      : Built-in C# (.NET 4.8, Zero Node.js dependency)"
    Write-Host "Is Admin         : $(Test-IsAdministrator)"
    Write-Host "Detected Installs: $($sel.All.Count)"
    Write-Host "Selected Install : [$InstallIndex] $($pkg.DisplayLabel)"
    Write-Host "Version          : $($pkg.Version) (Electron $($pkg.ElectronVersion))"
    Write-Host "InstallLocation  : $($pkg.InstallLocation)"
    Write-Host "SignatureKind    : $($pkg.SignatureKind) (Status: $($pkg.PackageStatus))"

    $hasLiveAsar = Test-Path -LiteralPath $pkg.AppAsarPath -PathType Leaf
    $hasLiveExe  = Test-Path -LiteralPath $pkg.ClaudeExePath -PathType Leaf
    $liveAsarLen = if ($hasLiveAsar) { (Get-Item -LiteralPath $pkg.AppAsarPath).Length } else { -1 }
    $liveExeLen  = if ($hasLiveExe) { (Get-Item -LiteralPath $pkg.ClaudeExePath).Length } else { -1 }
    $liveAsarSha = if ($hasLiveAsar) { Get-FileSha256Hex -Path $pkg.AppAsarPath } else { 'MISSING' }
    $liveExeSha  = if ($hasLiveExe) { Get-FileSha256Hex -Path $pkg.ClaudeExePath } else { 'MISSING' }
    $liveAsarOwner = if ($hasLiveAsar) { (Get-Acl -LiteralPath $pkg.AppAsarPath).Owner } else { 'N/A' }
    $liveExeOwner  = if ($hasLiveExe) { (Get-Acl -LiteralPath $pkg.ClaudeExePath).Owner } else { 'N/A' }

    Write-Host "app.asar SHA-256 : $liveAsarSha ($liveAsarLen bytes, Owner: $liveAsarOwner)"
    Write-Host "claude.exe SHA256: $liveExeSha ($liveExeLen bytes, Owner: $liveExeOwner)"

    $ps = Test-IsAlreadyPatched -AppAsarPath $pkg.AppAsarPath -ClaudeExePath $pkg.ClaudeExePath -CoworkSvcExePath $pkg.CoworkSvcExePath
    $bakDir = Get-LatestBackupForPackage -BackupsRoot $BackupsRoot -BackupKey $pkg.BackupKey
    $bak = if ($bakDir) { Test-BackupIntegrity -BackupDir $bakDir } else { $null }

    if (-not $ps.InspectOk) {
        Write-Log -Message "Live app.asar inspection failed ($($ps.InspectError)). Use -Restore if a valid backup exists." -Level 'WARN'
        $patchLabel = 'CORRUPT / EMPTY (ASAR unreadable)'
        Write-Host "Patch State      : $patchLabel (SelfSigned=$($ps.IsSelfSigned), BackupReady=$([bool]($bak -and $bak.Valid)))"
    } else {
        $patchLabel = if ($ps.IsPatched) { 'PATCHED' } elseif ($bak -and $bak.Valid -and $bak.Manifest.files.'app.asar'.sha256 -ne $liveAsarSha) { 'UPDATE DETECTED (Unpatched new version)' } else { 'ORIGINAL (Unpatched)' }
        Write-Host "Patch State      : $patchLabel (AsarMarker=$($ps.HasAsarMarker), SelfSigned=$($ps.IsSelfSigned), QuickWin=$($ps.Inspection.QuickWindowAlreadyPatched))"
    }
    Write-Host "claude.exe Sig   : $($ps.SignatureStatus) | $($ps.SignerSubject)"
    Write-Host "ASAR Integrity   : MatchesHeader=$($ps.Inspection.IntegrityMatchesHeader) | EmbeddedValidation=$($ps.Inspection.EmbeddedAsarValidationEnabled)"
    if ($ps.InspectOk -and $ps.HasAsarMarker -and $ps.Inspection.EmbeddedConfigJson) {
        Write-Host "Active Config    : $($ps.Inspection.EmbeddedConfigJson)"
    }

    $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation
    Write-Host "Running claude   : $(@($procStat.ClaudeProcesses).Count) process(es)"
    Write-Host "CoworkVMService  : $($procStat.CoworkServiceStatus) | cowork-svc.exe Sig=$($ps.CoworkSignatureStatus) (SelfSigned=$($ps.CoworkSelfSigned))"

    $certs = @(Get-LocalSigningCertificateStatus)
    Write-Host "Temp SigningCert : $(if ($certs.Count -gt 0) { $certs -join '; ' } else { 'None' })"

    if ($bakDir) {
        Write-Host "Backup Directory : $bakDir"
        Write-Host "Backup Integrity : $(if ($bak.Valid) { "VALID (HasCoworkBackup=$($bak.HasCoworkBackup))" } else { "INVALID - $($bak.Reason)" })"
        if ($bak.Valid) {
            $matchesOrig = ($liveAsarSha -eq $bak.Manifest.files.'app.asar'.sha256 -and $liveExeSha -eq $bak.Manifest.files.'claude.exe'.sha256)
            Write-Host "Live == Backup   : $matchesOrig"
        }
    } else {
        Write-Host "Backup Directory : None yet for $($pkg.BackupKey)"
    }
}

function Invoke-DryRunCommand {
    Write-Log -Message '=== Claude Desktop RTL Dry-Run Simulation (Read-Only, Zero Changes) ===' -Level 'DRYRUN' -LogFile $LogFile

    $tools = Get-ToolsAvailability
    if (-not $tools.AsarEngineReady) { throw 'Built-in C# AsarEngine failed to load.' }
    Write-Log -Message "Tool check passed: Pure C# AsarEngine (.NET 4.8), PS $($tools.PsVersion), zero Node.js required." -Level 'OK' -LogFile $LogFile

    $sel = Select-TargetInstallation -Index $InstallIndex
    $pkg = $sel.Selected
    $opts = Get-EffectiveRuntimeOptions

    Assert-PathIsNotProtectedUserData -TargetPath $pkg.AppAsarPath
    Assert-PathIsNotProtectedUserData -TargetPath $pkg.ClaudeExePath
    Assert-PathIsNotProtectedUserData -TargetPath $pkg.InstallLocation
    if ($pkg.CoworkSvcExists) {
        Assert-PathIsNotProtectedUserData -TargetPath $pkg.CoworkSvcExePath
    }
    Write-Log -Message 'Safety guard verified: Claude user chats, profile data, and settings directories remain strictly untouched.' -Level 'OK' -LogFile $LogFile
    if ($opts.FontPayload.FallbackNotice) {
        Write-Log -Message $opts.FontPayload.FallbackNotice -Level 'WARN' -LogFile $LogFile
    }

    $ps = Test-IsAlreadyPatched -AppAsarPath $pkg.AppAsarPath -ClaudeExePath $pkg.ClaudeExePath -CoworkSvcExePath $pkg.CoworkSvcExePath
    $liveAsarSha = if (Test-Path -LiteralPath $pkg.AppAsarPath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.AppAsarPath } else { '' }
    $liveExeSha  = if (Test-Path -LiteralPath $pkg.ClaudeExePath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.ClaudeExePath } else { '' }
    $bakDir = Resolve-BackupDirectoryForInstall -BackupsRoot $BackupsRoot -PkgInfo $pkg -LiveAsarSha256 $liveAsarSha -LiveExeSha256 $liveExeSha -IsCurrentlyPatched $ps.IsPatched -IsCorruptOrEmpty $ps.IsCorruptOrEmpty
    $bakCheck = Test-BackupIntegrity -BackupDir $bakDir

    $effectiveInsp = $ps.Inspection
    if (-not $ps.InspectOk) {
        Write-Log -Message "Target [$InstallIndex/$($sel.All.Count)]: $($pkg.DisplayLabel) | Live app.asar unreadable ($($ps.InspectError))" -Level 'WARN' -LogFile $LogFile
        if ($bakCheck.Valid) {
            Write-Log -Message "Inspecting verified backup .orig files instead for dry-run validation..." -Level 'INFO' -LogFile $LogFile
            $origInsp = [ClaudeRtl.AsarEngine]::Inspect($bakCheck.AsarOrigPath, $bakCheck.ExeOrigPath)
            if ($origInsp.Ok) { $effectiveInsp = $origInsp }
        }
    } else {
        Write-Log -Message "Target [$InstallIndex/$($sel.All.Count)]: $($pkg.DisplayLabel) | Electron $($pkg.ElectronVersion) | Patched=$($ps.IsPatched)" -Level 'INFO' -LogFile $LogFile
    }

    $aclPaths = @($pkg.AppDir, $pkg.ResourcesDir, $pkg.ClaudeExePath, $pkg.AppAsarPath)
    if ($pkg.CoworkSvcExists -and $opts.SyncCoworkService) { $aclPaths += $pkg.CoworkSvcExePath }
    $aclSnap = @(Get-AclSnapshot -Paths $aclPaths)
    foreach ($entry in $aclSnap) {
        Write-Log -Message "ACL snapshot preview -> $($entry.path) | Owner=$($entry.owner)" -Level 'DRYRUN' -LogFile $LogFile
    }

    $cssPath = Join-Path $PayloadDir 'claude-rtl.css'
    $engPath = Join-Path $PayloadDir 'claude-rtl-engine.js'
    $reqPaths = @($cssPath, $engPath) + @($opts.FontPayload.FontFiles | ForEach-Object { $_.Path }) + @($opts.CodeFontPayload.CodeFontFiles | ForEach-Object { $_.Path })
    foreach ($p in $reqPaths) {
        if (-not (Test-Path -LiteralPath $p)) { throw "Missing payload file: $p" }
    }
    $totalFontBytes = 0
    foreach ($ff in $opts.FontPayload.FontFiles) { $totalFontBytes += [long]$ff.Size }
    Write-Log -Message "Font payload -> Preset=$($opts.FontPayload.FontPreset) | Family=$($opts.FontPayload.FontName) | Files=$($opts.FontPayload.FontFiles.Count) | Total=$totalFontBytes bytes | Custom=$($opts.FontPayload.IsCustomFont)" -Level 'OK' -LogFile $LogFile
    foreach ($ff in $opts.FontPayload.FontFiles) {
        Write-Log -Message "  Font weight [$($ff.Weight)] -> $($ff.Name) ($($ff.Size) bytes, SHA256=$($ff.Sha256))" -Level 'DRYRUN' -LogFile $LogFile
    }
    $totalCodeBytes = 0
    foreach ($cf in $opts.CodeFontPayload.CodeFontFiles) { $totalCodeBytes += [long]$cf.Size }
    Write-Log -Message "Code font    -> Preset=$($opts.CodeFontPayload.CodeFontPreset) | Family=$(if ($opts.CodeFontPayload.CodeFontName) { $opts.CodeFontPayload.CodeFontName } else { 'Native' }) | Files=$($opts.CodeFontPayload.CodeFontFiles.Count) | Total=$totalCodeBytes bytes | Ligatures=$($opts.Settings.codeLigatures) | Scale=$($opts.Settings.codeFontScale)%" -Level 'OK' -LogFile $LogFile
    foreach ($cf in $opts.CodeFontPayload.CodeFontFiles) {
        Write-Log -Message "  Code font [$($cf.Weight)] -> $($cf.Name) ($($cf.Size) bytes, SHA256=$($cf.Sha256))" -Level 'DRYRUN' -LogFile $LogFile
    }
    Write-Log -Message "Runtime config -> $($opts.InjectedJson)" -Level 'DRYRUN' -LogFile $LogFile
    Write-Log -Message "Injection targets -> index.pre.js=$(if ($effectiveInsp.IndexPreHasHookAnchor) { 'Ready (version-agnostic EOF/IIFE)' } else { 'Missing/Empty' }), mainView.js=Ready (SourceMap=$($effectiveInsp.MainViewHasSourceMap)), quickWindow.js=Ready (SourceMap=$($effectiveInsp.QuickWindowHasSourceMap))" -Level 'OK' -LogFile $LogFile
    Write-Log -Message "EXE Fuses & Integrity -> EmbeddedAsarValidation=$($effectiveInsp.EmbeddedAsarValidationEnabled), IntegritySlot=$($effectiveInsp.IntegritySlotFound), LiveMatch=$($effectiveInsp.IntegrityMatchesHeader)" -Level 'OK' -LogFile $LogFile

    Write-Log -Message "Backup folder -> $bakDir (Exists=$($bakCheck.Exists), Valid=$($bakCheck.Valid), HasCoworkBackup=$($bakCheck.HasCoworkBackup))" -Level 'DRYRUN' -LogFile $LogFile

    $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation
    Write-Log -Message "Processes -> claude.exe=$(@($procStat.ClaudeProcesses).Count); CoworkVMService=$($procStat.CoworkServiceStatus) (SyncCoworkService=$($opts.SyncCoworkService))" -Level 'INFO' -LogFile $LogFile
    Write-Log -Message 'Dry-run complete. Zero files or settings were modified.' -Level 'OK' -LogFile $LogFile
}

function Invoke-ApplyCommand {
    $sel = Select-TargetInstallation -Index $InstallIndex
    $pkg = $sel.Selected
    $opts = Get-EffectiveRuntimeOptions
    $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation
    if ($opts.FontPayload.FallbackNotice) {
        Write-Log -Message $opts.FontPayload.FallbackNotice -Level 'WARN' -LogFile $LogFile
    }

    $needsAdmin = $pkg.RequiresAdmin -or ($opts.SyncCoworkService -and $procStat.CoworkServiceExists)
    if (Request-ElevatedRelaunchIfNeeded -CurrentMode 'Apply' -NeedsAdmin $needsAdmin) { return }

    Write-Log -Message "=== Applying Claude Desktop Persian RTL & Typography Patch ($($pkg.PackageFullName)) ===" -Level 'INFO' -LogFile $LogFile

    Assert-PathIsNotProtectedUserData -TargetPath $pkg.AppAsarPath
    Assert-PathIsNotProtectedUserData -TargetPath $pkg.ClaudeExePath
    if ($pkg.CoworkSvcExists) { Assert-PathIsNotProtectedUserData -TargetPath $pkg.CoworkSvcExePath }

    $patchState = Test-IsAlreadyPatched -AppAsarPath $pkg.AppAsarPath -ClaudeExePath $pkg.ClaudeExePath -CoworkSvcExePath $pkg.CoworkSvcExePath
    $isFullyHealthyPatched = (
        $patchState.InspectOk -and
        $patchState.HasAsarMarker -and
        $patchState.IsSelfSigned -and
        $patchState.SignatureStatus -eq 'Valid' -and
        (-not $patchState.Inspection.IntegritySlotFound -or $patchState.Inspection.IntegrityMatchesHeader)
    )

    if (-not $patchState.InspectOk) {
        Write-Log -Message "Live app.asar appears corrupt or empty ($($patchState.InspectError)); will heal/re-patch from verified .orig backup if available..." -Level 'WARN' -LogFile $LogFile
    } elseif ($patchState.IsPatched -and -not $isFullyHealthyPatched) {
        Write-Log -Message 'Incomplete/half-patched state detected; completing clean patch from verified .orig backup...' -Level 'WARN' -LogFile $LogFile
    } elseif ($patchState.IsPatched -and -not $Force) {
        Write-Log -Message 'Claude Desktop already contains a valid RTL patch. Checking backup integrity...' -Level 'WARN' -LogFile $LogFile
    }

    $liveAsarSha = if (Test-Path -LiteralPath $pkg.AppAsarPath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.AppAsarPath } else { '' }
    $liveExeSha  = if (Test-Path -LiteralPath $pkg.ClaudeExePath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.ClaudeExePath } else { '' }
    $backupDir = Resolve-BackupDirectoryForInstall -BackupsRoot $BackupsRoot -PkgInfo $pkg -LiveAsarSha256 $liveAsarSha -LiveExeSha256 $liveExeSha -IsCurrentlyPatched $patchState.IsPatched -IsCorruptOrEmpty $patchState.IsCorruptOrEmpty
    $backup = New-VerifiedImmutableBackup -PkgInfo $pkg -BackupDir $backupDir -PatchState $patchState -LogFile $LogFile

    if ($isFullyHealthyPatched -and -not $Force -and (-not $opts.SyncCoworkService -or $patchState.CoworkSelfSigned -or -not $pkg.CoworkSvcExists)) {
        Write-Log -Message 'Already patched and immutable original backup is intact. Use -Force (or GUI Apply) to update settings, or -Restore to revert.' -Level 'OK' -LogFile $LogFile
        return
    }

    $wasCoworkRunning = $false
    $doCoworkSync = ($opts.SyncCoworkService -and $pkg.CoworkSvcExists)
    if ($doCoworkSync -and -not $backup.HasCoworkBackup) {
        if ($procStat.CoworkServiceExists) {
            $wasCoworkRunning = Stop-CoworkServiceCleanly -CoworkSvcExePath $pkg.CoworkSvcExePath -LogFile $LogFile
        }
        $backup = Add-CoworkSvcToExistingBackup -PkgInfo $pkg -BackupInfo $backup -LogFile $LogFile
    }

    $certScope = if ($pkg.RequiresAdmin -or $procStat.CoworkServiceExists) { 'LocalMachine' } else { 'CurrentUser' }
    $aclPaths = @($pkg.AppDir, $pkg.ResourcesDir, $pkg.ClaudeExePath, $pkg.AppAsarPath)
    if ($doCoworkSync) { $aclPaths += $pkg.CoworkSvcExePath }

    $stageDir = Join-Path $WorkRoot ("stage-" + (Get-Date).ToString('yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
    $stagedAsar   = Join-Path $stageDir 'app.asar'
    $stagedExe    = Join-Path $stageDir 'claude.exe'
    $stagedCowork = Join-Path $stageDir 'cowork-svc.exe'

    try {
        # PHASE A: Stage & Sign 100% inside work\ BEFORE touching WindowsApps ACLs or stopping services
        Write-Log -Message "Staging app.asar via pure C# AsarEngine (Preset=$($opts.FontPayload.FontPreset), Code=$($opts.CodeFontPayload.CodeFontPreset), Files=$($opts.FontPayload.FontFiles.Count + $opts.CodeFontPayload.CodeFontFiles.Count), QuickEntry=$($opts.ApplyQuickEntry))..." -Level 'INFO' -LogFile $LogFile
        [string[]]$fontPathList = @($opts.FontPayload.FontFiles | ForEach-Object { [string]$_.Path })
        [string[]]$fontWeightList = @($opts.FontPayload.FontFiles | ForEach-Object { [string]$_.Weight })
        [string[]]$codePathList = @($opts.CodeFontPayload.CodeFontFiles | ForEach-Object { [string]$_.Path })
        [string[]]$codeWeightList = @($opts.CodeFontPayload.CodeFontFiles | ForEach-Object { [string]$_.Weight })
        $patchRes = [ClaudeRtl.AsarEngine]::PatchAsarAndExe(
            $backup.AsarOrigPath,
            $stagedAsar,
            $backup.ExeOrigPath,
            $stagedExe,
            (Join-Path $PayloadDir 'claude-rtl.css'),
            (Join-Path $PayloadDir 'claude-rtl-engine.js'),
            $fontPathList,
            $fontWeightList,
            $codePathList,
            $codeWeightList,
            $opts.InjectedJson,
            $pkg.Version,
            [bool]$opts.ApplyQuickEntry
        )

        $cert = Ensure-LocalSigningCertificate -Scope $certScope -LogFile $LogFile
        $null = Invoke-SignExecutable -ExePath $stagedExe -Certificate $cert -LogFile $LogFile

        if ($doCoworkSync) {
            Write-Log -Message 'Staging signed cowork-svc.exe with local certificate...' -Level 'INFO' -LogFile $LogFile
            [ClaudeRtl.AsarEngine]::StripPeAuthenticodeFile($backup.CoworkOrigPath, $stagedCowork)
            $null = Invoke-SignExecutable -ExePath $stagedCowork -Certificate $cert -LogFile $LogFile
        }

        # PHASE B: Only now stop processes/service, wait for handle release, acquire ACLs, and deploy atomically
        Stop-ClaudeProcessesCleanly -InstallLocation $pkg.InstallLocation -LogFile $LogFile
        if ($doCoworkSync -and $procStat.CoworkServiceExists) {
            $wasStoppedHere = Stop-CoworkServiceCleanly -CoworkSvcExePath $pkg.CoworkSvcExePath -LogFile $LogFile
            if ($wasStoppedHere) { $wasCoworkRunning = $true }
        }

        try {
            if ($pkg.RequiresAdmin -or $doCoworkSync) {
                Grant-AdminWriteAccess -Paths $aclPaths -LogFile $LogFile
            }

            Clear-ReadOnlyAttribute -Path $pkg.AppAsarPath -LogFile $LogFile
            Clear-ReadOnlyAttribute -Path $pkg.ClaudeExePath -LogFile $LogFile
            if ($doCoworkSync) {
                Clear-ReadOnlyAttribute -Path $pkg.CoworkSvcExePath -LogFile $LogFile
            }

            $lockAsar = Test-FileExclusiveWrite -Path $pkg.AppAsarPath -LogFile $LogFile
            if (-not $lockAsar.CanWrite) { throw $lockAsar.Reason }
            $lockExe = Test-FileExclusiveWrite -Path $pkg.ClaudeExePath -LogFile $LogFile
            if (-not $lockExe.CanWrite) { throw $lockExe.Reason }
            if ($doCoworkSync) {
                $lockCw = Test-FileExclusiveWrite -Path $pkg.CoworkSvcExePath -MaxRetries 10 -DelayMs 500 -LogFile $LogFile
                if (-not $lockCw.CanWrite) { throw $lockCw.Reason }
            }

            $rollbackAsar   = Join-Path $stageDir 'live.app.asar.pre'
            $rollbackExe    = Join-Path $stageDir 'live.claude.exe.pre'
            $rollbackCowork = Join-Path $stageDir 'live.cowork-svc.exe.pre'
            if ((Test-Path -LiteralPath $pkg.AppAsarPath -PathType Leaf) -and (Get-Item -LiteralPath $pkg.AppAsarPath).Length -gt 0 -and $patchState.InspectOk) {
                Copy-FileWithRetry -Source $pkg.AppAsarPath -Destination $rollbackAsar -LogFile $LogFile
            }
            if ((Test-Path -LiteralPath $pkg.ClaudeExePath -PathType Leaf) -and (Get-Item -LiteralPath $pkg.ClaudeExePath).Length -gt 0) {
                Copy-FileWithRetry -Source $pkg.ClaudeExePath -Destination $rollbackExe -LogFile $LogFile
            }
            if ($doCoworkSync -and (Test-Path -LiteralPath $pkg.CoworkSvcExePath -PathType Leaf) -and (Get-Item -LiteralPath $pkg.CoworkSvcExePath).Length -gt 0) {
                Copy-FileWithRetry -Source $pkg.CoworkSvcExePath -Destination $rollbackCowork -LogFile $LogFile
            }

            $stagedAsarSha   = Get-FileSha256Hex -Path $stagedAsar
            $stagedExeSha    = Get-FileSha256Hex -Path $stagedExe
            $stagedCoworkSha = if ($doCoworkSync) { Get-FileSha256Hex -Path $stagedCowork } else { '' }

            try {
                Copy-FileWithRetry -Source $stagedAsar -Destination $pkg.AppAsarPath -ExpectedSha256 $stagedAsarSha -LogFile $LogFile
                Copy-FileWithRetry -Source $stagedExe -Destination $pkg.ClaudeExePath -ExpectedSha256 $stagedExeSha -LogFile $LogFile
                Clear-ReadOnlyAttribute -Path $pkg.AppAsarPath
                Clear-ReadOnlyAttribute -Path $pkg.ClaudeExePath
                if ($doCoworkSync) {
                    Copy-FileWithRetry -Source $stagedCowork -Destination $pkg.CoworkSvcExePath -ExpectedSha256 $stagedCoworkSha -MaxRetries 10 -DelayMs 500 -LogFile $LogFile
                    Clear-ReadOnlyAttribute -Path $pkg.CoworkSvcExePath
                }

                if ($pkg.RequiresAdmin) {
                    & icacls.exe "$($pkg.AppAsarPath)" /grant "*S-1-1-0:(R)" /Q | Out-Null
                    & icacls.exe "$($pkg.ClaudeExePath)" /grant "*S-1-1-0:(RX)" /Q | Out-Null
                    if ($doCoworkSync) {
                        & icacls.exe "$($pkg.CoworkSvcExePath)" /grant "*S-1-1-0:(RX)" /Q | Out-Null
                    }
                }

                $deployed = Test-IsAlreadyPatched -AppAsarPath $pkg.AppAsarPath -ClaudeExePath $pkg.ClaudeExePath -CoworkSvcExePath $pkg.CoworkSvcExePath
                if (-not $deployed.InspectOk -or -not $deployed.HasAsarMarker -or $deployed.SignatureStatus -ne 'Valid' -or ($deployed.Inspection.IntegritySlotFound -and -not $deployed.Inspection.IntegrityMatchesHeader)) {
                    throw "Post-deploy verification failed: InspectOk=$($deployed.InspectOk), Marker=$($deployed.HasAsarMarker), IntegrityMatch=$($deployed.Inspection.IntegrityMatchesHeader), Sig=$($deployed.SignatureStatus)"
                }
                if ($doCoworkSync -and ($deployed.CoworkSignatureStatus -ne 'Valid' -or -not $deployed.CoworkSelfSigned)) {
                    throw "Post-deploy cowork-svc.exe signature verification failed: Status=$($deployed.CoworkSignatureStatus)"
                }

                $patchStateFile = Join-Path $backupDir 'patch-state.json'
                $patchStateJson = ([ordered]@{
                    appliedAt         = (Get-Date).ToString('o')
                    packageFullName   = $pkg.PackageFullName
                    patchedAsarSha256 = (Get-FileSha256Hex -Path $pkg.AppAsarPath)
                    patchedExeSha256  = (Get-FileSha256Hex -Path $pkg.ClaudeExePath)
                    asarHeaderSha256  = $patchRes.PatchedHeaderSha256
                    coworkSynced      = $doCoworkSync
                    signingScope      = $certScope
                    signingThumbprint = $cert.Thumbprint
                    signingSubject    = $cert.Subject
                    runtimeConfig     = $opts.Settings
                }) | ConvertTo-Json -Depth 6
                Write-Utf8NoBomText -Path $patchStateFile -Content $patchStateJson

                Write-Log -Message 'SUCCESS: Claude Desktop patched, integrity-synced, signed, and verified.' -Level 'OK' -LogFile $LogFile
            } catch {
                Write-Log -Message "Deploy failed; rolling back live files: $($_.Exception.Message)" -Level 'ERROR' -LogFile $LogFile
                $rbAsarSrc = if (Test-Path -LiteralPath $rollbackAsar -PathType Leaf) { $rollbackAsar } else { $backup.AsarOrigPath }
                $rbExeSrc  = if (Test-Path -LiteralPath $rollbackExe -PathType Leaf) { $rollbackExe } else { $backup.ExeOrigPath }
                if (Test-Path -LiteralPath $rbAsarSrc -PathType Leaf) {
                    try { Clear-ReadOnlyAttribute -Path $pkg.AppAsarPath; Copy-FileWithRetry -Source $rbAsarSrc -Destination $pkg.AppAsarPath -LogFile $LogFile } catch {}
                }
                if (Test-Path -LiteralPath $rbExeSrc -PathType Leaf) {
                    try { Clear-ReadOnlyAttribute -Path $pkg.ClaudeExePath; Copy-FileWithRetry -Source $rbExeSrc -Destination $pkg.ClaudeExePath -LogFile $LogFile } catch {}
                }
                if ($doCoworkSync) {
                    $rbCwSrc = if (Test-Path -LiteralPath $rollbackCowork -PathType Leaf) { $rollbackCowork } elseif ($backup.HasCoworkBackup) { $backup.CoworkOrigPath } else { '' }
                    if ($rbCwSrc -and (Test-Path -LiteralPath $rbCwSrc -PathType Leaf)) {
                        try { Clear-ReadOnlyAttribute -Path $pkg.CoworkSvcExePath; Copy-FileWithRetry -Source $rbCwSrc -Destination $pkg.CoworkSvcExePath -MaxRetries 10 -DelayMs 500 -LogFile $LogFile } catch {}
                    }
                }
                throw
            }
        } finally {
            if ($doCoworkSync) {
                Start-CoworkServiceIfNeeded -ShouldStart $wasCoworkRunning -LogFile $LogFile
            }
        }
    } finally {
        if (Test-Path -LiteralPath $stageDir) {
            Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Invoke-RestoreCommand {
    $sel = Select-TargetInstallation -Index $InstallIndex
    $pkg = $sel.Selected
    $procStat = Get-ClaudeProcessStatus -InstallLocation $pkg.InstallLocation

    $backupDir = Get-LatestBackupForPackage -BackupsRoot $BackupsRoot -BackupKey $pkg.BackupKey
    if (-not $backupDir) {
        throw "No backup directory found for $($pkg.BackupKey) under $BackupsRoot"
    }
    $bak = Test-BackupIntegrity -BackupDir $backupDir
    if (-not $bak.Valid) {
        throw "Backup integrity check failed ($($bak.Reason)). Refusing unsafe restore!"
    }

    $needsAdmin = $pkg.RequiresAdmin -or $bak.HasCoworkBackup -or $procStat.CoworkServiceExists
    if (Request-ElevatedRelaunchIfNeeded -CurrentMode 'Restore' -NeedsAdmin $needsAdmin) { return }

    Write-Log -Message "=== Restoring Claude Desktop to 100% Byte-Exact Original State ($($pkg.PackageFullName)) ===" -Level 'INFO' -LogFile $LogFile
    Write-Log -Message "Backup verified: $backupDir" -Level 'OK' -LogFile $LogFile

    Assert-PathIsNotProtectedUserData -TargetPath $bak.Manifest.files.'app.asar'.targetPath
    Assert-PathIsNotProtectedUserData -TargetPath $bak.Manifest.files.'claude.exe'.targetPath

    # Smart SHA-256 pre-check: avoid unnecessary overwrites & service lock contention when a live file is already byte-exact
    $liveAsarSha = if (Test-Path -LiteralPath $pkg.AppAsarPath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.AppAsarPath } else { '' }
    $liveExeSha  = if (Test-Path -LiteralPath $pkg.ClaudeExePath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.ClaudeExePath } else { '' }
    $asarNeedsOverwrite = ($liveAsarSha -ne $bak.Manifest.files.'app.asar'.sha256)
    $exeNeedsOverwrite  = ($liveExeSha -ne $bak.Manifest.files.'claude.exe'.sha256)

    $restoreCowork = ($bak.HasCoworkBackup -and $pkg.CoworkSvcExists)
    $cwNeedsOverwrite = $false
    if ($restoreCowork) {
        $liveCwSha = if (Test-Path -LiteralPath $pkg.CoworkSvcExePath -PathType Leaf) { Get-FileSha256Hex -Path $pkg.CoworkSvcExePath } else { '' }
        $cwNeedsOverwrite = ($liveCwSha -ne $bak.Manifest.files.'cowork-svc.exe'.sha256)
    }

    if ($asarNeedsOverwrite -or $exeNeedsOverwrite) {
        Stop-ClaudeProcessesCleanly -InstallLocation $pkg.InstallLocation -LogFile $LogFile
    } else {
        Write-Log -Message 'Live app.asar and claude.exe already match original backup SHA-256 byte-for-byte.' -Level 'INFO' -LogFile $LogFile
    }

    $wasCoworkRunning = $false
    if ($cwNeedsOverwrite -and $procStat.CoworkServiceExists) {
        $wasCoworkRunning = Stop-CoworkServiceCleanly -CoworkSvcExePath $pkg.CoworkSvcExePath -LogFile $LogFile
    } elseif ($restoreCowork) {
        Write-Log -Message 'Live cowork-svc.exe already matches original backup SHA-256 byte-for-byte; skipping service stop & overwrite.' -Level 'INFO' -LogFile $LogFile
    }

    # Check which ACL/Attribute paths actually need Admin access
    $needAclChange = $false
    if ($asarNeedsOverwrite -or $exeNeedsOverwrite -or $cwNeedsOverwrite) {
        $needAclChange = $true
    } else {
        if ($bak.Manifest.acls) {
            foreach ($aclEntry in @($bak.Manifest.acls)) {
                $ap = [string]$aclEntry.path
                if (Test-Path -LiteralPath $ap) {
                    $curA = Get-Acl -LiteralPath $ap
                    if ($curA.Owner -ne [string]$aclEntry.owner -or $curA.Sddl -ne [string]$aclEntry.sddl) {
                        $needAclChange = $true
                        break
                    }
                }
            }
        }
        foreach ($roCheck in @($pkg.AppAsarPath, $pkg.ClaudeExePath, $pkg.CoworkSvcExePath)) {
            if ($roCheck -and (Test-Path -LiteralPath $roCheck -PathType Leaf)) {
                if (([System.IO.File]::GetAttributes($roCheck) -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                    $needAclChange = $true
                    break
                }
            }
        }
    }

    $aclPaths = @()
    if ($asarNeedsOverwrite -or $exeNeedsOverwrite) {
        $aclPaths += @($pkg.AppDir, $pkg.ResourcesDir, $pkg.ClaudeExePath, $pkg.AppAsarPath)
    }
    if ($cwNeedsOverwrite) {
        $aclPaths += $pkg.CoworkSvcExePath
    }

    try {
        if ($aclPaths.Count -gt 0 -and ($pkg.RequiresAdmin -or $cwNeedsOverwrite)) {
            Grant-AdminWriteAccess -Paths ($aclPaths | Select-Object -Unique) -LogFile $LogFile
        }

        if ($asarNeedsOverwrite) {
            Clear-ReadOnlyAttribute -Path $pkg.AppAsarPath -LogFile $LogFile
            $lockAsar = Test-FileExclusiveWrite -Path $pkg.AppAsarPath -LogFile $LogFile
            if (-not $lockAsar.CanWrite) { throw $lockAsar.Reason }
            Copy-FileWithRetry -Source $bak.AsarOrigPath -Destination $pkg.AppAsarPath -ExpectedSha256 $bak.Manifest.files.'app.asar'.sha256 -LogFile $LogFile
        }
        if ($exeNeedsOverwrite) {
            Clear-ReadOnlyAttribute -Path $pkg.ClaudeExePath -LogFile $LogFile
            $lockExe = Test-FileExclusiveWrite -Path $pkg.ClaudeExePath -LogFile $LogFile
            if (-not $lockExe.CanWrite) { throw $lockExe.Reason }
            Copy-FileWithRetry -Source $bak.ExeOrigPath -Destination $pkg.ClaudeExePath -ExpectedSha256 $bak.Manifest.files.'claude.exe'.sha256 -LogFile $LogFile
        }
        if ($cwNeedsOverwrite) {
            Clear-ReadOnlyAttribute -Path $pkg.CoworkSvcExePath -LogFile $LogFile
            $lockCw = Test-FileExclusiveWrite -Path $pkg.CoworkSvcExePath -MaxRetries 10 -DelayMs 500 -LogFile $LogFile
            if (-not $lockCw.CanWrite) { throw $lockCw.Reason }
            Copy-FileWithRetry -Source $bak.CoworkOrigPath -Destination $pkg.CoworkSvcExePath -ExpectedSha256 $bak.Manifest.files.'cowork-svc.exe'.sha256 -MaxRetries 10 -DelayMs 500 -LogFile $LogFile
        }

        foreach ($clearPath in @($pkg.AppAsarPath, $pkg.ClaudeExePath, $(if ($restoreCowork) { $pkg.CoworkSvcExePath } else { $null }))) {
            if ($clearPath -and (Test-Path -LiteralPath $clearPath -PathType Leaf)) {
                if (([System.IO.File]::GetAttributes($clearPath) -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                    if ($pkg.RequiresAdmin) { Grant-AdminWriteAccess -Paths @($clearPath) -LogFile $LogFile }
                    Clear-ReadOnlyAttribute -Path $clearPath -LogFile $LogFile
                }
            }
        }

        $restoredAsarSha = Get-FileSha256Hex -Path $pkg.AppAsarPath
        $restoredExeSha  = Get-FileSha256Hex -Path $pkg.ClaudeExePath
        if ($restoredAsarSha -ne $bak.Manifest.files.'app.asar'.sha256) {
            throw "Restored app.asar SHA-256 mismatch! Expected $($bak.Manifest.files.'app.asar'.sha256), got $restoredAsarSha"
        }
        if ($restoredExeSha -ne $bak.Manifest.files.'claude.exe'.sha256) {
            throw "Restored claude.exe SHA-256 mismatch! Expected $($bak.Manifest.files.'claude.exe'.sha256), got $restoredExeSha"
        }
        if ($restoreCowork) {
            $restoredCwSha = Get-FileSha256Hex -Path $pkg.CoworkSvcExePath
            if ($restoredCwSha -ne $bak.Manifest.files.'cowork-svc.exe'.sha256) {
                throw "Restored cowork-svc.exe SHA-256 mismatch! Expected $($bak.Manifest.files.'cowork-svc.exe'.sha256), got $restoredCwSha"
            }
            $cwSig = Get-AuthenticodeSignature -LiteralPath $pkg.CoworkSvcExePath
            if ($cwSig.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
                throw "Restored cowork-svc.exe Authenticode signature invalid: $($cwSig.Status)"
            }
        }

        $sig = Get-AuthenticodeSignature -LiteralPath $pkg.ClaudeExePath
        if ($sig.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
            throw "Restored claude.exe Authenticode signature invalid: $($sig.Status)"
        }
        Write-Log -Message "Restored files SHA-256 & original Authenticode signature verified ($($sig.SignerCertificate.Subject))." -Level 'OK' -LogFile $LogFile

        if ($bak.Manifest.acls -and $needAclChange) {
            Restore-AclAndOwnerSnapshot -Snapshot @($bak.Manifest.acls) -LogFile $LogFile
        }
    } finally {
        if ($cwNeedsOverwrite) {
            Start-CoworkServiceIfNeeded -ShouldStart $wasCoworkRunning -LogFile $LogFile
        }
    }

    $thumbToRemove = ''
    $patchStateFile = Join-Path $backupDir 'patch-state.json'
    if (Test-Path -LiteralPath $patchStateFile) {
        try {
            $psObj = Read-Utf8Json -Path $patchStateFile
            if ($psObj.signingThumbprint) { $thumbToRemove = [string]$psObj.signingThumbprint }
        } catch {}
    }
    $null = Remove-LocalSigningCertificates -Thumbprint $thumbToRemove -LogFile $LogFile

    if (Test-Path -LiteralPath $patchStateFile) {
        Remove-Item -LiteralPath $patchStateFile -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $WorkRoot) {
        Get-ChildItem -LiteralPath $WorkRoot -Directory -Filter 'stage-*' -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Log -Message 'RESTORE COMPLETE: Claude Desktop is 100% restored to original bytes, hashes, owners, ACLs, and certificates cleaned.' -Level 'OK' -LogFile $LogFile
}

try {
    switch ($Mode) {
        'Status'  { Invoke-StatusCommand }
        'DryRun'  { Invoke-DryRunCommand }
        'Apply'   { Invoke-ApplyCommand }
        'Restore' { Invoke-RestoreCommand }
    }
} catch {
    if ($LogFile) {
        try { Write-Log -Message "OPERATION FAILED ($Mode): $($_.Exception.Message)" -Level 'ERROR' -LogFile $LogFile } catch {}
    }
    throw
}
