Set-StrictMode -Version Latest

function Get-AffectedData {
    param([Parameter(Mandatory = $true)][string]$Root)
    $path = Join-Path $Root 'data\affected-models.json'
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Data file not found: $path"
    }
    $raw = Get-Content -LiteralPath $path -Raw -Encoding UTF8
    return ($raw | ConvertFrom-Json)
}

function Get-CpuIdentity {
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
    if ($null -eq $cpu) {
        throw 'No processor was returned by Win32_Processor.'
    }
    return [pscustomobject]@{
        Name              = ([string]$cpu.Name).Trim()
        Manufacturer      = ([string]$cpu.Manufacturer).Trim()
        Cores             = [int]$cpu.NumberOfCores
        LogicalProcessors = [int]$cpu.NumberOfLogicalProcessors
        MaxClockMHz       = [int]$cpu.MaxClockSpeed
    }
}

function Get-MicrocodeRevision {
    $key = 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0'
    $item = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    if ($null -eq $item) {
        return $null
    }
    $prop = $item.PSObject.Properties['Update Revision']
    if ($null -eq $prop -or $null -eq $prop.Value) {
        return $null
    }
    $bytes = [byte[]]$prop.Value
    if ($bytes.Length -lt 4) {
        return $null
    }
    return [uint32][BitConverter]::ToUInt32($bytes, 0)
}

function Format-Microcode {
    param($Revision)
    if ($null -eq $Revision) {
        return 'unknown'
    }
    return ('0x{0:X}' -f [uint32]$Revision)
}

function Find-AffectedModel {
    param(
        [Parameter(Mandatory = $true)][string]$CpuName,
        [Parameter(Mandatory = $true)]$Data
    )
    foreach ($model in @($Data.affected_models)) {
        $pattern = '(?i)(?<![0-9A-Za-z])' + [regex]::Escape([string]$model) + '(?![0-9A-Za-z])'
        if ($CpuName -match $pattern) {
            return [string]$model
        }
    }
    return $null
}

function Get-BiosInfo {
    $bios = Get-CimInstance -ClassName Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $bios) {
        return [pscustomobject]@{ Version = 'unknown'; ReleaseDate = $null; Vendor = 'unknown' }
    }
    $release = $null
    try {
        if ($bios.ReleaseDate) {
            $release = ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd')
        }
    } catch {
        $release = $null
    }
    return [pscustomobject]@{
        Version     = ([string]$bios.SMBIOSBIOSVersion).Trim()
        ReleaseDate = $release
        Vendor      = ([string]$bios.Manufacturer).Trim()
    }
}

function Get-InstabilityEvents {
    param([ValidateRange(1, 365)][int]$Days = 30)

    $start = (Get-Date).AddDays(-$Days)
    $wheaEvents = @()
    try {
        $wheaEvents = @(Get-WinEvent -FilterHashtable @{
                LogName      = 'System'
                ProviderName = 'Microsoft-Windows-WHEA-Logger'
                StartTime    = $start
            } -ErrorAction Stop)
    } catch {
        $wheaEvents = @()
    }

    $byId = [ordered]@{}
    foreach ($e in $wheaEvents) {
        $key = [string][int]$e.Id
        if ($byId.Contains($key)) {
            $byId[$key] = [int]$byId[$key] + 1
        } else {
            $byId[$key] = 1
        }
    }

    $latest = $null
    if ($wheaEvents.Count -gt 0) {
        $latest = ($wheaEvents | Sort-Object -Property TimeCreated -Descending | Select-Object -First 1).TimeCreated
    }

    $bugChecks = @()
    try {
        $bugChecks = @(Get-WinEvent -FilterHashtable @{
                LogName   = 'System'
                Id        = 1001
                StartTime = $start
            } -ErrorAction Stop | Where-Object { $_.ProviderName -like '*WER-SystemErrorReporting*' })
    } catch {
        $bugChecks = @()
    }

    $kernelPower = @()
    try {
        $kernelPower = @(Get-WinEvent -FilterHashtable @{
                LogName      = 'System'
                ProviderName = 'Microsoft-Windows-Kernel-Power'
                Id           = 41
                StartTime    = $start
            } -ErrorAction Stop)
    } catch {
        $kernelPower = @()
    }

    return [pscustomobject]@{
        WindowDays        = $Days
        WheaTotal         = $wheaEvents.Count
        WheaById          = $byId
        LatestWheaTime    = $latest
        BugCheckCount     = $bugChecks.Count
        KernelPower41     = $kernelPower.Count
        EventLogReadable  = $true
    }
}

