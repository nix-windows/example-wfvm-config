# example-wfvm-config

The configuration of one real Windows machine, a shared build machine for the Windows port of Nix and [repkgs], written with [WFVM]'s in-situ mode.
It is public as an example of configuring Windows the NixOS way: a declarative description, built by Nix into one activation script that brings the machine to it.

[repkgs]: https://github.com/obsidiansystems/repkgs/tree/windows-slop-fixes
[WFVM]: https://github.com/obsidiansystems/wfvm/tree/repkgs

**Highly provisional**, like everything it builds on: Nix on Windows, repkgs' Windows packages and WFVM's in-situ mode are all work in progress.

## What is here

- `configuration.nix`: the machine, as `wfvm.system { ... }`:
  Nix's settings, software for everyone and per user, accounts and their SSH keys, services (jigd, the Nix daemon, sshd), firewall rules, registry values, Windows services to disable.

- `flake.nix`: WFVM and repkgs as inputs, pinned by `flake.lock`, so nothing but Nix is needed to build it.

- `bootstrap/`: setting up a fresh Windows machine from nothing, on AWS.

## Applying it to a machine with Nix

As an administrator, on Windows:

```powershell
nix --extra-experimental-features "nix-command flakes" build github:nix-windows/example-wfvm-config
.\result\bin\wfvm-activate.cmd -DryRun   # what it would change
.\result\bin\wfvm-activate.cmd
```

Activating again changes only what differs.
Each activation is a generation of `C:\ProgramData\nix\var\nix\profiles\wfvm`; to roll back, activate an older one (`...\profiles\wfvm-<n>-link\bin\wfvm-activate.cmd`).
Services and firewall rules a newer generation no longer declares are removed; accounts never are.

Activation restarts sshd when its build changes, so over SSH, have another way in (a console, or AWS SSM) in case it does not come back.

## A fresh machine

```sh
BESIDE=<an existing instance> bootstrap/launch.sh <name> [<rev>]
bootstrap/watch.sh <instance-id>
```

`launch.sh` starts a stock Windows Server 2025 instance beside an existing one (its subnet, security group and an instance profile that allows SSM), in whatever account and region the AWS CLI is set up for, and prints its id.
`<rev>` defaults to this checkout's `HEAD`, which must be pushed.
`watch.sh` follows the bootstrap's log through SSM, without SSH, until it finishes or fails; then SSH in as one of the configuration's users, with their key.
A fresh machine has a new host key, and AWS reuses addresses, so for these short-lived instances skip checking it and keep it out of `known_hosts`:

```sh
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null <user>@<host>
```

The instance's user data, `bootstrap/user-data.ps1`, runs once at first boot, as SYSTEM:

1. Download the bootstrap Nix, an MSI of Nix's executables and DLLs, flat in `C:\Program Files\Nix\bin`: no PATH entry, no configuration, nothing in the store.
   It is used by full path, configured on its command line.

2. Turn off Defender's real-time protection, which otherwise makes building many times slower (the configuration keeps it off).

3. Build this configuration from GitHub at `<rev>`, substituting from the binary cache.

4. Activate it: from then on the machine is as `configuration.nix` says, with the store's own Nix on PATH and the bootstrap Nix unused.

Everything is logged to `C:\ProgramData\wfvm-bootstrap.log`.

### By hand

The same steps work on any Windows machine (Windows Server 2025 or Windows 11, x86-64), in an administrator PowerShell.
A fresh machine has no SSH until this is done: on AWS, open one through SSM (`aws ssm start-session --target <instance-id>`, with the Session Manager plugin), or use its console or RDP elsewhere.

```powershell
# 1. the bootstrap Nix
$msi = "https://github.com/obsidiansystems/nix/releases/download/nix-bootstrap-msi-windows-provisional-4/nix-bootstrap-x86_64.msi"
Invoke-WebRequest -UseBasicParsing -Uri $msi -OutFile $env:TEMP\nix-bootstrap.msi
Start-Process msiexec.exe -Wait -ArgumentList "/i", "$env:TEMP\nix-bootstrap.msi", "/qn"

# 2. optional, but builds crawl without it
Set-MpPreference -DisableRealtimeMonitoring $true

# 3. build; add the cache's two lines (from `bootstrap/launch.sh`) inside its VPC
$env:NIX_CONFIG = "experimental-features = nix-command flakes ca-derivations dynamic-derivations recursive-nix"
& "C:\Program Files\Nix\bin\nix.exe" build github:nix-windows/example-wfvm-config --cores 0 --max-jobs auto -L

# 4. activate
.\result\bin\wfvm-activate.cmd
```

