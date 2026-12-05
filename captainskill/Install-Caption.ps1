[CmdletBinding()]
param(
    [switch]$Force
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$source = Join-Path $PSScriptRoot 'skills\caption'
if (-not (Test-Path -LiteralPath (Join-Path $source 'SKILL.md'))) {
    throw "Caption skill source was not found at $source"
}

$destination = Join-Path $HOME '.pi\agent\skills\caption'
if ((Test-Path -LiteralPath $destination) -and -not $Force) {
    Write-Host "Caption already exists at $destination"
    Write-Host 'Run Install-Caption.ps1 -Force to update the installed skill.'
    exit 0
}

New-Item -ItemType Directory -Path $destination -Force | Out-Null
Copy-Item -Path (Join-Path $source '*') -Destination $destination -Recurse -Force

if ($env:LOCALAPPDATA) {
    $stateRoot = Join-Path $env:LOCALAPPDATA 'Caption'
}
else {
    $stateRoot = Join-Path $HOME '.caption'
}
New-Item -ItemType Directory -Path $stateRoot -Force | Out-Null

$configPath = Join-Path $stateRoot 'config.json'
$exampleConfig = Join-Path $source 'config.example.json'
$defaults = Get-Content -LiteralPath $exampleConfig -Raw | ConvertFrom-Json

function Merge-ConfigDefaults {
    param($Current, $Default)
    foreach ($property in $Default.PSObject.Properties) {
        $existing = $Current.PSObject.Properties[$property.Name]
        if ($null -eq $existing) {
            $Current | Add-Member -MemberType NoteProperty -Name $property.Name -Value $property.Value -Force
        }
        elseif ($property.Value -is [System.Management.Automation.PSCustomObject] -and
                $existing.Value -is [System.Management.Automation.PSCustomObject]) {
            Merge-ConfigDefaults -Current $existing.Value -Default $property.Value | Out-Null
        }
    }
    return $Current
}

if (-not (Test-Path -LiteralPath $configPath)) {
    Copy-Item -LiteralPath $exampleConfig -Destination $configPath
}
else {
    $currentConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
    $mergedConfig = Merge-ConfigDefaults -Current $currentConfig -Default $defaults
    $json = ConvertTo-Json -InputObject $mergedConfig -Depth 20
    $encoding = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($configPath, $json, $encoding)
}

Write-Host ''
Write-Host 'Caption installed successfully.'
Write-Host "Skill:  $destination"
Write-Host "Config: $configPath"
Write-Host ''
Write-Host 'Restart Pi or run /reload, then invoke /skill:caption.'
Write-Host 'Caption must be used from a Pi session running inside a Herdr pane.'
