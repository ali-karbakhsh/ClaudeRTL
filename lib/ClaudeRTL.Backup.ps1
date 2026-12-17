#requires -Version 5.1
Set-StrictMode -Version Latest

function Test-IsAlreadyPatched {
    param(
        [Parameter(Mandatory = $true)][string]$AppAsarPath,
        [Parameter(Mandatory = $true)][string]$ClaudeExePath,
        [string]$CoworkSvcExePath = ''
    )
    $insp = [ClaudeRtl.AsarEngine]::Inspect($AppAsarPath, $ClaudeExePath)
    $inspectOk = [bool]$insp.Ok
    $inspectErr = if ($inspectOk) { '' } else { [string]$insp.Error }

    $sig = $null
    if (Test-Path -LiteralPath $ClaudeExePath -PathType Leaf) {
        $sig = Get-AuthenticodeSignature -LiteralPath $ClaudeExePath
    }
    $signerSubject = if ($sig -and $sig.SignerCertificate) { [string]$sig.SignerCertificate.Subject } else { '' }
    $isSelfSigned = $signerSubject -like '*CN=ClaudeRTL-LocalSigner*'

    $coworkSigStatus = 'NotPresent'
    $coworkSignerSub = ''
    $coworkSelfSigned = $false
    if ($CoworkSvcExePath -and (Test-Path -LiteralPath $CoworkSvcExePath)) {
        $csig = Get-AuthenticodeSignature -LiteralPath $CoworkSvcExePath
        $coworkSigStatus = if ($csig) { [string]$csig.Status } else { 'Unknown' }
        $coworkSignerSub = if ($csig -and $csig.SignerCertificate) { [string]$csig.SignerCertificate.Subject } else { '' }
        $coworkSelfSigned = $coworkSignerSub -like '*CN=ClaudeRTL-LocalSigner*'
    }

    return [PSCustomObject]@{
        InspectOk             = $inspectOk
        InspectError          = $inspectErr
        IsCorruptOrEmpty      = (-not $inspectOk)
        IsPatched             = ([bool]$insp.HasPatchMarker -or $isSelfSigned)
        HasAsarMarker         = [bool]$insp.HasPatchMarker
        IsSelfSigned          = $isSelfSigned
        SignatureStatus       = if ($sig) { [string]$sig.Status } else { 'Unknown' }
        SignerSubject         = $signerSubject
        SignerThumbprint      = if ($sig -and $sig.SignerCertificate) { [string]$sig.SignerCertificate.Thumbprint } else { '' }
        CoworkSignatureStatus = $coworkSigStatus
        CoworkSignerSubject   = $coworkSignerSub
        CoworkSelfSigned      = $coworkSelfSigned
        Inspection            = $insp
    }
}

function Resolve-BackupDirectoryForInstall {
    param(
        [Parameter(Mandatory = $true)][string]$BackupsRoot,
        [Parameter(Mandatory = $true)][object]$PkgInfo,
        [Parameter(Mandatory = $true)][string]$LiveAsarSha256,
        [Parameter(Mandatory = $true)][string]$LiveExeSha256,
        [Parameter(Mandatory = $true)][bool]$IsCurrentlyPatched,
        [bool]$IsCorruptOrEmpty = $false
    )
    $baseDir = Join-Path $BackupsRoot $PkgInfo.BackupKey
    $manifestPath = Join-Path $baseDir 'manifest.sha256.json'

    if (-not (Test-Path -LiteralPath $manifestPath)) {
        if ($IsCorruptOrEmpty) {
            $latest = Get-LatestBackupForPackage -BackupsRoot $BackupsRoot -BackupKey $PkgInfo.BackupKey
            if ($latest) { return $latest }
        }
        return $baseDir
    }

    if ($IsCurrentlyPatched -or $IsCorruptOrEmpty) {
        return $baseDir
    }

    $manifest = Read-Utf8Json -Path $manifestPath
    if ($manifest.files.'app.asar'.sha256 -eq $LiveAsarSha256 -and
        $manifest.files.'claude.exe'.sha256 -eq $LiveExeSha256) {
        return $baseDir
    }

    $tag = if ($LiveAsarSha256.Length -ge 8) { $LiveAsarSha256.Substring(0, 8) } else { 'unknown' }
    return (Join-Path $BackupsRoot "$($PkgInfo.BackupKey)_$tag")
}

