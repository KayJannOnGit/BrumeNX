# Halcyon - the Switch screen on the PC: starts the live simulator (WSL) and opens a bare browser window at the Switch's size.
#   powershell -ExecutionPolicy Bypass -File tools\uisim\simulateur.ps1
# The window shows exactly what the console would draw (the same menu code, the same shaders), 60 frames a second, with
# its sounds. Controller: a Pro Controller (wired) or any gamepad, or the keyboard (arrows, Enter = A, Backspace = B,
# Q / E = L / R). F = full screen. It rebuilds by itself when the code changes. Close the window to stop.
# (127.0.0.1, never « localhost »: PowerShell tries IPv6 first, and WSL forwards only IPv4.)
$port = 8810
$base = "http://127.0.0.1:$port"
$url = "$base/tools/uisim/view.html?menu=halcyon&live&nu"
$live = "/mnt/" + $PSScriptRoot.Substring(0, 1).ToLower() + $PSScriptRoot.Substring(2).Replace("\", "/") + "/live.py"   # (this folder, seen from WSL)

function Test-Up { try { return (Invoke-WebRequest -UseBasicParsing -TimeoutSec 1 "$base/etat").StatusCode -eq 200 } catch { return $false } }

$up = Test-Up
$server = $null
if (-not $up) {
    Write-Host "Demarrage du simulateur..."
    $server = Start-Process wsl -ArgumentList "-d archlinux -u root -- python3 $live $port" -WindowStyle Hidden -PassThru
    for ($i = 0; $i -lt 60 -and -not $up; $i++) { Start-Sleep -Milliseconds 250; $up = Test-Up }
}
if (-not $up) { Write-Host "Le simulateur n'a pas demarre (WSL archlinux ?)."; exit 1 }

# a Chromium browser that can open a bare « app » window: Edge, Chrome, Brave (the first one installed)
$browser = $null
foreach ($name in @("msedge.exe", "chrome.exe", "brave.exe")) {
    $k = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$name" -ErrorAction SilentlyContinue
    if (-not $k) { $k = Get-ItemProperty "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\$name" -ErrorAction SilentlyContinue }
    if ($k -and $k.'(default)' -and (Test-Path $k.'(default)')) { $browser = $k.'(default)'; break }
}
if (-not $browser) { Write-Host "Aucun navigateur Chromium trouve : ouverture dans le navigateur par defaut."; Start-Process $url; exit 0 }

Write-Host "Fenetre : $browser"
$profile = "$env:LOCALAPPDATA\HalcyonSimulateur"
$win = Start-Process $browser -ArgumentList "--app=$url", "--window-size=1296,759", "--user-data-dir=`"$profile`"", "--autoplay-policy=no-user-gesture-required", "--no-first-run" -PassThru
$win.WaitForExit()
if ($server) { Stop-Process -Id $server.Id -ErrorAction SilentlyContinue; wsl -d archlinux -u root -- pkill -f "[l]ive\.py" | Out-Null }
