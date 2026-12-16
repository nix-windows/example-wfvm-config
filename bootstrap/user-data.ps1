<powershell>
# First boot of a stock Windows Server instance, as SYSTEM (EC2Launch v2 runs this user data
# once): unpack a bootstrap Nix into C:\Program Files\Nix\bin (from a zip or the MSI), build
# this configuration from GitHub at a fixed revision with it, and apply it. The bootstrap Nix
# is used by full path and configured on its command line; the configuration then writes the
# machine's nix.conf and puts the store's own Nix on PATH. Everything goes to
# C:\ProgramData\wfvm-bootstrap.log, which SSM can read
# (`Get-Content C:\ProgramData\wfvm-bootstrap.log -Tail 50`). launch.sh fills in the @...@
# values.
$ErrorActionPreference = "Stop"
$log = "C:\ProgramData\wfvm-bootstrap.log"
Start-Transcript -Path $log -Append | Out-Null

$bootstrap = "@bootstrap@"
$config = "github:nix-windows/example-wfvm-config/@rev@"
# extra Nix settings for the bootstrap build (substituters, say), as nix.conf lines
$env:NIX_CONFIG = @'
experimental-features = nix-command flakes ca-derivations dynamic-derivations recursive-nix
@extraNixConf@
'@

function Step($what) { "== $(Get-Date -Format s) $what" }

$bin = "C:\Program Files\Nix\bin"
Step "bootstrap Nix from $bootstrap"
# downloaded here rather than by msiexec, with retries: this early in the first boot the network
# is sometimes not up yet, and msiexec just fails with 1619 (cannot open the package)
$file = "$env:TEMP\nix-bootstrap" + [IO.Path]::GetExtension($bootstrap)
foreach ($try in 1..10) {
  try { Invoke-WebRequest -UseBasicParsing -Uri $bootstrap -OutFile $file; break }
  catch { if ($try -eq 10) { throw }; "download failed ($_), retrying"; Start-Sleep 15 }
}
if ($bootstrap -like "*.zip") {
  New-Item -ItemType Directory -Force $bin | Out-Null
  Expand-Archive -Path $file -DestinationPath $bin -Force
} else {
  $p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i", $file, "/qn", "/l*v", "C:\ProgramData\nix-install.log"
  if ($p.ExitCode -ne 0) { throw "msiexec exited with $($p.ExitCode); see C:\ProgramData\nix-install.log" }
}
$nix = "$bin\nix.exe"
& $nix --version
if ($LASTEXITCODE -ne 0) { throw "the bootstrap Nix does not run" }

# Defender's real-time scanning of every file a build writes makes building many times slower;
# the configuration keeps it off from here on
Step "Defender real-time protection off"
Set-MpPreference -DisableRealtimeMonitoring $true

Step "building $config"
# through the pipeline, so the transcript gets Nix's build log; stderr lines are records, which
# "Stop" would make fatal
$ErrorActionPreference = "Continue"
& $nix build $config --cores 0 --max-jobs auto -L -o C:\ProgramData\wfvm-current 2>&1 | ForEach-Object { "$_" }
$ErrorActionPreference = "Stop"
if ($LASTEXITCODE -ne 0) { throw "nix build exited with $LASTEXITCODE" }

Step "activating"
$ErrorActionPreference = "Continue"
& cmd.exe /c C:\ProgramData\wfvm-current\bin\wfvm-activate.cmd 2>&1 | ForEach-Object { "$_" }
$ErrorActionPreference = "Stop"
if ($LASTEXITCODE -ne 0) { throw "wfvm-activate exited with $LASTEXITCODE" }

Step "done"
Stop-Transcript | Out-Null
</powershell>