function Test-BackupIntegrity {
    param([Parameter(Mandatory = $true)][string]$BackupDir)
    $manifestPath = Join-Path $BackupDir 'manifest.sha256.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) {
        return [PSCustomObject]@{ Exists = $false; Valid = $false; Reason = 'manifest.sha256.json not found'; Manifest = $null; HasCoworkBackup = $false }
    }

    $manifest = Read-Utf8Json -Path $manifestPath
    $asarOrig = Join-Path $BackupDir $manifest.files.'app.asar'.backupFile
    $exeOrig  = Join-Path $BackupDir $manifest.files.'claude.exe'.backupFile

    if (-not (Test-Path -LiteralPath $asarOrig) -or -not (Test-Path -LiteralPath $exeOrig)) {
        return [PSCustomObject]@{ Exists = $true; Valid = $false; Reason = 'Backup .orig files missing'; Manifest = $manifest; HasCoworkBackup = $false }
    }

    $asarHash = Get-FileSha256Hex -Path $asarOrig
    $exeHash  = Get-FileSha256Hex -Path $exeOrig

    if ($asarHash -ne $manifest.files.'app.asar'.sha256) {
        return [PSCustomObject]@{ Exists = $true; Valid = $false; Reason = "app.asar.orig SHA-256 mismatch ($asarHash != $($manifest.files.'app.asar'.sha256))"; Manifest = $manifest; HasCoworkBackup = $false }
    }
    if ($exeHash -ne $manifest.files.'claude.exe'.sha256) {
        return [PSCustomObject]@{ Exists = $true; Valid = $false; Reason = "claude.exe.orig SHA-256 mismatch ($exeHash != $($manifest.files.'claude.exe'.sha256))"; Manifest = $manifest; HasCoworkBackup = $false }
    }

    $hasCowork = $false
    $coworkOrig = $null
    if ($null -ne $manifest.files.PSObject.Properties['cowork-svc.exe']) {
        $hasCowork = $true
        $coworkMeta = $manifest.files.'cowork-svc.exe'
        $coworkOrig = Join-Path $BackupDir $coworkMeta.backupFile
        if (-not (Test-Path -LiteralPath $coworkOrig)) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Reason = 'cowork-svc.exe.orig missing'; Manifest = $manifest; HasCoworkBackup = $true }
        }
        $cwHash = Get-FileSha256Hex -Path $coworkOrig
        if ($cwHash -ne $coworkMeta.sha256) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Reason = "cowork-svc.exe.orig SHA-256 mismatch ($cwHash != $($coworkMeta.sha256))"; Manifest = $manifest; HasCoworkBackup = $true }
        }
    }

    return [PSCustomObject]@{
        Exists          = $true
        Valid           = $true
        Reason          = 'Verified'
        Manifest        = $manifest
        ManifestPath    = $manifestPath
        AsarOrigPath    = $asarOrig
        ExeOrigPath     = $exeOrig
        HasCoworkBackup = $hasCowork
        CoworkOrigPath  = $coworkOrig
    }
}

