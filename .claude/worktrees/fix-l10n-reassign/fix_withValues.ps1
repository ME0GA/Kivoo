Get-ChildItem -Path .\lib -Filter *.dart -Recurse -File | ForEach-Object {
    $path = $_.FullName
    $content = Get-Content -Raw -Path $path
    $new = $content -replace 'withValues\(alpha:', 'withOpacity('
    if ($new -ne $content) {
        Set-Content -Path $path -Value $new
        Write-Host "Fixed: $path"
    }
}
