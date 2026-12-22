param(
    [string]$Version = ""
)

$pubspecPath = "pubspec.yaml"
$dartVerPath = "lib\app_version.dart"

$pubspec = Get-Content $pubspecPath -Raw
if ($pubspec -match "version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)") {
    $major = [int]$matches[1]
    $minor = [int]$matches[2]
    $patch = [int]$matches[3]
    $currentBuild = [int]$matches[4]
    $newBuild = $currentBuild + 1

    if ($Version -ne "") {
        $newVer = $Version
    } else {
        $newPatch = $patch + 1
        $newVer = "$major.$minor.$newPatch"
    }
    $fullVer = "$newVer+$newBuild"

    $pubspec = $pubspec -replace "version:\s*\d+\.\d+\.\d+\+\d+", "version: $fullVer"
    [System.IO.File]::WriteAllText((Resolve-Path $pubspecPath), $pubspec, (New-Object System.Text.UTF8Encoding $false))

    $dartContent = @"
class AppVersion {
  static const String version = '$newVer';
  static const String buildNumber = '$newBuild';
  static const String full = '$fullVer';
}
"@
    [System.IO.File]::WriteAllText((Join-Path (Get-Location) $dartVerPath), $dartContent, (New-Object System.Text.UTF8Encoding $false))

    Write-Host "Version actualizada a: $newVer (build $newBuild)" -ForegroundColor Cyan
} else {
    Write-Host "No se encontro el formato 'version: x.y.z+b' en pubspec.yaml" -ForegroundColor Red
    exit 1
}

Write-Host "Compilando APK release..." -ForegroundColor Yellow
flutter build apk --release