function New-VerifiedImmutableBackup {
    param(
        [Parameter(Mandatory = $true)][object]$PkgInfo,
        [Parameter(Mandatory = $true)][string]$BackupDir,
        [Parameter(Mandatory = $true)][object]$PatchState,
        [string]$LogFile = ''
    )

    $manifestPath = Join-Path $BackupDir 'manifest.sha256.json'

    if (-not $PatchState.InspectOk) {
        $existing = Test-BackupIntegrity -BackupDir $BackupDir
        if ($existing.Valid) {
            Write-Log -Message "Live app.asar appears corrupt or empty ($($PatchState.InspectError)); protecting existing verified original backup at '$BackupDir'." -Level 'WARN' -LogFile $LogFile
            return $existing
        }
        throw "SAFETY ABORT: Live app.asar is corrupt or empty ($($PatchState.InspectError)), and no valid backup exists at '$BackupDir'. Refusing to back up a damaged file!"
    }

    if ($PatchState.IsPatched) {
        $existing = Test-BackupIntegrity -BackupDir $BackupDir
        if (-not $existing.Valid) {
            throw "SAFETY ABORT: Claude Desktop appears ALREADY PATCHED, and no valid clean backup exists at '$BackupDir' ($($existing.Reason)). Refusing to overwrite backup with patched files!"
        }
        Write-Log -Message "Patch marker detected; protecting immutable original backup at '$BackupDir'." -Level 'OK' -LogFile $LogFile
        return $existing
    }

    if (Test-Path -LiteralPath $manifestPath) {
        $existing = Test-BackupIntegrity -BackupDir $BackupDir
        $liveAsarHash = Get-FileSha256Hex -Path $PkgInfo.AppAsarPath
        $liveExeHash  = Get-FileSha256Hex -Path $PkgInfo.ClaudeExePath
        if ($existing.Valid -and
            $existing.Manifest.files.'app.asar'.sha256 -eq $liveAsarHash -and
            $existing.Manifest.files.'claude.exe'.sha256 -eq $liveExeHash) {
            Write-Log -Message "Verified existing immutable backup at '$BackupDir' matches live original files." -Level 'OK' -LogFile $LogFile
            return $existing
        }
        if (-not $existing.Valid) {
            throw "Existing backup at '$BackupDir' failed verification ($($existing.Reason)). Refusing to proceed automatically."
        }
    }

    if (-not (Test-Path -LiteralPath $BackupDir)) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    }

    Write-Log -Message "Creating verified immutable backup in '$BackupDir'..." -Level 'INFO' -LogFile $LogFile

    $aclPaths = @(
        $PkgInfo.AppDir,
        $PkgInfo.ResourcesDir,
        $PkgInfo.ClaudeExePath,
        $PkgInfo.AppAsarPath
    )
    if ($PkgInfo.CoworkSvcExists -and -not $PatchState.CoworkSelfSigned) {
        $aclPaths += $PkgInfo.CoworkSvcExePath
    }
    $aclSnapshot = @(Get-AclSnapshot -Paths $aclPaths)

    $icaclsBackupPath = Join-Path $BackupDir 'acl-backup.txt'
    & icacls.exe "$($PkgInfo.AppDir)" /save "$icaclsBackupPath" /C /Q | Out-Null

    $liveAsarSha = Get-FileSha256Hex -Path $PkgInfo.AppAsarPath
    $liveExeSha  = Get-FileSha256Hex -Path $PkgInfo.ClaudeExePath
    $liveAsarLen = (Get-Item -LiteralPath $PkgInfo.AppAsarPath).Length
    $liveExeLen  = (Get-Item -LiteralPath $PkgInfo.ClaudeExePath).Length
    if ($liveAsarLen -le 0 -or $liveExeLen -le 0) {
        throw "SAFETY ABORT: Live target file is 0 bytes (app.asar=$liveAsarLen, claude.exe=$liveExeLen). Refusing to create a backup of empty files."
    }

    $asarOrig = Join-Path $BackupDir 'app.asar.orig'
    $exeOrig  = Join-Path $BackupDir 'claude.exe.orig'

    Copy-FileWithRetry -Source $PkgInfo.AppAsarPath -Destination $asarOrig -ExpectedSha256 $liveAsarSha -LogFile $LogFile
    Copy-FileWithRetry -Source $PkgInfo.ClaudeExePath -Destination $exeOrig -ExpectedSha256 $liveExeSha -LogFile $LogFile

    $bakAsarSha = Get-FileSha256Hex -Path $asarOrig
    $bakExeSha  = Get-FileSha256Hex -Path $exeOrig

    if ($bakAsarSha -ne $liveAsarSha -or $bakExeSha -ne $liveExeSha) {
        Remove-Item -LiteralPath $asarOrig -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $exeOrig -Force -ErrorAction SilentlyContinue
        throw 'CRITICAL: Backup SHA-256 verification failed! Aborting with zero modifications.'
    }

    $filesMap = [ordered]@{
        'app.asar'   = [ordered]@{
            targetPath       = $PkgInfo.AppAsarPath
            backupFile       = 'app.asar.orig'
            sha256           = $liveAsarSha
            bytes            = $liveAsarLen
            asarHeaderSha256 = $PatchState.Inspection.AsarHeaderSha256
        }
        'claude.exe' = [ordered]@{
            targetPath            = $PkgInfo.ClaudeExePath
            backupFile            = 'claude.exe.orig'
            sha256                = $liveExeSha
            bytes                 = $liveExeLen
            originalSignerSubject = $PatchState.SignerSubject
            originalThumbprint    = $PatchState.SignerThumbprint
        }
    }

    $readOnlyFiles = @($asarOrig, $exeOrig, $manifestPath)

    if ($PkgInfo.CoworkSvcExists -and -not $PatchState.CoworkSelfSigned) {
        $liveCwSha = Get-FileSha256Hex -Path $PkgInfo.CoworkSvcExePath
        $liveCwLen = (Get-Item -LiteralPath $PkgInfo.CoworkSvcExePath).Length
        $cwOrig    = Join-Path $BackupDir 'cowork-svc.exe.orig'
        Copy-FileWithRetry -Source $PkgInfo.CoworkSvcExePath -Destination $cwOrig -ExpectedSha256 $liveCwSha -LogFile $LogFile
        $bakCwSha  = Get-FileSha256Hex -Path $cwOrig
        if ($bakCwSha -ne $liveCwSha) {
            Remove-Item -LiteralPath $cwOrig -Force -ErrorAction SilentlyContinue
            throw 'CRITICAL: cowork-svc.exe backup SHA-256 verification failed!'
        }
        $cwSig = Get-AuthenticodeSignature -LiteralPath $PkgInfo.CoworkSvcExePath
        $filesMap['cowork-svc.exe'] = [ordered]@{
            targetPath            = $PkgInfo.CoworkSvcExePath
            backupFile            = 'cowork-svc.exe.orig'
            sha256                = $liveCwSha
            bytes                 = $liveCwLen
            originalSignerSubject = if ($cwSig -and $cwSig.SignerCertificate) { [string]$cwSig.SignerCertificate.Subject } else { '' }
            originalThumbprint    = if ($cwSig -and $cwSig.SignerCertificate) { [string]$cwSig.SignerCertificate.Thumbprint } else { '' }
        }
        $readOnlyFiles += $cwOrig
    }

    $manifestObj = [ordered]@{
        schemaVersion    = 2
        createdAt        = (Get-Date).ToString('o')
        installType      = $PkgInfo.InstallType
        packageFullName  = $PkgInfo.PackageFullName
        packageFamily    = $PkgInfo.PackageFamilyName
        packageVersion   = $PkgInfo.Version
        electronVersion  = $PkgInfo.ElectronVersion
        installLocation  = $PkgInfo.InstallLocation
        signatureKind    = $PkgInfo.SignatureKind
        files            = $filesMap
        acls             = $aclSnapshot
        icaclsBackupFile = 'acl-backup.txt'
    }

    $manifestJson = $manifestObj | ConvertTo-Json -Depth 10
    Write-Utf8NoBomText -Path $manifestPath -Content $manifestJson

    foreach ($f in $readOnlyFiles) {
        Set-ItemProperty -LiteralPath $f -Name IsReadOnly -Value $true
    }

    $verified = Test-BackupIntegrity -BackupDir $BackupDir
    if (-not $verified.Valid) {
        throw "Post-write backup validation failed: $($verified.Reason)"
    }
    Write-Log -Message "Backup created & SHA-256 verified (app.asar=$liveAsarSha, claude.exe=$liveExeSha)." -Level 'OK' -LogFile $LogFile
    return $verified
}

