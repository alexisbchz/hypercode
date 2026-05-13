# Download a pinned Zig toolchain into ./zig/ so every contributor builds with
# the same compiler. Adapted from TigerBeetle's zig/download.ps1.
$ErrorActionPreference = "Stop"

$ZigMirror  = "https://ziglang.org/download"
$ZigRelease = "0.16.0"

$ZigChecksums = @{
    "zig-aarch64-windows-0.16.0.zip" = "aee38316ee4111717900f45dd3130145c39289e105541d737eb8c5ed653c78ef"
    "zig-x86_64-windows-0.16.0.zip"  = "68659eb5f1e4eb1437a722f1dd889c5a322c9954607f5edcf337bc3684a75a7e"
}

$Arch = if ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture -eq "Arm64") {
    "aarch64"
} else {
    "x86_64"
}

$Archive   = "zig-$Arch-windows-$ZigRelease.zip"
$Url       = "$ZigMirror/$ZigRelease/$Archive"
$Expected  = $ZigChecksums[$Archive]
$CachePath = "./zig/cache/$Archive"
$Directory = ($Archive -replace '\.zip$', '')

if (-not $Expected) {
    Write-Error "No checksum recorded for $Archive"
}

function Test-Checksum {
    if (-not (Test-Path $CachePath)) { return $false }
    $actual = (Get-FileHash -Path $CachePath -Algorithm SHA256).Hash.ToLower()
    return ($actual -eq $Expected)
}

if (Test-Checksum) {
    Write-Host "Skip downloading Zig $ZigRelease."
} else {
    Write-Host "Downloading Zig $ZigRelease ..."
    New-Item -ItemType Directory -Force -Path "./zig/cache" | Out-Null
    Invoke-WebRequest -Uri $Url -OutFile $CachePath
    if (-not (Test-Checksum)) {
        Write-Error "Checksum mismatch for $CachePath"
    }
}

Write-Host "Extracting $CachePath ..."
Expand-Archive -Path $CachePath -DestinationPath . -Force

Remove-Item -Recurse -Force -ErrorAction SilentlyContinue zig/doc, zig/lib
Move-Item "$Directory/LICENSE"   zig/
Move-Item "$Directory/README.md" zig/
Move-Item "$Directory/doc"       zig/
Move-Item "$Directory/lib"       zig/
Move-Item "$Directory/zig.exe"   zig/
Remove-Item -Recurse -Force $Directory

Write-Host "Downloaded Zig $ZigRelease to $(Resolve-Path ./zig/zig.exe)"