function Get-MicrocodeAssessment {
    param(
        $Revision,
        [Parameter(Mandatory = $true)]$Data
    )
    $mc = $Data.microcode
    $latest = [uint32]$mc.latest_known
    $cap = [uint32]$mc.voltage_cap
    $first = [uint32]$mc.first_mitigation
    $latestLabel = [string]$mc.labels.([string]$latest)

    if ($null -eq $Revision) {
        return [pscustomobject]@{
            Level  = 'Unknown'
            Action = "Microcode revision could not be read. Check the BIOS release notes for your motherboard and update to the release that carries microcode $latestLabel or later."
        }
    }

    $rev = [uint32]$Revision
    if ($rev -ge $latest) {
        return [pscustomobject]@{
            Level  = 'OK'
            Action = "Microcode $((Format-Microcode $rev)) includes the $latestLabel mitigation. Keep the BIOS current and use Intel Default Settings."
        }
    }
    if ($rev -ge $cap) {
        return [pscustomobject]@{
            Level  = 'Update available'
            Action = "Microcode $((Format-Microcode $rev)) has the 0x129 voltage cap but is older than $latestLabel. Update the BIOS to the release that carries $latestLabel."
        }
    }
    if ($rev -ge $first) {
        return [pscustomobject]@{
            Level  = 'High'
            Action = "Microcode $((Format-Microcode $rev)) predates the 0x129 voltage cap. Update the BIOS to the release that carries $latestLabel and load Intel Default Settings."
        }
    }
    return [pscustomobject]@{
        Level  = 'Critical'
        Action = "Microcode $((Format-Microcode $rev)) predates every published mitigation. Update the BIOS to the release that carries $latestLabel before running heavy workloads."
    }
}

function Get-Recommendations {
    param(
        [Parameter(Mandatory = $true)]$Cpu,
        $AffectedModel,
        [Parameter(Mandatory = $true)]$Assessment,
        [Parameter(Mandatory = $true)]$Events,
        [Parameter(Mandatory = $true)]$Bios
    )
    $items = New-Object System.Collections.Generic.List[string]
    if ($null -ne $AffectedModel) {
        $items.Add($Assessment.Action)
        $items.Add('Load Intel Default Settings in the BIOS (or the vendor equivalent) and avoid overclocking until the BIOS is updated.')
    } else {
        $items.Add('The CPU model is not on the published list of potentially affected desktop models. The report below is still useful if you are troubleshooting crashes.')
    }
    if ($Events.WheaTotal -gt 0 -or $Events.BugCheckCount -gt 0) {
        $items.Add('WHEA or bugcheck events were found in the selected window. Review them together with the microcode status; if crashes continue after the BIOS update, collect the report for a support request.')
    }
    if ($Events.KernelPower41 -gt 0) {
        $items.Add('Kernel-Power 41 events only mean Windows did not shut down cleanly. They are not proof of a CPU fault and can come from power loss or a hard reset.')
    }
    if ([string]$Bios.Version -eq 'unknown' -or [string]$Bios.Version -eq '') {
        $items.Add('The BIOS version could not be read through SMBIOS. Check it in the firmware setup screen.')
    }
    return $items.ToArray()
}