Then open a new shell, so it gets the new machine PATH: `nix` and `git` come from the store.

### Even more by hand: an AWS instance, through SSM

Everything `launch.sh` and the user data do, one step at a time.
First a stock instance, with no user data, beside an existing one (for its subnet, security group, and an instance profile that allows SSM).
The same in bash and fish:

```sh
export AWS_PROFILE=<profile>
export BESIDE=<an existing instance>

# the existing instance's subnet, security group and instance profile (its description as one
# line of JSON: fish splits a $(...) into its lines), and the newest stock Windows Server 2025 image
export BESIDE_JSON=$(aws ec2 describe-instances --instance-ids $BESIDE \
  --query 'Reservations[0].Instances[0]' | jq -c .)
export SUBNET=$(echo $BESIDE_JSON | jq -r .SubnetId)
export SG=$(echo $BESIDE_JSON | jq -r '.SecurityGroups[0].GroupId')
export PROFILE_ARN=$(echo $BESIDE_JSON | jq -r .IamInstanceProfile.Arn)
export AMI=$(aws ssm get-parameter --output text --query Parameter.Value \
  --name /aws/service/ami-windows-latest/Windows_Server-2025-English-Full-Base)

# the new instance
export I=$(aws ec2 run-instances --image-id $AMI --instance-type c7i.4xlarge \
  --subnet-id $SUBNET --security-group-ids $SG --iam-instance-profile Arn=$PROFILE_ARN \
  --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=300,VolumeType=gp3,DeleteOnTermination=true}' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=wfvm-by-hand}]' \
  --query 'Instances[0].InstanceId' --output text)
```

SSM sees the instance a few minutes after it boots; until then a session cannot connect.
Wait for it (bash; in fish, `while test (...) != Online; sleep 15; end`), then open a PowerShell on it, as an administrator:

```bash
until [ "$(aws ssm describe-instance-information --filters Key=InstanceIds,Values=$I \
  --query 'InstanceInformationList[0].PingStatus' --output text)" = Online ]; do sleep 15; done
aws ssm start-session --target $I
```