function Add-CoworkSvcToExistingBackup {
    param(
        [Parameter(Mandatory = $true)][object]$PkgInfo,
        [Parameter(Mandatory = $true)][object]$BackupInfo,
        [string]$LogFile = ''
    )
    if (-not $PkgInfo.CoworkSvcExists) { return $BackupInfo }
    if ($BackupInfo.HasCoworkBackup) { return $BackupInfo }

    $cwSig = Get-AuthenticodeSignature -LiteralPath $PkgInfo.CoworkSvcExePath
    $cwSub = if ($cwSig -and $cwSig.SignerCertificate) { [string]$cwSig.SignerCertificate.Subject } else { '' }
    if ($cwSig.Status -ne [System.Management.Automation.SignatureStatus]::Valid -or $cwSub -like '*CN=ClaudeRTL-LocalSigner*') {
        throw "SAFETY ABORT: cowork-svc.exe is not in its official signed state (Status=$($cwSig.Status), Subject=$cwSub) and no cowork-svc.exe.orig exists in backup!"
    }

    $backupDir = Split-Path -Parent $BackupInfo.ManifestPath
    $cwOrig = Join-Path $backupDir 'cowork-svc.exe.orig'
    $liveCwSha = Get-FileSha256Hex -Path $PkgInfo.CoworkSvcExePath
    $liveCwLen = (Get-Item -LiteralPath $PkgInfo.CoworkSvcExePath).Length
    $cwAclSnap = @(Get-AclSnapshot -Paths @($PkgInfo.CoworkSvcExePath))

    Copy-FileWithRetry -Source $PkgInfo.CoworkSvcExePath -Destination $cwOrig -ExpectedSha256 $liveCwSha -LogFile $LogFile
    $bakCwSha = Get-FileSha256Hex -Path $cwOrig
    if ($bakCwSha -ne $liveCwSha) {
        Remove-Item -LiteralPath $cwOrig -Force -ErrorAction SilentlyContinue
        throw 'CRITICAL: cowork-svc.exe backup SHA-256 verification failed!'
    }
    Set-ItemProperty -LiteralPath $cwOrig -Name IsReadOnly -Value $true

    # Upgrade manifest safely without touching app.asar or claude.exe entries
    $manifest = $BackupInfo.Manifest
    $cwEntry = [PSCustomObject]@{
        targetPath            = $PkgInfo.CoworkSvcExePath
        backupFile            = 'cowork-svc.exe.orig'
        sha256                = $liveCwSha
        bytes                 = $liveCwLen
        originalSignerSubject = $cwSub
        originalThumbprint    = if ($cwSig.SignerCertificate) { [string]$cwSig.SignerCertificate.Thumbprint } else { '' }
    }
    $manifest.files | Add-Member -MemberType NoteProperty -Name 'cowork-svc.exe' -Value $cwEntry -Force

    $newAcls = @($manifest.acls | Where-Object { $_.path -ne $PkgInfo.CoworkSvcExePath }) + $cwAclSnap
    $manifest.acls = $newAcls

    Set-ItemProperty -LiteralPath $BackupInfo.ManifestPath -Name IsReadOnly -Value $false
    Write-Utf8NoBomText -Path $BackupInfo.ManifestPath -Content ($manifest | ConvertTo-Json -Depth 10)
    Set-ItemProperty -LiteralPath $BackupInfo.ManifestPath -Name IsReadOnly -Value $true

    $rechecked = Test-BackupIntegrity -BackupDir $backupDir
    if (-not $rechecked.Valid -or -not $rechecked.HasCoworkBackup) {
        throw "Failed to verify upgraded backup manifest with cowork-svc.exe: $($rechecked.Reason)"
    }
    Write-Log -Message "Added verified cowork-svc.exe.orig (SHA256=$liveCwSha, Owner=$($cwAclSnap[0].owner)) to existing backup." -Level 'OK' -LogFile $LogFile
    return $rechecked
}

function Get-LatestBackupForPackage {
    param(
        [Parameter(Mandatory = $true)][string]$BackupsRoot,
        [Parameter(Mandatory = $true)][string]$BackupKey
    )
    $exact = Join-Path $BackupsRoot $BackupKey
    if (Test-Path -LiteralPath (Join-Path $exact 'manifest.sha256.json')) {
        return $exact
    }
    if (-not (Test-Path -LiteralPath $BackupsRoot)) { return $null }
    $candidates = @(Get-ChildItem -LiteralPath $BackupsRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like "$BackupKey*" -and (Test-Path -LiteralPath (Join-Path $_.FullName 'manifest.sha256.json')) } |
        Sort-Object LastWriteTime -Descending)
    if ($candidates.Count -gt 0) { return $candidates[0].FullName }
    return $null
}