function New-MarkdownReport {
    param([Parameter(Mandatory = $true)]$Result)

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Raptor Lake stability report')
    $lines.Add('')
    $lines.Add(('Generated: {0}' -f $Result.GeneratedAt.ToString('yyyy-MM-dd HH:mm:ss')))
    $lines.Add('')
    $lines.Add('## Summary')
    $lines.Add('')
    $lines.Add('| Item | Value |')
    $lines.Add('| --- | --- |')
    $lines.Add(('| CPU | {0} |' -f $Result.Cpu.Name))
    $lines.Add(('| Cores / threads | {0} / {1} |' -f $Result.Cpu.Cores, $Result.Cpu.LogicalProcessors))
    $lines.Add(('| On published affected list | {0} |' -f $(if ($Result.AffectedModel) { 'yes (' + $Result.AffectedModel + ')' } else { 'no' })))
    $lines.Add(('| Microcode revision | {0} |' -f $Result.MicrocodeLabel))
    $lines.Add(('| Microcode assessment | {0} |' -f $Result.Assessment.Level))
    $lines.Add(('| BIOS | {0} ({1}) |' -f $Result.Bios.Version, $(if ($Result.Bios.ReleaseDate) { $Result.Bios.ReleaseDate } else { 'date unknown' })))
    $lines.Add(('| WHEA events (last {0} days) | {1} |' -f $Result.Events.WindowDays, $Result.Events.WheaTotal))
    $lines.Add(('| Bugcheck events (1001) | {0} |' -f $Result.Events.BugCheckCount))
    $lines.Add(('| Kernel-Power 41 | {0} |' -f $Result.Events.KernelPower41))
    $lines.Add('')
    $lines.Add('## WHEA events by ID')
    $lines.Add('')
    if ($Result.Events.WheaTotal -eq 0) {
        $lines.Add('No WHEA-Logger events were found in the window.')
    } else {
        $lines.Add('| Event ID | Count |')
        $lines.Add('| --- | --- |')
        foreach ($prop in $Result.Events.WheaById.GetEnumerator()) {
            $lines.Add(('| {0} | {1} |' -f $prop.Key, $prop.Value))
        }
        if ($Result.Events.LatestWheaTime) {
            $lines.Add('')
            $lines.Add(('Latest WHEA event: {0}' -f $Result.Events.LatestWheaTime.ToString('yyyy-MM-dd HH:mm:ss')))
        }
    }
    $lines.Add('')
    $lines.Add('## Recommendations')
    $lines.Add('')
    foreach ($r in $Result.Recommendations) {
        $lines.Add('- ' + $r)
    }
    $lines.Add('')
    $lines.Add('## Notes')
    $lines.Add('')
    $lines.Add('- This report is a read-only collection of Windows signals. It is not a hardware diagnosis and it does not prove that a CPU is faulty.')
    $lines.Add('- WHEA events can originate from memory, storage, PCIe devices or firmware, not only from the CPU.')
    $lines.Add('- Microcode is read from the loaded processor revision in the Windows registry. After a BIOS update, confirm that the value changed.')
    $lines.Add('- Model list and microcode thresholds come from data/affected-models.json (updated 2024-09-27).')
    return ($lines -join "`n")
}

function Invoke-RaptorLakeCheck {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [ValidateRange(1, 365)][int]$Days = 30,
        [ValidateRange(0, 240)][int]$WatchMinutes = 0
    )

    $data = Get-AffectedData -Root $Root
    $cpu = Get-CpuIdentity
    $microcode = Get-MicrocodeRevision
    $isIntel = ($cpu.Manufacturer -match 'Intel') -or ($cpu.Name -match 'Intel')
    $affected = $null
    if ($isIntel) {
        $affected = Find-AffectedModel -CpuName $cpu.Name -Data $data
        $assessment = Get-MicrocodeAssessment -Revision $microcode -Data $data
    } else {
        $assessment = [pscustomobject]@{
            Level  = 'N/A'
            Action = 'Not an Intel processor. The microcode guidance in this tool applies only to Intel Core 13th/14th generation desktop CPUs.'
        }
    }
    $bios = Get-BiosInfo
    $events = Get-InstabilityEvents -Days $Days

    $watchNew = $null
    if ($WatchMinutes -gt 0) {
        $baselineWhea = $events.WheaTotal
        $baselineBug = $events.BugCheckCount
        Write-Host ''
        Write-Host ("Watch mode: {0} minute(s). Start your stress test now (for example y-cruncher or OCCT)." -f $WatchMinutes)
        $deadline = (Get-Date).AddMinutes($WatchMinutes)
        while ((Get-Date) -lt $deadline) {
            $left = [int][math]::Ceiling(($deadline - (Get-Date)).TotalSeconds)
            Write-Progress -Activity 'Watching WHEA and bugcheck events' -Status ("{0}s remaining" -f $left) -PercentComplete ([math]::Min(100, [int](100 * (1 - ($left / ($WatchMinutes * 60))))))
            Start-Sleep -Seconds 10
        }
        Write-Progress -Activity 'Watching WHEA and bugcheck events' -Completed
        $after = Get-InstabilityEvents -Days $Days
        $watchNew = [pscustomobject]@{
            Minutes        = $WatchMinutes
            NewWhea        = [int]$after.WheaTotal - [int]$baselineWhea
            NewBugChecks   = [int]$after.BugCheckCount - [int]$baselineBug
            NewKernelPower = [int]$after.KernelPower41 - [int]$events.KernelPower41
        }
        $events = $after
    }

    $recommendations = Get-Recommendations -Cpu $cpu -AffectedModel $affected -Assessment $assessment -Events $events -Bios $bios

    $attention = $false
    if ($null -ne $affected -and $assessment.Level -ne 'OK') { $attention = $true }
    if ($events.WheaTotal -gt 0 -or $events.BugCheckCount -gt 0) { $attention = $true }
    if ($null -ne $watchNew -and ($watchNew.NewWhea -gt 0 -or $watchNew.NewBugChecks -gt 0)) { $attention = $true }

    $result = [pscustomobject]@{
        GeneratedAt     = Get-Date
        Cpu             = $cpu
        AffectedModel   = $affected
        Microcode       = $microcode
        MicrocodeLabel  = Format-Microcode $microcode
        Assessment      = $assessment
        Bios            = $bios
        Events          = $events
        Watch           = $watchNew
        Recommendations = $recommendations
        AttentionNeeded = $attention
    }
    $result | Add-Member -NotePropertyName Report -NotePropertyValue (New-MarkdownReport -Result $result)
    return $result
}

