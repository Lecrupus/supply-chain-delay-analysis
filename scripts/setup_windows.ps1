<#
Sets up everything the dashboard needs on Windows 10 or 11, then opens it:
installs PostgreSQL 16 and Power BI Desktop, downloads the dataset, loads the database
and checks the totals. Safe to run again; parts that are already there are skipped.

In the project folder: powershell -ExecutionPolicy Bypass -File scripts\setup_windows.ps1
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Windows PowerShell downloads very slowly with the bar on
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'   # older Windows defaults are refused by Kaggle

$root    = Split-Path $PSScriptRoot -Parent
$csv     = Join-Path $root 'data/DataCoSupplyChainDataset.csv'
$csvHash = 'FA6D022ED437155E1A2F0378710602848703C8A7F203F7FF5D77805BF8480AA6'
$dataset = 'https://www.kaggle.com/api/v1/datasets/download/shashwatwork/dataco-smart-supply-chain-for-big-data-analysis'

function Step($text) { Write-Host "`n== $text" -ForegroundColor Cyan }

function Find-Psql {
    $installed = Get-ChildItem 'C:\Program Files\PostgreSQL\*\bin\psql.exe' -ErrorAction SilentlyContinue |
        Sort-Object { [double]($_.Directory.Parent.Name -replace '[^\d.]') } -Descending | Select-Object -First 1
    if ($installed) { return $installed.FullName }
    $onPath = Get-Command psql -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($onPath) { return $onPath.Source }
}

function Install-Package($id, $extra) {
    & winget install --id $id --exact --source winget --accept-package-agreements --accept-source-agreements @extra
    # -1978335189: already installed and up to date
    if ($LASTEXITCODE -notin 0, -1978335189) { throw "Installing $id failed (winget code $LASTEXITCODE)." }
}

function Test-Package($filter) {
    & winget list @filter --accept-source-agreements | Out-Null
    return $LASTEXITCODE -eq 0
}

function Invoke-Psql($database, $arguments) {
    & $script:psql -X -q -v ON_ERROR_STOP=1 -h localhost -U postgres -d $database @arguments
    if ($LASTEXITCODE -ne 0) { throw 'PostgreSQL reported an error, shown above.' }
}

function Read-Password($prompt) {
    $secure = Read-Host $prompt -AsSecureString
    return (New-Object System.Net.NetworkCredential('', $secure)).Password
}

Step 'PostgreSQL'
$psql = Find-Psql
if ($psql) {
    Write-Host "Already installed: $psql"
    $password = Read-Password "Password of the PostgreSQL user 'postgres'"
} else {
    do {
        $password = Read-Password 'Choose a PostgreSQL password (8 or more letters and digits). Power BI will ask for it later'
        $ok = $password -match '^[A-Za-z0-9]{8,}$'
        if (-not $ok) { Write-Host 'Use only letters and digits, at least 8.' -ForegroundColor Yellow }
    } until ($ok)
    Write-Host 'Installing. Choose Yes if Windows asks for permission.'
    Install-Package 'PostgreSQL.PostgreSQL.16' @('--override', "--mode unattended --unattendedmodeui none --superpassword $password")
    $psql = Find-Psql
    if (-not $psql) { throw 'PostgreSQL was installed, but psql.exe was not found under C:\Program Files\PostgreSQL.' }
}

Step 'Power BI Desktop'
# The Microsoft Store edition has no winget ID, so look for it by name
if ((Test-Package @('--id', 'Microsoft.PowerBI', '--exact')) -or (Test-Package @('--name', 'Power BI Desktop'))) {
    Write-Host 'Already installed.'
} else { Install-Package 'Microsoft.PowerBI' @('--silent') }

Step 'Dataset'
if (-not (Test-Path $csv)) {
    $folder = Split-Path $csv -Parent
    New-Item -ItemType Directory -Force $folder | Out-Null
    $zip = Join-Path $folder 'dataco.zip'
    Write-Host 'Downloading from Kaggle.'
    Invoke-WebRequest $dataset -OutFile $zip -UseBasicParsing
    Expand-Archive $zip $folder -Force
    Remove-Item $zip
}
if ((Get-FileHash $csv -Algorithm SHA256).Hash -ne $csvHash) {
    throw "$csv differs from the file this project was built on. Delete it and run the script again."
}
Write-Host 'Dataset is complete.'

Step 'Database'
$env:PGPASSWORD = $password
$env:PGCLIENTENCODING = 'UTF8'
$env:PGOPTIONS = '-c client_min_messages=warning'
Push-Location $root                        # 01_load_raw.sql reads the CSV from data/
try {
    $exists = Invoke-Psql 'postgres' @('-Atc', "SELECT 1 FROM pg_database WHERE datname = 'supply_chain'")
    if ($exists -ne '1') {
        Invoke-Psql 'postgres' @('-c', "CREATE DATABASE supply_chain ENCODING 'UTF8' TEMPLATE template0")
    }
    Invoke-Psql 'supply_chain' @('-f', 'sql/01_load_raw.sql', '-f', 'sql/02_clean.sql', '-f', 'sql/03_bi_views.sql')
    $totals = Invoke-Psql 'supply_chain' @('-Atc', 'SELECT count(*), count(*) FILTER (WHERE is_late) FROM analytics.shipped_orders')
} finally {
    Pop-Location
    Remove-Item Env:PGPASSWORD, Env:PGCLIENTENCODING, Env:PGOPTIONS
}
if ($totals -ne '62897|36048') { throw "Expected 62897|36048 shipped and late orders, got $totals." }
Write-Host 'Loaded: 62,897 shipped orders, 36,048 late.'

Step 'Dashboard'
Write-Host @'
Power BI Desktop is opening.
1. Click Refresh. If it asks for a login, choose Database, user postgres and your password.
   If it offers an unencrypted connection, accept it: the database is on this computer.
2. Compare the three pages with "Dashboard check" in README.md.
3. Save a screenshot of each page in docs, replacing the preview with the same name:
   dashboard-1-overview.png, dashboard-2-causes.png, dashboard-3-changes.png
'@
Invoke-Item -LiteralPath (Join-Path $root 'powerbi/SupplyChainDelay.pbip')
