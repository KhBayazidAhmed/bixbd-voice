# PowerShell 7.4+ in an x64 Visual Studio developer shell
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
Set-Location "$PSScriptRoot/.."
$root = "$PWD/.build/release"
New-Item -ItemType Directory -Force $root | Out-Null
$app = "$root/BixBD Voice"
if (Test-Path $app) { Remove-Item -Recurse -Force $app }
New-Item -ItemType Directory $app | Out-Null
rustup component add rust-docs
blood --version
blood check
blood test
blood build -o .build/Voice.exe
Copy-Item .build/Voice.exe $app
editbin /SUBSYSTEM:WINDOWS "$app/Voice.exe"
$rev = (Select-String '^rev=' scripts/worker.sh).Line.Substring(4)
$src = "$root/runtime"
if (!(Test-Path "$src/.git")) { git init $src }
git -C $src fetch --depth=1 https://github.com/dkaraush/tinyasr.git $rev
git -C $src checkout --detach $rev
cargo rustc --lib --manifest-path "$src/Cargo.toml" --release --features c-api --offline --crate-type cdylib
Copy-Item "$src/target/release/tinyasr.dll", worker/windows.py $app
python scripts/bundle.py "$app" "$src"
$python = "$app/python/python.exe"
& $python -I -B tests/windows.py "$app"
$process = Start-Process "$app/Voice.exe" -PassThru
try {
    Start-Sleep 6
    $process.Refresh()
    if ($process.HasExited -or !$process.MainWindowHandle -or !$process.Responding) { throw "Voice failed to open ($($process.ExitCode))" }
} finally {
    if (!$process.HasExited) { Stop-Process -Id $process.Id }
}
$version = ([xml](Get-Content app/Info.plist -Raw)).SelectSingleNode('//key[text()="CFBundleShortVersionString"]/following-sibling::string[1]').InnerText
$file = "$root/BixBD-Voice-v$version-Windows-x64.zip"
tar -a -cf $file -C $root 'BixBD Voice'
(Get-FileHash $file).Hash
