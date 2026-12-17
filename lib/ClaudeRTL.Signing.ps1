#requires -Version 5.1
Set-StrictMode -Version Latest

$script:SignerSubject = 'CN=ClaudeRTL-LocalSigner'

function Ensure-LocalSigningCertificate {
    param(
        [ValidateSet('LocalMachine', 'CurrentUser')][string]$Scope = 'LocalMachine',
        [string]$LogFile = ''
    )

    $now = Get-Date
    $myStorePath = "Cert:\$Scope\My"
    $existing = Get-ChildItem -Path $myStorePath -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Subject -eq $script:SignerSubject -and
            $_.HasPrivateKey -and
            $_.NotAfter -gt $now.AddDays(30) -and
            ($null -ne $_.EnhancedKeyUsageList -and ($_.EnhancedKeyUsageList | Where-Object { $_.ObjectId -eq '1.3.6.1.5.5.7.3.3' }))
        } |
        Select-Object -First 1

    if (-not $existing) {
        Write-Log -Message "Generating temporary local Code Signing certificate ($script:SignerSubject in $Scope)..." -Level 'INFO' -LogFile $LogFile
        $existing = New-SelfSignedCertificate `
            -Type CodeSigningCert `
            -Subject $script:SignerSubject `
            -FriendlyName 'Claude RTL Local Code Signer' `
            -CertStoreLocation $myStorePath `
            -KeyExportPolicy NonExportable `
            -HashAlgorithm SHA256 `
            -NotAfter $now.AddYears(5)
    }

    $thumb = $existing.Thumbprint
    foreach ($storeName in @('Root', 'TrustedPublisher')) {
        $storePath = "Cert:\$Scope\$storeName"
        $inStore = Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue |
            Where-Object { $_.Thumbprint -eq $thumb } |
            Select-Object -First 1
        if (-not $inStore) {
            $storeLoc = if ($Scope -eq 'LocalMachine') {
                [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine
            } else {
                [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser
            }
            $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, $storeLoc)
            $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
            try {
                $pubCert = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new([byte[]]$existing.RawData)
                $store.Add($pubCert)
            } finally {
                $store.Close()
            }
            Write-Log -Message "Trusted certificate ($thumb) added to $Scope\$storeName." -Level 'INFO' -LogFile $LogFile
        }
    }

    return $existing
}

function Invoke-SignExecutable {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath,
        [Parameter(Mandatory = $true)][System.Security.Cryptography.X509Certificates.X509Certificate2]$Certificate,
        [string]$LogFile = ''
    )
    $res = Set-AuthenticodeSignature -LiteralPath $ExePath -Certificate $Certificate -HashAlgorithm SHA256
    if ($res.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
        throw "Set-AuthenticodeSignature failed for '$ExePath': Status=$($res.Status), Message=$($res.StatusMessage)"
    }
    $verify = Get-AuthenticodeSignature -LiteralPath $ExePath
    if ($verify.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
        throw "Post-sign Authenticode verification failed for '$ExePath': Status=$($verify.Status)"
    }
    Write-Log -Message "Signed and verified executable: $ExePath (Thumbprint: $($Certificate.Thumbprint))" -Level 'OK' -LogFile $LogFile
    return $verify
}

function Remove-LocalSigningCertificates {
    param(
        [string]$Thumbprint = '',
        [string]$LogFile = ''
    )
    $removed = @()
    foreach ($scope in @('LocalMachine', 'CurrentUser')) {
        $storeLoc = if ($scope -eq 'LocalMachine') {
            [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine
        } else {
            [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser
        }
        foreach ($storeName in @('My', 'Root', 'TrustedPublisher')) {
            $storePath = "Cert:\$scope\$storeName"
            $matches = @(Get-ChildItem -Path $storePath -ErrorAction SilentlyContinue | Where-Object {
                $_.Subject -eq $script:SignerSubject -or ($Thumbprint -and $_.Thumbprint -eq $Thumbprint)
            })
            if ($matches.Count -gt 0) {
                $store = New-Object System.Security.Cryptography.X509Certificates.X509Store($storeName, $storeLoc)
                try {
                    $store.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
                    foreach ($m in $matches) {
                        $store.Remove($m)
                        $removed += "$scope\$storeName ($($m.Thumbprint))"
                        Write-Log -Message "Removed temporary signing cert from $scope\$storeName ($($m.Thumbprint))." -Level 'OK' -LogFile $LogFile
                    }
                } catch {
                    Write-Log -Message "Skipped removing cert in $scope\$storeName ($($_.Exception.Message))." -Level 'WARN' -LogFile $LogFile
                } finally {
                    $store.Close()
                }
            }
        }
    }
    return $removed
}

function Get-LocalSigningCertificateStatus {
    $found = @()
    foreach ($scope in @('LocalMachine', 'CurrentUser')) {
        foreach ($storeName in @('My', 'Root', 'TrustedPublisher')) {
            $matches = @(Get-ChildItem -Path "Cert:\$scope\$storeName" -ErrorAction SilentlyContinue | Where-Object { $_.Subject -eq $script:SignerSubject })
            foreach ($m in $matches) {
                $found += "$scope\$storeName ($($m.Thumbprint))"
            }
        }
    }
    return $found
}
