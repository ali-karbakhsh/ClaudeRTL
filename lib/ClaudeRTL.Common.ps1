#requires -Version 5.1
Set-StrictMode -Version Latest

function Initialize-AsarEngine {
    param([Parameter(Mandatory = $true)][string]$LibDir)
    if (-not ('ClaudeRtl.AsarEngine' -as [type])) {
        $csPath = Join-Path $LibDir 'ClaudeRTL.AsarEngine.cs'
        if (-not (Test-Path -LiteralPath $csPath)) {
            throw "Missing C# ASAR engine file: $csPath"
        }
        Add-Type -Path $csPath
    }
}

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'OK', 'DRYRUN')][string]$Level = 'INFO',
        [string]$LogFile = ''
    )
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = "[$ts] [$Level] $Message"
    switch ($Level) {
        'ERROR'  { Write-Host $line -ForegroundColor Red }
        'WARN'   { Write-Host $line -ForegroundColor Yellow }
        'OK'     { Write-Host $line -ForegroundColor Green }
        'DRYRUN' { Write-Host $line -ForegroundColor Cyan }
        default  { Write-Host $line }
    }
    if ($LogFile) {
        $parent = Split-Path -Parent $LogFile
        if ($parent -and (Test-Path -LiteralPath $parent)) {
            [System.IO.File]::AppendAllText($LogFile, $line + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding($false)))
        }
    }
}

function Write-Utf8NoBomText {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $Content, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-Utf8Json {
    param([Parameter(Mandatory = $true)][string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
    return ($raw | ConvertFrom-Json)
}

function Get-DefaultRtlSettings {
    return [ordered]@{
        fontPreset         = 'vazirmatn'
        fontScale          = 100
        fontWeight         = 400
        lineHeight         = 1.7
        enableRtl          = $true
        syncCoworkService  = $true
        applyQuickEntry    = $false
        customFontPath     = ''
        customFontName     = ''
        codeFontPreset     = 'jetbrains'
        customCodeFontPath = ''
        customCodeFontName = ''
        codeLigatures      = $true
        codeFontScale      = 100
    }
}

function Get-RtlSettings {
    param([Parameter(Mandatory = $true)][string]$ScriptRoot)
    $def = Get-DefaultRtlSettings
    $settingsPath = Join-Path $ScriptRoot 'settings.json'
    if (-not (Test-Path -LiteralPath $settingsPath)) {
        return [PSCustomObject]$def
    }
    try {
        $obj = Read-Utf8Json -Path $settingsPath
        $scale = if ($null -ne $obj.PSObject.Properties['fontScale']) { [int]$obj.fontScale } else { $def.fontScale }
        if ($scale -lt 85) { $scale = 85 }
        if ($scale -gt 135) { $scale = 135 }

        $weight = if ($null -ne $obj.PSObject.Properties['fontWeight']) { [int]$obj.fontWeight } else { $def.fontWeight }
        if ($weight -lt 300) { $weight = 300 }
        if ($weight -gt 700) { $weight = 700 }

        $lh = if ($null -ne $obj.PSObject.Properties['lineHeight']) { [double]$obj.lineHeight } else { $def.lineHeight }
        if ($lh -lt 1.4) { $lh = 1.4 }
        if ($lh -gt 2.1) { $lh = 2.1 }
        $lh = [Math]::Round($lh, 2)

        $enableRtl = if ($null -ne $obj.PSObject.Properties['enableRtl']) { [bool]$obj.enableRtl } else { $true }
        $syncCowork = if ($null -ne $obj.PSObject.Properties['syncCoworkService']) { [bool]$obj.syncCoworkService } else { $true }
        $applyQuick = if ($null -ne $obj.PSObject.Properties['applyQuickEntry']) { [bool]$obj.applyQuickEntry } else { $false }
        $cfPath = if ($null -ne $obj.PSObject.Properties['customFontPath'] -and $obj.customFontPath) { [string]$obj.customFontPath } else { '' }
        $cfName = if ($null -ne $obj.PSObject.Properties['customFontName'] -and $obj.customFontName) { [string]$obj.customFontName } else { '' }

        $presetRaw = if ($null -ne $obj.PSObject.Properties['fontPreset'] -and $obj.fontPreset) { ([string]$obj.fontPreset).Trim().ToLowerInvariant() } else { '' }
        $preset = switch ($presetRaw) {
            'vazirmatn' { 'vazirmatn' }
            'iranyekan' { 'iranyekan' }
            'custom'    { 'custom' }
            default     { if ($cfPath) { 'custom' } else { 'vazirmatn' } }
        }
        if ($preset -eq 'iranyekan') {
            $payloadCheckDir = Join-Path $ScriptRoot 'lib\payload'
            if (-not (Test-BuiltInIranYekanAvailable -PayloadDir $payloadCheckDir)) {
                $preset = if ($cfPath -and (Test-Path -LiteralPath $cfPath -PathType Leaf)) { 'custom' } else { 'vazirmatn' }
            }
        }

        $ccfPath = if ($null -ne $obj.PSObject.Properties['customCodeFontPath'] -and $obj.customCodeFontPath) { [string]$obj.customCodeFontPath } else { '' }
        $ccfName = if ($null -ne $obj.PSObject.Properties['customCodeFontName'] -and $obj.customCodeFontName) { [string]$obj.customCodeFontName } else { '' }
        $codePresetRaw = if ($null -ne $obj.PSObject.Properties['codeFontPreset'] -and $obj.codeFontPreset) { ([string]$obj.codeFontPreset).Trim().ToLowerInvariant() } else { '' }
        $codePreset = switch ($codePresetRaw) {
            'jetbrains' { 'jetbrains' }
            'cascadia'  { 'cascadia' }
            'default'   { 'default' }
            'custom'    { 'custom' }
            default     { if ($ccfPath) { 'custom' } else { 'jetbrains' } }
        }
        $codeLigatures = if ($null -ne $obj.PSObject.Properties['codeLigatures']) { [bool]$obj.codeLigatures } else { $true }
        $codeScale = if ($null -ne $obj.PSObject.Properties['codeFontScale']) { [int]$obj.codeFontScale } else { $def.codeFontScale }
        if ($codeScale -lt 90) { $codeScale = 90 }
        if ($codeScale -gt 125) { $codeScale = 125 }

        return [PSCustomObject][ordered]@{
            fontPreset         = $preset
            fontScale          = $scale
            fontWeight         = $weight
            lineHeight         = $lh
            enableRtl          = $enableRtl
            syncCoworkService  = $syncCowork
            applyQuickEntry    = $applyQuick
            customFontPath     = $cfPath
            customFontName     = $cfName
            codeFontPreset     = $codePreset
            customCodeFontPath = $ccfPath
            customCodeFontName = $ccfName
            codeLigatures      = $codeLigatures
            codeFontScale      = $codeScale
        }
    } catch {
        return [PSCustomObject]$def
    }
}

function Save-RtlSettings {
    param(
        [Parameter(Mandatory = $true)][string]$ScriptRoot,
        [Parameter(Mandatory = $true)][object]$Settings
    )
    $settingsPath = Join-Path $ScriptRoot 'settings.json'
    $cfPath = if ($null -ne $Settings.PSObject.Properties['customFontPath'] -and $Settings.customFontPath) { [string]$Settings.customFontPath } else { '' }
    $cfName = if ($null -ne $Settings.PSObject.Properties['customFontName'] -and $Settings.customFontName) { [string]$Settings.customFontName } else { '' }
    $presetRaw = if ($null -ne $Settings.PSObject.Properties['fontPreset'] -and $Settings.fontPreset) { ([string]$Settings.fontPreset).Trim().ToLowerInvariant() } else { '' }
    $preset = switch ($presetRaw) {
        'vazirmatn' { 'vazirmatn' }
        'iranyekan' { 'iranyekan' }
        'custom'    { 'custom' }
        default     { if ($cfPath) { 'custom' } else { 'vazirmatn' } }
    }

    $ccfPath = if ($null -ne $Settings.PSObject.Properties['customCodeFontPath'] -and $Settings.customCodeFontPath) { [string]$Settings.customCodeFontPath } else { '' }
    $ccfName = if ($null -ne $Settings.PSObject.Properties['customCodeFontName'] -and $Settings.customCodeFontName) { [string]$Settings.customCodeFontName } else { '' }
    $codePresetRaw = if ($null -ne $Settings.PSObject.Properties['codeFontPreset'] -and $Settings.codeFontPreset) { ([string]$Settings.codeFontPreset).Trim().ToLowerInvariant() } else { '' }
    $codePreset = switch ($codePresetRaw) {
        'jetbrains' { 'jetbrains' }
        'cascadia'  { 'cascadia' }
        'default'   { 'default' }
        'custom'    { 'custom' }
        default     { if ($ccfPath) { 'custom' } else { 'jetbrains' } }
    }
    $codeLigatures = if ($null -ne $Settings.PSObject.Properties['codeLigatures']) { [bool]$Settings.codeLigatures } else { $true }
    $codeScale = if ($null -ne $Settings.PSObject.Properties['codeFontScale']) { [int]$Settings.codeFontScale } else { 100 }
    if ($codeScale -lt 90) { $codeScale = 90 }
    if ($codeScale -gt 125) { $codeScale = 125 }

    $obj = [ordered]@{
        fontPreset         = $preset
        fontScale          = [int]$Settings.fontScale
        fontWeight         = [int]$Settings.fontWeight
        lineHeight         = [Math]::Round([double]$Settings.lineHeight, 2)
        enableRtl          = [bool]$Settings.enableRtl
        syncCoworkService  = [bool]$Settings.syncCoworkService
        applyQuickEntry    = [bool]$Settings.applyQuickEntry
        customFontPath     = $cfPath
        customFontName     = $cfName
        codeFontPreset     = $codePreset
        customCodeFontPath = $ccfPath
        customCodeFontName = $ccfName
        codeLigatures      = $codeLigatures
        codeFontScale      = $codeScale
    }
    $json = $obj | ConvertTo-Json -Depth 4
    Write-Utf8NoBomText -Path $settingsPath -Content $json
}

function Test-BuiltInIranYekanAvailable {
    param([Parameter(Mandatory = $true)][string]$PayloadDir)
    $iyDir = Join-Path $PayloadDir 'fonts\iranyekan'
    if (-not (Test-Path -LiteralPath $iyDir -PathType Container)) { return $false }
    $required = @(
        'iranyekanwebthin.woff',
        'iranyekanweblight.woff',
        'iranyekanwebregular.woff',
        'iranyekanwebmedium.woff',
        'iranyekanwebbold.woff',
        'iranyekanwebextrabold.woff',
        'iranyekanwebblack.woff',
        'iranyekanwebextrablack.woff'
    )
    foreach ($file in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $iyDir $file) -PathType Leaf)) {
            return $false
        }
    }
    return $true
}