Then, in that session, the steps of "By hand" above, with the binary cache (it is readable from inside the existing machine's VPC only):

```powershell
cd $env:USERPROFILE
$msi = "https://github.com/obsidiansystems/nix/releases/download/nix-bootstrap-msi-windows-provisional-4/nix-bootstrap-x86_64.msi"
Invoke-WebRequest -UseBasicParsing -Uri $msi -OutFile $env:TEMP\nix-bootstrap.msi
Start-Process msiexec.exe -Wait -ArgumentList "/i", "$env:TEMP\nix-bootstrap.msi", "/qn"
Set-MpPreference -DisableRealtimeMonitoring $true
$env:NIX_CONFIG = @"
experimental-features = nix-command flakes ca-derivations dynamic-derivations recursive-nix
substituters = https://nix-windows-cache-8864f11c.s3.us-east-1.amazonaws.com
trusted-public-keys = nix-windows-cache-1:sLtO+a5rYU5KN3/jSGLE3+O7yP19YJPsStLebQkpZNA=
"@
& "C:\Program Files\Nix\bin\nix.exe" build github:nix-windows/example-wfvm-config --cores 0 --max-jobs auto -L
.\result\bin\wfvm-activate.cmd
```

Now the machine has SSH, for the configuration's users; leave the SSM session (`exit`), find the address (`aws ec2 describe-instances --instance-ids $I --query 'Reservations[0].Instances[0].PublicIpAddress' --output text`), and SSH in as in "A fresh machine".
When done: `aws ec2 terminate-instances --instance-ids $I`.

### Trying it yourself

- **Accounts and keys.**
  The configuration creates its users with their SSH keys (from GitHub, pinned by hash).
  To log in to a machine you bootstrapped, fork this repository, add yourself under `users` in `configuration.nix` with `githubKeys "<you>" "<hash>"` (the hash Nix reports when it is wrong), push, and bootstrap your fork (change the `github:` reference in `bootstrap/user-data.ps1`, or in step 3 above).

- **The binary cache** is only readable from inside the existing machine's VPC.
  Elsewhere, leave it out and expect the first build to take hours, compiling everything from repkgs' seed.

- **For `launch.sh` and `watch.sh`:** the AWS CLI with credentials for the account, the Session Manager plugin for `watch.sh`, and an instance to launch beside (`BESIDE`), whose subnet, security group and instance profile (which must allow SSM) the new one reuses.

- **When done,** terminate the instance (`aws ec2 terminate-instances --instance-ids <id>`); its disk goes with it.

With the binary cache, the whole bootstrap takes under two minutes after the instance first boots: about 15 seconds for the bootstrap Nix, a minute to build (fetching about 200 paths), and 25 seconds to activate.

### The binary cache

The existing machine builds the configuration and copies its whole build closure, with signed realisations (the derivations are content-addressed), to an S3 bucket readable only from inside its VPC, through an S3 gateway endpoint.
`launch.sh` points the bootstrap at it (`EXTRA_NIX_CONF`, overridable) with its public key.
A revision whose build is not in the cache still works, but builds from repkgs' seed, which takes hours.
A machine only matches the cache when everything in its store came from the cache: one that has already built some derivations itself resolves later ones differently, and builds the rest too.

## Seeing the desktop (RDP, with SSH keys)

Remote Desktop logs on with the same SSH keys as SSH: no Windows password exists to type, set or leak.
Stock Windows can't do this: on a machine of its own, Remote Desktop takes either a plain password, or asymmetric keys by way of highly complicated infrastructure (smart cards, Windows Hello for Business, FIDO2 keys, with Active Directory and a certificate authority, or Microsoft Entra ID).

We use the power of declarative configuration with Nix to work around this.
We plug [rdp-pubkey], a [security package] and [credential provider] of our own, into Windows' own login machinery.
WFVM factors out all the setup involved (the package registered in LSA, the credential provider, the authorized keys, NLA), so this config just enables it with one line, `rdp-pubkey.enable = true;`, reproducibly, like every other setting here.
While the code still needs to be audited (like any vibe-coded work; see that project's README), the intent here is to make no security compromises.
For example, the newer Network Level Authentication stays on --- the key proves itself inside it.

[rdp-pubkey]: https://github.com/nix-windows/rdp-pubkey
[security package]: https://learn.microsoft.com/en-us/windows/win32/secauthn/ssp-aps-versus-ssps
[credential provider]: https://learn.microsoft.com/en-us/windows/win32/secauthn/credential-providers-in-windows

With the current configuration we have, port 3389 is not open to the outside, so tunnel through SSH first.
From Linux, with FreeRDP and rdp-pubkey's client (`rdp-pubkey-connect`, and the SSPI module `librdppk_sspi.so` it gives FreeRDP; see rdp-pubkey's README), the key in ssh-agent:

```sh
ssh -N -L 13389:localhost:3389 <user>@<host> &
RDPPK_RESTRICTED_ADMIN=1 rdp-pubkey-connect <user>@localhost:13389 -H <computer name> -k ~/.ssh/id_ed25519.pub
```

- `-H` is the machine's own (NetBIOS) computer name, which the logon is bound to (`hostname` on it).

- `RDPPK_RESTRICTED_ADMIN=1` is for administrators.
  The session is logged on from the NLA logon itself (Restricted Admin), and no credential is sent along at all.

- The key must be ed25519 or ECDSA (or a security key's), not RSA.

- Security packages load at boot, so a machine needs a reboot after the activation that first enables it.

## Applications: Quake and augmented Excel

Software comes from the configuration too, built natively by repkgs like everything else.

- Chocolate Quake with LibreQuake's free data

  Run `quake` for Chocolate Quake with LibreQuake's free data.
  It is modified so that its config and saves go to `%APPDATA%\chocolate-quake` rather than trying (and failing) to modify the store object containing Quake itself.

- [spreadsheet-python-gpu-plugin]

  Excel gets new worksheet functions backed by Python and PyTorch on the GPU, as provided by this project.
  (This is a flake input here, as opposed to a package upstream in repkgs, to indicate more of a "first-party software" workflow.)
  Its native Excel add-in (an XLL, with Python running inside Excel itself) is installed in `jcericson`'s profile, and the configuration tells Excel to load it at every start, so `=TORCH_DEVICE()` in any workbook shows the GPU.
  Office itself is declared too, under `impure.office`: unlike everything else here it comes from Microsoft's own installer, unpinned, and is marked as such.

[spreadsheet-python-gpu-plugin]: https://github.com/obsidiansystems/spreadsheet-python-gpu-plugin
