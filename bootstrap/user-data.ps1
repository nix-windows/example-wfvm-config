<powershell>
# First boot of a stock Windows Server instance, as SYSTEM (EC2Launch v2 runs this user data
# once): install Nix from the provisional MSI, build this configuration from GitHub at a fixed
# revision, and apply it. Everything goes to C:\ProgramData\wfvm-bootstrap.log, which SSM can
# read (`Get-Content C:\ProgramData\wfvm-bootstrap.log -Tail 50`). launch.sh fills in the
# @...@ values.
$ErrorActionPreference = "Stop"
$log = "C:\ProgramData\wfvm-bootstrap.log"
Start-Transcript -Path $log -Append | Out-Null

$msi = "@msi@"
$config = "github:nix-windows/example-wfvm-config/@rev@"
$extraConf = @'
@extraNixConf@
'@

function Step($what) { "== $(Get-Date -Format s) $what" }

Step "installing Nix from $msi"
$p = Start-Process msiexec.exe -Wait -PassThru -ArgumentList "/i", $msi, "/qn", "/l*v", "C:\ProgramData\nix-install.log"
if ($p.ExitCode -ne 0) { throw "msiexec exited with $($p.ExitCode); see C:\ProgramData\nix-install.log" }

# Nix from its store path rather than the default profile's bin: the profile's nix.exe is a
# symlink to a launcher, which before repkgs' launcher fix (41f24be) cannot find its record
# from a profile. Also, this process started before the MSI put that bin on the machine PATH
$nix = Get-ChildItem C:\ProgramData\nix\store -Directory |
  Where-Object { $_.Name -match '^[0-9a-z]{32}-nix$' -and (Test-Path "$($_.FullName)\bin\nix.exe") } |
  Select-Object -First 1 | ForEach-Object { "$($_.FullName)\bin\nix.exe" }
if (-not $nix) { throw "no nix in the store after the MSI" }
& $nix --version

if ($extraConf.Trim()) {
  Step "extra nix.conf (substituters)"
  Add-Content -Path "C:\ProgramData\nix\conf\nix.conf" -Value $extraConf
}

Step "building $config"
& $nix --extra-experimental-features "nix-command flakes" build $config --cores 0 -L -o C:\ProgramData\wfvm-current
if ($LASTEXITCODE -ne 0) { throw "nix build exited with $LASTEXITCODE" }

Step "activating"
& cmd.exe /c C:\ProgramData\wfvm-current\bin\wfvm-activate.cmd
if ($LASTEXITCODE -ne 0) { throw "wfvm-activate exited with $LASTEXITCODE" }

Step "done"
Stop-Transcript | Out-Null
</powershell>