function Resolve-EffectiveFontPayload {
    param(
        [Parameter(Mandatory = $true)][string]$PayloadDir,
        [Parameter(Mandatory = $true)][object]$Settings
    )
    $cfPath = if ($null -ne $Settings.PSObject.Properties['customFontPath'] -and $Settings.customFontPath) { [string]$Settings.customFontPath } else { '' }
    $cfName = if ($null -ne $Settings.PSObject.Properties['customFontName'] -and $Settings.customFontName) { [string]$Settings.customFontName } else { '' }
    $presetRaw = if ($null -ne $Settings.PSObject.Properties['fontPreset'] -and $Settings.fontPreset) { ([string]$Settings.fontPreset).Trim().ToLowerInvariant() } else { '' }
    $preset = switch ($presetRaw) {
        'vazirmatn' { 'vazirmatn' }
        'iranyekan' { 'iranyekan' }
        'custom'    { 'custom' }
        default     { if ($cfPath) { 'custom' } else { 'vazirmatn' } }
    }

    if ($preset -eq 'custom' -and $cfPath -and (Test-Path -LiteralPath $cfPath -PathType Leaf)) {
        $ext = [System.IO.Path]::GetExtension($cfPath).ToLowerInvariant()
        if ($ext -eq '.woff2' -or $ext -eq '.ttf' -or $ext -eq '.otf' -or $ext -eq '.woff') {
            $name = if ($cfName) { $cfName } else { [System.IO.Path]::GetFileNameWithoutExtension($cfPath) }
            $entry = [PSCustomObject][ordered]@{
                Path   = $cfPath
                Name   = [System.IO.Path]::GetFileName($cfPath)
                Weight = '100 900'
                Style  = 'normal'
                Size   = (Get-Item -LiteralPath $cfPath).Length
                Sha256 = (Get-FileSha256Hex -Path $cfPath)
            }
            return [PSCustomObject]@{
                FontPreset     = 'custom'
                FontPath       = $cfPath
                FontName       = $name
                FontDisplay    = $name
                IsCustomFont   = $true
                IsVariable     = $true
                FontFiles      = @($entry)
                FallbackNotice = ''
            }
        }
    }

    $fallbackNotice = ''
    if ($preset -eq 'iranyekan') {
        $iyDir = Join-Path $PayloadDir 'fonts\iranyekan'
        $iyMap = @(
            @{ File = 'iranyekanwebthin.woff';       Weight = '100' },
            @{ File = 'iranyekanweblight.woff';      Weight = '300' },
            @{ File = 'iranyekanwebregular.woff';    Weight = '400' },
            @{ File = 'iranyekanwebmedium.woff';     Weight = '500' },
            @{ File = 'iranyekanwebbold.woff';       Weight = '700' },
            @{ File = 'iranyekanwebextrabold.woff';  Weight = '800' },
            @{ File = 'iranyekanwebblack.woff';      Weight = '900' },
            @{ File = 'iranyekanwebextrablack.woff'; Weight = '950' }
        )
        $allPresent = $true
        foreach ($spec in $iyMap) {
            if (-not (Test-Path -LiteralPath (Join-Path $iyDir $spec.File) -PathType Leaf)) {
                $allPresent = $false
                break
            }
        }
        if ($allPresent) {
            $entries = @()
            $regularPath = ''
            foreach ($spec in $iyMap) {
                $full = Join-Path $iyDir $spec.File
                if ($spec.Weight -eq '400') { $regularPath = $full }
                $entries += [PSCustomObject][ordered]@{
                    Path   = $full
                    Name   = $spec.File
                    Weight = $spec.Weight
                    Style  = 'normal'
                    Size   = (Get-Item -LiteralPath $full).Length
                    Sha256 = (Get-FileSha256Hex -Path $full)
                }
            }
            return [PSCustomObject]@{
                FontPreset     = 'iranyekan'
                FontPath       = $regularPath
                FontName       = 'IRANYekan'
                FontDisplay    = 'ایران‌یکان (IRANYekan)'
                IsCustomFont   = $false
                IsVariable     = $false
                FontFiles      = $entries
                FallbackNotice = ''
            }
        }
        $fallbackNotice = 'IRANYekan .woff files are not bundled in the public release (commercial license); using built-in Vazirmatn. Place licensed files in lib\payload\fonts\iranyekan\ or choose a Custom Font.'
    }

    $defaultFont = Join-Path $PayloadDir 'Vazirmatn[wght].woff2'
    if (-not (Test-Path -LiteralPath $defaultFont -PathType Leaf)) {
        throw "Missing built-in Vazirmatn font file: $defaultFont"
    }
    $vazEntry = [PSCustomObject][ordered]@{
        Path   = $defaultFont
        Name   = 'Vazirmatn[wght].woff2'
        Weight = '100 900'
        Style  = 'normal'
        Size   = (Get-Item -LiteralPath $defaultFont).Length
        Sha256 = (Get-FileSha256Hex -Path $defaultFont)
    }
    return [PSCustomObject]@{
        FontPreset     = 'vazirmatn'
        FontPath       = $defaultFont
        FontName       = 'Vazirmatn'
        FontDisplay    = 'وزیرمتن (Vazirmatn)'
        IsCustomFont   = $false
        IsVariable     = $true
        FontFiles      = @($vazEntry)
        FallbackNotice = $fallbackNotice
    }
}