function Write-Summary {
    param([Parameter(Mandatory = $true)]$Result)
    Write-Host ''
    Write-Host 'Raptor Lake stability check (read-only)' -ForegroundColor Cyan
    Write-Host ('  CPU              : {0}  ({1}C / {2}T)' -f $Result.Cpu.Name, $Result.Cpu.Cores, $Result.Cpu.LogicalProcessors)
    if ($Result.AffectedModel) {
        Write-Host ('  Affected list    : yes ({0})' -f $Result.AffectedModel) -ForegroundColor Yellow
    } else {
        Write-Host '  Affected list    : no'
    }
    $mcColor = 'Green'
    if ($Result.Assessment.Level -eq 'Critical' -or $Result.Assessment.Level -eq 'High') { $mcColor = 'Red' }
    elseif ($Result.Assessment.Level -eq 'Update available' -or $Result.Assessment.Level -eq 'Unknown') { $mcColor = 'Yellow' }
    elseif ($Result.Assessment.Level -eq 'N/A') { $mcColor = 'Gray' }
    Write-Host ('  Microcode        : {0}  [{1}]' -f $Result.MicrocodeLabel, $Result.Assessment.Level) -ForegroundColor $mcColor
    $biosDate = 'date unknown'
    if ($Result.Bios.ReleaseDate) { $biosDate = $Result.Bios.ReleaseDate }
    Write-Host ('  BIOS             : {0} ({1})' -f $Result.Bios.Version, $biosDate)
    $evColor = 'Green'
    if ($Result.Events.WheaTotal -gt 0 -or $Result.Events.BugCheckCount -gt 0) { $evColor = 'Yellow' }
    Write-Host ('  WHEA (last {0}d)  : {1}' -f $Result.Events.WindowDays, $Result.Events.WheaTotal) -ForegroundColor $evColor
    if ($Result.Events.WheaTotal -gt 0) {
        foreach ($prop in $Result.Events.WheaById.GetEnumerator()) {
            Write-Host ('      ID {0}: {1}' -f $prop.Key, $prop.Value)
        }
    }
    Write-Host ('  Bugcheck (1001)  : {0}' -f $Result.Events.BugCheckCount)
    Write-Host ('  Kernel-Power 41  : {0}' -f $Result.Events.KernelPower41)
    if ($null -ne $Result.Watch) {
        Write-Host ('  Watch ({0} min)  : new WHEA {1}, new bugchecks {2}' -f $Result.Watch.Minutes, $Result.Watch.NewWhea, $Result.Watch.NewBugChecks)
    }
    Write-Host ''
    Write-Host 'Recommendations:'
    foreach ($r in $Result.Recommendations) {
        Write-Host ('  - ' + $r)
    }
    Write-Host ''
}

Export-ModuleMember -Function Invoke-RaptorLakeCheck, Write-Summary
