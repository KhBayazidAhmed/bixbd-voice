# PowerShell 7.4+ in an x64 Visual Studio developer shell
param([ValidateSet('All','Build','Bundle','Test')] [string]$Stage = 'All')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/.."
$root = "$PWD/.build/release"
New-Item -ItemType Directory -Force $root | Out-Null
$app = "$root/BixBD Voice"
$src = "$root/runtime"
$version = ([xml](Get-Content app/Info.plist -Raw)).SelectSingleNode('//key[text()="CFBundleShortVersionString"]/following-sibling::string[1]').InnerText
if ($Stage -in 'All', 'Build') {
    if (Test-Path $app) { Remove-Item -Recurse -Force $app }
    New-Item -ItemType Directory $app | Out-Null
    rustup component add rust-docs
    blood --version
    blood check
    blood test
    blood build -o .build/Voice.exe
    Copy-Item .build/Voice.exe $app
    editbin /SUBSYSTEM:WINDOWS "$app/Voice.exe"
    $editor = "$root/rcedit-x64.exe"
    Invoke-WebRequest 'https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe' -OutFile $editor
    if ((Get-FileHash $editor).Hash -ne '3e7801db1a5edbec91b49a24a094aad776cb4515488ea5a4ca2289c400eade2a') { throw 'Invalid resource editor' }
    uv run --no-project --with pillow==12.2.0 python -c "from PIL import Image; Image.open('assets/Voice.png').save('.build/Voice.ico')"
    & $editor "$app/Voice.exe" --set-icon .build/Voice.ico --set-file-version $version --set-product-version $version --set-version-string ProductName 'BixBD Voice' --set-version-string CompanyName BIXBD --set-version-string FileDescription 'BixBD Voice'

    $rev = (Select-String '^rev=' scripts/worker.sh).Line.Substring(4)
    if (!(Test-Path "$src/.git")) { git init $src }
    git -C $src sparse-checkout set src include
    if (!(git -C $src remote)) { git -C $src remote add origin https://github.com/dkaraush/tinyasr.git }
    git -C $src fetch --depth=1 --filter=blob:none origin $rev
    git -C $src checkout --detach $rev
    cargo rustc --lib --manifest-path "$src/Cargo.toml" --release --features c-api --offline --crate-type cdylib
    Copy-Item "$src/target/release/tinyasr.dll", worker/windows.py $app
}
if ($Stage -in 'All', 'Bundle') {
    python scripts/bundle.py "$app" "$src"
}
if ($Stage -in 'All', 'Test') {
    $python = "$app/python/python.exe"
    & $python -I -B tests/soniox_windows.py "$app"
    & $python -I -B tests/windows.py "$app"
    $process = Start-Process "$app/Voice.exe" -PassThru
    try {
        Start-Sleep 6
        $process.Refresh()
        if ($process.HasExited -or !$process.MainWindowHandle -or !$process.Responding) { throw "Voice failed to open ($($process.ExitCode))" }
    } finally {
        if (!$process.HasExited) { Stop-Process -Id $process.Id }
    }
    $file = "$root/BixBD-Voice-v$version-Windows-x64.zip"
    tar -a -cf $file -C $root 'BixBD Voice'
    (Get-FileHash $file).Hash
}