function Resolve-EffectiveCodeFontPayload {
    param(
        [Parameter(Mandatory = $true)][string]$PayloadDir,
        [Parameter(Mandatory = $true)][object]$Settings
    )
    $ccfPath = if ($null -ne $Settings.PSObject.Properties['customCodeFontPath'] -and $Settings.customCodeFontPath) { [string]$Settings.customCodeFontPath } else { '' }
    $ccfName = if ($null -ne $Settings.PSObject.Properties['customCodeFontName'] -and $Settings.customCodeFontName) { [string]$Settings.customCodeFontName } else { '' }
    $presetRaw = if ($null -ne $Settings.PSObject.Properties['codeFontPreset'] -and $Settings.codeFontPreset) { ([string]$Settings.codeFontPreset).Trim().ToLowerInvariant() } else { 'jetbrains' }

    if ($presetRaw -eq 'custom' -and $ccfPath -and (Test-Path -LiteralPath $ccfPath -PathType Leaf)) {
        $ext = [System.IO.Path]::GetExtension($ccfPath).ToLowerInvariant()
        if ($ext -eq '.woff2' -or $ext -eq '.ttf' -or $ext -eq '.otf' -or $ext -eq '.woff') {
            $name = if ($ccfName) { $ccfName } else { [System.IO.Path]::GetFileNameWithoutExtension($ccfPath) }
            $safeCssName = ($name -replace '"', '')
            $entry = [PSCustomObject][ordered]@{
                Path   = $ccfPath
                Name   = [System.IO.Path]::GetFileName($ccfPath)
                Weight = '100 900'
                Style  = 'normal'
                Size   = (Get-Item -LiteralPath $ccfPath).Length
                Sha256 = (Get-FileSha256Hex -Path $ccfPath)
            }
            return [PSCustomObject]@{
                CodeFontPreset   = 'custom'
                CodeFontName     = $safeCssName
                CodeFontCssStack = "`"$safeCssName`", `"ClaudeRTL-CodeFa`", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace"
                IsCustomCodeFont = $true
                CodeFontFiles    = @($entry)
            }
        }
    }

    if ($presetRaw -eq 'cascadia') {
        return [PSCustomObject]@{
            CodeFontPreset   = 'cascadia'
            CodeFontName     = 'Cascadia Code'
            CodeFontCssStack = '"Cascadia Code", "Cascadia Mono", "ClaudeRTL-CodeFa", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace'
            IsCustomCodeFont = $false
            CodeFontFiles    = @()
        }
    }

    if ($presetRaw -eq 'default') {
        return [PSCustomObject]@{
            CodeFontPreset   = 'default'
            CodeFontName     = ''
            CodeFontCssStack = 'ui-monospace, SFMono-Regular, Menlo, Monaco, "ClaudeRTL-CodeFa", Consolas, monospace'
            IsCustomCodeFont = $false
            CodeFontFiles    = @()
        }
    }

    $jbFile = Join-Path $PayloadDir 'fonts\code\JetBrainsMono[wght].woff2'
    if (Test-Path -LiteralPath $jbFile -PathType Leaf) {
        $jbEntry = [PSCustomObject][ordered]@{
            Path   = $jbFile
            Name   = 'JetBrainsMono[wght].woff2'
            Weight = '100 800'
            Style  = 'normal'
            Size   = (Get-Item -LiteralPath $jbFile).Length
            Sha256 = (Get-FileSha256Hex -Path $jbFile)
        }
        return [PSCustomObject]@{
            CodeFontPreset   = 'jetbrains'
            CodeFontName     = 'JetBrains Mono'
            CodeFontCssStack = '"JetBrains Mono", "ClaudeRTL-CodeFa", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace'
            IsCustomCodeFont = $false
            CodeFontFiles    = @($jbEntry)
        }
    }

    return [PSCustomObject]@{
        CodeFontPreset   = 'cascadia'
        CodeFontName     = 'Cascadia Code'
        CodeFontCssStack = '"Cascadia Code", "Cascadia Mono", "ClaudeRTL-CodeFa", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace'
        IsCustomCodeFont = $false
        CodeFontFiles    = @()
    }
}

function Assert-PathIsNotProtectedUserData {
    param([Parameter(Mandatory = $true)][string]$TargetPath)
    $resolved = [System.IO.Path]::GetFullPath($TargetPath).TrimEnd('\')
    $protectedRoots = @()
    if ($env:APPDATA) {
        $protectedRoots += [System.IO.Path]::GetFullPath((Join-Path $env:APPDATA 'Claude')).TrimEnd('\')
    }
    if ($env:LOCALAPPDATA) {
        $protectedRoots += [System.IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'Claude-Data')).TrimEnd('\')
        $protectedRoots += [System.IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'Claude-3p')).TrimEnd('\')
    }
    foreach ($root in $protectedRoots) {
        if ($resolved.Equals($root, [System.StringComparison]::OrdinalIgnoreCase) -or
            $resolved.StartsWith($root + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "SAFETY VIOLATION: Refusing to touch protected user data path: $resolved"
        }
    }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-FileSha256Hex {
    param([Parameter(Mandatory = $true)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-ClaudeInstallations {
    $results = @()

    # 1. MSIX / Microsoft Store package(s)
    $pkgs = @(Get-AppxPackage -Name '*Claude*' -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Claude' })
    foreach ($pkg in $pkgs) {
        $installLoc = $pkg.InstallLocation
        if (-not $installLoc -or -not (Test-Path -LiteralPath $installLoc)) { continue }
        $appDir = Join-Path $installLoc 'app'
        $resDir = Join-Path $appDir 'resources'
        $claudeExe = Join-Path $appDir 'claude.exe'
        $appAsar = Join-Path $resDir 'app.asar'
        $coworkExe = Join-Path $resDir 'cowork-svc.exe'
        $verFile = Join-Path $appDir 'version'
        $electronVer = if (Test-Path -LiteralPath $verFile) { ([System.IO.File]::ReadAllText($verFile)).Trim() } else { 'unknown' }

        $results += [PSCustomObject]@{
            Found             = $true
            InstallType       = 'MSIX'
            DisplayLabel      = "MSIX ($($pkg.Version)) - $($pkg.PackageFullName)"
            BackupKey         = $pkg.PackageFullName
            Name              = $pkg.Name
            PackageFullName   = $pkg.PackageFullName
            PackageFamilyName = $pkg.PackageFamilyName
            Version           = [string]$pkg.Version
            SignatureKind     = [string]$pkg.SignatureKind
            PackageStatus     = [string]$pkg.Status
            InstallLocation   = $installLoc
            AppDir            = $appDir
            ResourcesDir      = $resDir
            ClaudeExePath     = $claudeExe
            AppAsarPath       = $appAsar
            CoworkSvcExePath  = $coworkExe
            ElectronVersion   = $electronVer
            ClaudeExeExists   = (Test-Path -LiteralPath $claudeExe)
            AppAsarExists     = (Test-Path -LiteralPath $appAsar)
            CoworkSvcExists   = (Test-Path -LiteralPath $coworkExe)
            RequiresAdmin     = $true
        }
    }

    # 2. Standard Squirrel / EXE installation(s) in %LOCALAPPDATA%\AnthropicClaude
    $sqRoot = Join-Path $env:LOCALAPPDATA 'AnthropicClaude'
    if (Test-Path -LiteralPath $sqRoot) {
        $appDirs = @(Get-ChildItem -LiteralPath $sqRoot -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
            Sort-Object {
                $vStr = $_.Name -replace '^app-', ''
                try { [version]$vStr } catch { [version]'0.0.0.0' }
            } -Descending)

        foreach ($d in $appDirs) {
            $claudeExe = Join-Path $d.FullName 'claude.exe'
            if (-not (Test-Path -LiteralPath $claudeExe)) {
                $claudeExe = Join-Path $d.FullName 'Claude.exe'
            }
            $resDir = Join-Path $d.FullName 'resources'
            $appAsar = Join-Path $resDir 'app.asar'
            $coworkExe = Join-Path $resDir 'cowork-svc.exe'
            if ((Test-Path -LiteralPath $claudeExe) -and (Test-Path -LiteralPath $appAsar)) {
                $verStr = $d.Name -replace '^app-', ''
                $verFile = Join-Path $d.FullName 'version'
                $electronVer = if (Test-Path -LiteralPath $verFile) { ([System.IO.File]::ReadAllText($verFile)).Trim() } else { 'unknown' }
                $results += [PSCustomObject]@{
                    Found             = $true
                    InstallType       = 'EXE'
                    DisplayLabel      = "Standard EXE ($verStr) - $($d.FullName)"
                    BackupKey         = "Claude_EXE_$verStr"
                    Name              = 'Claude'
                    PackageFullName   = "Claude_EXE_$verStr"
                    PackageFamilyName = 'AnthropicClaude'
                    Version           = $verStr
                    SignatureKind     = 'StandardInstaller'
                    PackageStatus     = 'Ok'
                    InstallLocation   = $d.FullName
                    AppDir            = $d.FullName
                    ResourcesDir      = $resDir
                    ClaudeExePath     = $claudeExe
                    AppAsarPath       = $appAsar
                    CoworkSvcExePath  = $coworkExe
                    ElectronVersion   = $electronVer
                    ClaudeExeExists   = $true
                    AppAsarExists     = $true
                    CoworkSvcExists   = (Test-Path -LiteralPath $coworkExe)
                    RequiresAdmin     = $false
                }
            }
        }
    }

    return $results
}

function Get-ToolsAvailability {
    return [PSCustomObject]@{
        AsarEngineReady = [bool]('ClaudeRtl.AsarEngine' -as [type])
        TakeownFound    = [bool](Get-Command 'takeown.exe' -ErrorAction SilentlyContinue)
        IcaclsFound     = [bool](Get-Command 'icacls.exe' -ErrorAction SilentlyContinue)
        PsVersion       = $PSVersionTable.PSVersion.ToString()
    }
}

function Get-ClaudeProcessStatus {
    param([Parameter(Mandatory = $true)][string]$InstallLocation)
    $normLoc = [System.IO.Path]::GetFullPath($InstallLocation).TrimEnd('\').ToLowerInvariant()
    $claudeProcs = @()
    foreach ($p in (Get-Process -Name 'claude' -ErrorAction SilentlyContinue)) {
        $pPath = $null
        try { $pPath = $p.Path } catch {}
        $claudeProcs += [PSCustomObject]@{
            Name  = $p.ProcessName
            Id    = $p.Id
            Path  = $pPath
            InPkg = ($pPath -and $pPath.ToLowerInvariant().StartsWith($normLoc))
        }
    }
    $coworkProcs = @(Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue | Select-Object ProcessName, Id)
    $coworkSvc = Get-Service -Name 'CoworkVMService' -ErrorAction SilentlyContinue
    return [PSCustomObject]@{
        ClaudeProcesses     = @($claudeProcs)
        CoworkProcesses     = @($coworkProcs)
        CoworkServiceExists = [bool]($null -ne $coworkSvc)
        CoworkServiceStatus = if ($coworkSvc) { [string]$coworkSvc.Status } else { 'NotInstalled' }
    }
}

function Clear-ReadOnlyAttribute {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [string]$LogFile = ''
    )
    Assert-PathIsNotProtectedUserData -TargetPath $Path
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $attrs = [System.IO.File]::GetAttributes($Path)
    if (($attrs -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
        $newAttrs = $attrs -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        [System.IO.File]::SetAttributes($Path, $newAttrs)
        if ($LogFile) {
            Write-Log -Message "Cleared ReadOnly attribute on live file: $Path" -Level 'INFO' -LogFile $LogFile
        }
    }
}

function Get-LockingClaudeProcesses {
    param([string]$TargetPath)
    $found = New-Object System.Collections.Generic.List[string]
    if ('ClaudeRtl.LockInspector' -as [type]) {
        try {
            foreach ($entry in ([ClaudeRtl.LockInspector]::WhoIsLocking($TargetPath))) {
                if ($entry -and -not $found.Contains($entry)) { $null = $found.Add($entry) }
            }
        } catch {}
    }
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        $pPath = $null
        try { $pPath = $p.Path } catch {}
        if ($pPath -and ($pPath -like '*\WindowsApps\Claude_*' -or $p.ProcessName -like 'claude*' -or $p.ProcessName -like 'cowork*')) {
            $tag = "$($p.ProcessName) (PID $($p.Id) | $pPath)"
            if (-not $found.Contains($tag)) { $null = $found.Add($tag) }
        }
    }
    return @($found)
}

function Test-FileExclusiveWrite {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [int]$MaxRetries = 5,
        [int]$DelayMs = 400,
        [string]$LogFile = ''
    )
    Assert-PathIsNotProtectedUserData -TargetPath $Path
    if ($MaxRetries -lt 1) { $MaxRetries = 1 }

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        $parentDir = Split-Path -Parent $Path
        if (-not $parentDir -or -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            return [PSCustomObject]@{
                CanWrite         = $false
                ErrorKind        = 'DirectoryNotFound'
                ErrorMessage     = "Parent directory does not exist: '$parentDir'"
                LockingProcesses = @()
                Reason           = "Parent directory does not exist for '$Path'"
            }
        }
        $probePath = Join-Path $parentDir ('.rtl_probe_' + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.tmp')
        try {
            $fsProbe = [System.IO.File]::Open($probePath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            $fsProbe.Dispose()
            return [PSCustomObject]@{
                CanWrite         = $true
                ErrorKind        = 'MissingTarget'
                ErrorMessage     = ''
                LockingProcesses = @()
                Reason           = ''
            }
        } catch [System.UnauthorizedAccessException] {
            return [PSCustomObject]@{
                CanWrite         = $false
                ErrorKind        = 'UnauthorizedAccessException'
                ErrorMessage     = $_.Exception.Message
                LockingProcesses = @()
                Reason           = "Permission denied creating file in '$parentDir': $($_.Exception.Message)"
            }
        } catch {
            return [PSCustomObject]@{
                CanWrite         = $false
                ErrorKind        = $_.Exception.GetType().Name
                ErrorMessage     = $_.Exception.Message
                LockingProcesses = @()
                Reason           = "Cannot probe write access in '$parentDir': $($_.Exception.Message)"
            }
        } finally {
            if (Test-Path -LiteralPath $probePath -PathType Leaf) {
                Remove-Item -LiteralPath $probePath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    $lastKind = 'Unknown'
    $lastMsg = ''

    for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
        $fs = $null
        try {
            $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
            return [PSCustomObject]@{
                CanWrite         = $true
                ErrorKind        = 'None'
                ErrorMessage     = ''
                LockingProcesses = @()
                Reason           = ''
            }
        } catch [System.UnauthorizedAccessException] {
            $lastKind = 'UnauthorizedAccessException'
            $attrs = ''
            $owner = ''
            try { $attrs = [string][System.IO.File]::GetAttributes($Path) } catch {}
            try { $owner = [string](Get-Acl -LiteralPath $Path).Owner } catch {}
            $lastMsg = "$($_.Exception.Message) [Attributes=$attrs, Owner=$owner]"
            if ($LogFile) {
                Write-Log -Message "Access denied on '$Path' (attempt $attempt/$MaxRetries): $lastMsg" -Level 'WARN' -LogFile $LogFile
            }
            # No sleep-retry benefit if file is ReadOnly/ACL denied after first check unless transient
            break
        } catch [System.IO.IOException] {
            $lastKind = 'IOException'
            $lastMsg = $_.Exception.Message
            if ($attempt -lt $MaxRetries) {
                if ($LogFile) {
                    Write-Log -Message "File busy/locked on '$Path' (attempt $attempt/$MaxRetries, retrying in ${DelayMs}ms): $lastMsg" -Level 'WARN' -LogFile $LogFile
                }
                Start-Sleep -Milliseconds $DelayMs
            }
        } catch {
            $lastKind = $_.Exception.GetType().Name
            $lastMsg = $_.Exception.Message
            break
        } finally {
            if ($fs) { $fs.Dispose() }
        }
    }

    $lockers = @()
    if ($lastKind -eq 'IOException') {
        $lockers = @(Get-LockingClaudeProcesses -TargetPath $Path)
    }
    $lockerStr = if ($lockers.Count -gt 0) { " Locking process(es): $($lockers -join '; ')" } else { '' }
    $reason = if ($lastKind -eq 'UnauthorizedAccessException') {
        "Permission/ReadOnly denied on '$Path': $lastMsg"
    } else {
        "File '$Path' is locked by another process after $MaxRetries attempts ($lastKind): $lastMsg.$lockerStr"
    }
    if ($LogFile) {
        Write-Log -Message $reason -Level 'ERROR' -LogFile $LogFile
    }
    return [PSCustomObject]@{
        CanWrite         = $false
        ErrorKind        = $lastKind
        ErrorMessage     = $lastMsg
        LockingProcesses = $lockers
        Reason           = $reason
    }
}

function Test-FileLocked {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [int]$MaxRetries = 5,
        [int]$DelayMs = 400,
        [string]$LogFile = ''
    )
    $res = Test-FileExclusiveWrite -Path $Path -MaxRetries $MaxRetries -DelayMs $DelayMs -LogFile $LogFile
    return [PSCustomObject]@{
        IsLocked         = (-not $res.CanWrite)
        CanWrite         = $res.CanWrite
        ErrorKind        = $res.ErrorKind
        ErrorMessage     = $res.ErrorMessage
        LockingProcesses = $res.LockingProcesses
        Reason           = $res.Reason
    }
}

function Stop-ClaudeProcessesCleanly {
    param(
        [Parameter(Mandatory = $true)][string]$InstallLocation,
        [string]$LogFile = ''
    )
    $status = Get-ClaudeProcessStatus -InstallLocation $InstallLocation
    $procs = @($status.ClaudeProcesses)
    if ($procs.Count -eq 0) {
        Write-Log -Message 'No running claude.exe processes detected.' -Level 'INFO' -LogFile $LogFile
        return
    }

    Write-Log -Message "Found $($procs.Count) running claude.exe process(es); attempting graceful close..." -Level 'WARN' -LogFile $LogFile
    foreach ($cp in $procs) {
        $proc = Get-Process -Id $cp.Id -ErrorAction SilentlyContinue
        if ($proc -and $proc.MainWindowHandle -ne [IntPtr]::Zero) {
            $null = $proc.CloseMainWindow()
        }
    }

    $deadline = (Get-Date).AddSeconds(4)
    while ((Get-Date) -lt $deadline) {
        $left = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
        if ($left.Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }

    $remaining = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
    if ($remaining.Count -gt 0) {
        Write-Log -Message "Force-stopping $($remaining.Count) remaining claude.exe process(es)..." -Level 'WARN' -LogFile $LogFile
        foreach ($proc in $remaining) {
            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 600
    }

    $stillAlive = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue)
    if ($stillAlive.Count -gt 0) {
        throw "Failed to stop all claude.exe processes (remaining PIDs: $(($stillAlive | ForEach-Object { $_.Id }) -join ', ')). Aborting safely."
    }
    Write-Log -Message 'All claude.exe processes stopped cleanly.' -Level 'OK' -LogFile $LogFile
}

function Stop-CoworkServiceCleanly {
    param(
        [string]$CoworkSvcExePath = '',
        [string]$LogFile = ''
    )
    $svc = Get-Service -Name 'CoworkVMService' -ErrorAction SilentlyContinue
    if (-not $svc) {
        return $false
    }
    $wasRunning = ($svc.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running)
    if ($svc.Status -ne [System.ServiceProcess.ServiceControllerStatus]::Stopped) {
        Write-Log -Message 'Stopping CoworkVMService cleanly...' -Level 'INFO' -LogFile $LogFile
        Stop-Service -Name 'CoworkVMService' -Force -ErrorAction Stop
        $svc.WaitForStatus([System.ServiceProcess.ServiceControllerStatus]::Stopped, (New-TimeSpan -Seconds 15))
    }

    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $deadline) {
        $procs = @(Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue)
        if ($procs.Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    $left = @(Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue)
    if ($left.Count -gt 0) {
        foreach ($p in $left) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Milliseconds 500
    }
    if (@(Get-Process -Name 'cowork-svc' -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'cowork-svc.exe did not exit cleanly after stopping CoworkVMService.'
    }

    # Wait up to 10 x 500ms for Windows kernel / AV / service image handles on cowork-svc.exe to release
    if ($CoworkSvcExePath -and (Test-Path -LiteralPath $CoworkSvcExePath -PathType Leaf)) {
        for ($try = 1; $try -le 10; $try++) {
            $rmLockers = @()
            if ('ClaudeRtl.LockInspector' -as [type]) {
                try { $rmLockers = @([ClaudeRtl.LockInspector]::WhoIsLocking($CoworkSvcExePath)) } catch {}
            }
            $handleBusy = $false
            if ($rmLockers.Count -gt 0) {
                $handleBusy = $true
            } else {
                $fsTest = $null
                try {
                    $fsTest = [System.IO.File]::Open($CoworkSvcExePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
                } catch [System.UnauthorizedAccessException] {
                    # Expected prior to Grant-AdminWriteAccess when SYSTEM owns the file; not an active process lock
                    $handleBusy = $false
                } catch [System.IO.IOException] {
                    $handleBusy = $true
                } finally {
                    if ($fsTest) { $fsTest.Dispose() }
                }
            }
            if (-not $handleBusy) {
                break
            }
            $lockerNote = if ($rmLockers.Count -gt 0) { " Locking: $($rmLockers -join '; ')" } else { '' }
            if ($try -eq 10) {
                throw "cowork-svc.exe handle remained locked after stopping CoworkVMService.$lockerNote"
            }
            if ($LogFile) {
                Write-Log -Message "Waiting for cowork-svc.exe handle release ($try/10)...$lockerNote" -Level 'WARN' -LogFile $LogFile
            }
            Start-Sleep -Milliseconds 500
        }
    }

    Write-Log -Message 'CoworkVMService stopped and cowork-svc.exe handle released cleanly.' -Level 'OK' -LogFile $LogFile
    return $wasRunning
}

function Copy-FileWithRetry {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination,
        [string]$ExpectedSha256 = '',
        [switch]$AllowEmptySource,
        [int]$MaxRetries = 8,
        [int]$DelayMs = 400,
        [string]$LogFile = ''
    )
    Assert-PathIsNotProtectedUserData -TargetPath $Destination
    if ($MaxRetries -lt 1) { $MaxRetries = 1 }

    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) {
        throw "Source file does not exist: '$Source'"
    }
    $srcItem = Get-Item -LiteralPath $Source -ErrorAction Stop
    if (-not $AllowEmptySource -and $srcItem.Length -le 0) {
        throw "Refusing to copy empty (0-byte) source file '$Source' to '$Destination'."
    }
    $srcSha = Get-FileSha256Hex -Path $Source
    if ($ExpectedSha256 -and ($srcSha -ne $ExpectedSha256.ToLowerInvariant())) {
        throw "Source SHA-256 mismatch for '$Source': expected $ExpectedSha256, got $srcSha"
    }

    $destDir = Split-Path -Parent $Destination
    if (-not $destDir) { throw "Invalid destination path '$Destination'" }
    if (-not (Test-Path -LiteralPath $destDir -PathType Container)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }
    $destLeaf = Split-Path -Leaf $Destination
    $tag = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $tmpDest = Join-Path $destDir "$destLeaf.$tag.rtl.tmp"
    $bakOld  = Join-Path $destDir "$destLeaf.$tag.rtl.old"

    try {
        # Step 1: Write completely to a sibling temp file and verify bytes + SHA-256 before touching Destination.
        $srcStream = $null
        $dstStream = $null
        try {
            $srcStream = [System.IO.File]::Open($Source, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $dstStream = [System.IO.File]::Open($tmpDest, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            $srcStream.CopyTo($dstStream)
            $dstStream.Flush($true)
        } finally {
            if ($dstStream) { $dstStream.Dispose() }
            if ($srcStream) { $srcStream.Dispose() }
        }
        Clear-ReadOnlyAttribute -Path $tmpDest

        $tmpItem = Get-Item -LiteralPath $tmpDest -ErrorAction Stop
        if ($tmpItem.Length -ne $srcItem.Length) {
            throw "Atomic temp file size mismatch for '$tmpDest': expected $($srcItem.Length) bytes, got $($tmpItem.Length)."
        }
        $tmpSha = Get-FileSha256Hex -Path $tmpDest
        if ($tmpSha -ne $srcSha) {
            throw "Atomic temp file SHA-256 mismatch for '$tmpDest': expected $srcSha, got $tmpSha."
        }

        # Step 2: Atomically replace (or move into place if missing) with transient-lock retry.
        for ($attempt = 1; $attempt -le $MaxRetries; $attempt++) {
            try {
                if (Test-Path -LiteralPath $Destination -PathType Leaf) {
                    Clear-ReadOnlyAttribute -Path $Destination
                    [System.IO.File]::Replace($tmpDest, $Destination, $bakOld, $true)
                } else {
                    [System.IO.File]::Move($tmpDest, $Destination)
                }
                $finalSha = Get-FileSha256Hex -Path $Destination
                if ($finalSha -ne $srcSha) {
                    if ((Test-Path -LiteralPath $bakOld -PathType Leaf) -and -not (Test-Path -LiteralPath $Destination -PathType Leaf)) {
                        try { [System.IO.File]::Move($bakOld, $Destination) } catch {}
                    }
                    throw "Post-replace SHA-256 verification failed for '$Destination': expected $srcSha, got $finalSha"
                }
                if (Test-Path -LiteralPath $bakOld -PathType Leaf) {
                    Clear-ReadOnlyAttribute -Path $bakOld
                    Remove-Item -LiteralPath $bakOld -Force -ErrorAction SilentlyContinue
                }
                return
            } catch [System.IO.IOException] {
                $lockers = @(Get-LockingClaudeProcesses -TargetPath $Destination)
                $lockerMsg = if ($lockers.Count -gt 0) { " Locking: $($lockers -join '; ')" } else { '' }
                if ($attempt -ge $MaxRetries) {
                    throw "Failed atomic replace from '$Source' to '$Destination' after $MaxRetries attempts: $($_.Exception.Message).$lockerMsg"
                }
                if ($LogFile) {
                    Write-Log -Message "Transient file lock during atomic replace on '$Destination' (attempt $attempt/$MaxRetries, retrying in ${DelayMs}ms)...$lockerMsg" -Level 'WARN' -LogFile $LogFile
                }
                Start-Sleep -Milliseconds $DelayMs
            }
        }
    } finally {
        if (Test-Path -LiteralPath $tmpDest -PathType Leaf) {
            try { Clear-ReadOnlyAttribute -Path $tmpDest } catch {}
            Remove-Item -LiteralPath $tmpDest -Force -ErrorAction SilentlyContinue
        }
        if ((Test-Path -LiteralPath $bakOld -PathType Leaf) -and (Test-Path -LiteralPath $Destination -PathType Leaf)) {
            $dstLenNow = 0
            try { $dstLenNow = (Get-Item -LiteralPath $Destination -ErrorAction SilentlyContinue).Length } catch {}
            if ($dstLenNow -gt 0 -or $AllowEmptySource) {
                try { Clear-ReadOnlyAttribute -Path $bakOld } catch {}
                Remove-Item -LiteralPath $bakOld -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

function Start-CoworkServiceIfNeeded {
    param(
        [bool]$ShouldStart,
        [string]$LogFile = ''
    )
    if (-not $ShouldStart) { return }
    $svc = Get-Service -Name 'CoworkVMService' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne [System.ServiceProcess.ServiceControllerStatus]::Running) {
        Write-Log -Message 'Starting CoworkVMService...' -Level 'INFO' -LogFile $LogFile
        Start-Service -Name 'CoworkVMService' -ErrorAction Stop
        $svc.WaitForStatus([System.ServiceProcess.ServiceControllerStatus]::Running, (New-TimeSpan -Seconds 15))
        Write-Log -Message 'CoworkVMService is Running.' -Level 'OK' -LogFile $LogFile
    }
}

function Start-ClaudeDesktopApp {
    param([Parameter(Mandatory = $true)][object]$PkgInfo)
    if ($PkgInfo.InstallType -eq 'MSIX') {
        $appUri = "shell:AppsFolder\$($PkgInfo.PackageFamilyName)!Claude"
        Start-Process -FilePath 'explorer.exe' -ArgumentList $appUri
    } else {
        Start-Process -FilePath $PkgInfo.ClaudeExePath
    }
}

function Enable-WindowsPrivileges {
    if (-not ('ClaudeRtl.PrivilegeHelper' -as [type])) {
        $csharp = @"
using System;
using System.Runtime.InteropServices;

namespace ClaudeRtl {
    public static class PrivilegeHelper {
        [DllImport("advapi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool OpenProcessToken(IntPtr ProcessHandle, uint DesiredAccess, out IntPtr TokenHandle);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool LookupPrivilegeValue(string lpSystemName, string lpName, out LUID lpLuid);

        [DllImport("advapi32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool AdjustTokenPrivileges(IntPtr TokenHandle, bool DisableAllPrivileges, ref TOKEN_PRIVILEGES NewState, uint BufferLength, IntPtr PreviousState, IntPtr ReturnLength);

        [DllImport("kernel32.dll", ExactSpelling = true, SetLastError = true)]
        private static extern bool CloseHandle(IntPtr hObject);

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct LUID {
            public uint LowPart;
            public int HighPart;
        }

        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        private struct TOKEN_PRIVILEGES {
            public int PrivilegeCount;
            public LUID Luid;
            public int Attributes;
        }

        private const uint TOKEN_ADJUST_PRIVILEGES = 0x0020;
        private const uint TOKEN_QUERY = 0x0008;
        private const int SE_PRIVILEGE_ENABLED = 0x00000002;

        public static bool EnablePrivilege(string name) {
            IntPtr hToken = IntPtr.Zero;
            try {
                IntPtr hProc = System.Diagnostics.Process.GetCurrentProcess().Handle;
                if (!OpenProcessToken(hProc, TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, out hToken)) return false;
                LUID luid;
                if (!LookupPrivilegeValue(null, name, out luid)) return false;
                TOKEN_PRIVILEGES tp = new TOKEN_PRIVILEGES {
                    PrivilegeCount = 1,
                    Luid = luid,
                    Attributes = SE_PRIVILEGE_ENABLED
                };
                if (!AdjustTokenPrivileges(hToken, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) return false;
                return Marshal.GetLastWin32Error() == 0;
            } finally {
                if (hToken != IntPtr.Zero) CloseHandle(hToken);
            }
        }
    }
}
"@
        Add-Type -TypeDefinition $csharp -Language CSharp
    }

    foreach ($priv in @('SeTakeOwnershipPrivilege', 'SeRestorePrivilege')) {
        $ok = [ClaudeRtl.PrivilegeHelper]::EnablePrivilege($priv)
        if (-not $ok) {
            throw "Failed to enable Windows privilege '$priv'. Ensure you are running as Administrator."
        }
    }
    $null = [ClaudeRtl.PrivilegeHelper]::EnablePrivilege('SeBackupPrivilege')
}

function Get-AclSnapshot {
    param([Parameter(Mandatory = $true)][string[]]$Paths)
    $items = @()
    foreach ($p in $Paths) {
        if (-not (Test-Path -LiteralPath $p)) {
            throw "ACL snapshot target missing: $p"
        }
        $acl = Get-Acl -LiteralPath $p
        $items += [PSCustomObject]@{
            path        = $p
            isContainer = (Test-Path -LiteralPath $p -PathType Container)
            owner       = [string]$acl.Owner
            sddl        = [string]$acl.Sddl
        }
    }
    return $items
}

function Grant-AdminWriteAccess {
    param(
        [Parameter(Mandatory = $true)][string[]]$Paths,
        [string]$LogFile = ''
    )
    Enable-WindowsPrivileges
    foreach ($p in $Paths) {
        Assert-PathIsNotProtectedUserData -TargetPath $p
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $acl = Get-Acl -LiteralPath $p
        $needsChange = $false
        $adminRule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            'BUILTIN\Administrators',
            [System.Security.AccessControl.FileSystemRights]::FullControl,
            $(if (Test-Path -LiteralPath $p -PathType Container) {
                [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
            } else {
                [System.Security.AccessControl.InheritanceFlags]::None
            }),
            [System.Security.AccessControl.PropagationFlags]::None,
            [System.Security.AccessControl.AccessControlType]::Allow
        )

        $hasFull = $false
        foreach ($r in $acl.Access) {
            if ($r.IdentityReference.Value -eq 'BUILTIN\Administrators' -and
                $r.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow -and
                (($r.FileSystemRights -band [System.Security.AccessControl.FileSystemRights]::FullControl) -eq [System.Security.AccessControl.FileSystemRights]::FullControl)) {
                $hasFull = $true
                break
            }
        }

        if ($acl.Owner -ne 'BUILTIN\Administrators' -or -not $hasFull) {
            $needsChange = $true
        }

        if ($needsChange) {
            Write-Log -Message "Acquiring Administrator ownership & FullControl on: $p" -Level 'INFO' -LogFile $LogFile
            & takeown.exe /F "$p" /A | Out-Null
            if ($LASTEXITCODE -ne 0) {
                throw "takeown.exe failed for '$p' with exit code $LASTEXITCODE"
            }
            $newAcl = Get-Acl -LiteralPath $p
            $newAcl.SetAccessRule($adminRule)
            Set-Acl -LiteralPath $p -AclObject $newAcl
        }
    }
}

function Restore-AclAndOwnerSnapshot {
    param(
        [Parameter(Mandatory = $true)][object[]]$Snapshot,
        [string]$LogFile = ''
    )
    Enable-WindowsPrivileges

    $ordered = @($Snapshot | Sort-Object @{ Expression = { $_.isContainer }; Ascending = $true }, @{ Expression = { $_.path.Length }; Descending = $true })

    foreach ($entry in $ordered) {
        $p = [string]$entry.path
        Assert-PathIsNotProtectedUserData -TargetPath $p
        if (-not (Test-Path -LiteralPath $p)) {
            throw "Cannot restore ACL/Owner; path missing: $p"
        }

        $curAcl = Get-Acl -LiteralPath $p
        if ($curAcl.Owner -eq [string]$entry.owner -and $curAcl.Sddl -eq [string]$entry.sddl) {
            Write-Log -Message "Owner & ACL already match snapshot on: $p" -Level 'INFO' -LogFile $LogFile
            continue
        }

        if ($entry.isContainer) {
            $sec = [System.IO.Directory]::GetAccessControl($p, [System.Security.AccessControl.AccessControlSections]::Access)
            $sec.SetSecurityDescriptorSddlForm([string]$entry.sddl, [System.Security.AccessControl.AccessControlSections]::Access)
            [System.IO.Directory]::SetAccessControl($p, $sec)

            $ownerSec = [System.IO.Directory]::GetAccessControl($p, [System.Security.AccessControl.AccessControlSections]::Owner)
            $ownerSec.SetOwner((New-Object System.Security.Principal.NTAccount([string]$entry.owner)))
            [System.IO.Directory]::SetAccessControl($p, $ownerSec)
        } else {
            $sec = [System.IO.File]::GetAccessControl($p, [System.Security.AccessControl.AccessControlSections]::Access)
            $sec.SetSecurityDescriptorSddlForm([string]$entry.sddl, [System.Security.AccessControl.AccessControlSections]::Access)
            [System.IO.File]::SetAccessControl($p, $sec)

            $ownerSec = [System.IO.File]::GetAccessControl($p, [System.Security.AccessControl.AccessControlSections]::Owner)
            $ownerSec.SetOwner((New-Object System.Security.Principal.NTAccount([string]$entry.owner)))
            [System.IO.File]::SetAccessControl($p, $ownerSec)
        }

        $verifyAcl = Get-Acl -LiteralPath $p
        if ($verifyAcl.Owner -ne [string]$entry.owner) {
            throw "Owner verification failed for '$p': expected '$($entry.owner)', got '$($verifyAcl.Owner)'"
        }
        Write-Log -Message "Restored exact Owner ('$($verifyAcl.Owner)') and ACL on: $p" -Level 'OK' -LogFile $LogFile
    }
}
