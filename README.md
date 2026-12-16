# example-wfvm-config

The configuration of one real Windows machine, a shared build machine for the Windows port of
Nix and [repkgs](https://github.com/obsidiansystems/repkgs/tree/windows-slop-fixes), written
with [WFVM](https://github.com/obsidiansystems/wfvm/tree/repkgs)'s in-situ mode. It is public as
an example of configuring Windows the NixOS way: a declarative description, built by Nix into
one activation script that brings the machine to it.

**Highly provisional**, like everything it builds on: Nix on Windows, repkgs' Windows packages
and WFVM's in-situ mode are all work in progress.

## What is here

- `configuration.nix`: the machine, as `wfvm.system { ... }`: Nix's settings, software for
  everyone and per user, accounts and their SSH keys, services (jigd, the Nix daemon, sshd),
  firewall rules, registry values, Windows services to disable.
- `flake.nix`: WFVM and repkgs as inputs, pinned by `flake.lock`, so nothing but Nix is needed
  to build it.
- `bootstrap/`: setting up a fresh Windows machine from nothing, on AWS.

## Applying it to a machine with Nix

As an administrator, on Windows:

```powershell
nix build github:nix-windows/example-wfvm-config -o C:\ProgramData\wfvm-next
C:\ProgramData\wfvm-next\bin\wfvm-activate.cmd -DryRun   # what it would change
C:\ProgramData\wfvm-next\bin\wfvm-activate.cmd
```

Activating again changes only what differs. Each activation is a generation of
`C:\ProgramData\nix\var\nix\profiles\wfvm`; to roll back, activate an older one
(`...\profiles\wfvm-<n>-link\bin\wfvm-activate.cmd`). Services and firewall rules a newer
generation no longer declares are removed; accounts never are.

Activation restarts sshd when its build changes, so over SSH, have another way in (a console,
or AWS SSM) in case it does not come back.

## A fresh machine

```sh
BESIDE=<an existing instance> bootstrap/launch.sh <name> [<rev>]
bootstrap/watch.sh <instance-id>
```

`launch.sh` starts a stock Windows Server instance beside an existing one (its subnet, security
group and an instance profile that allows SSM), in whatever account and region the AWS CLI is
set up for. Its user data unpacks a bootstrap Nix into `C:\Program Files\Nix\bin`, builds this
configuration at the given revision and activates it, logging to
`C:\ProgramData\wfvm-bootstrap.log`. `watch.sh` follows that log through SSM, without SSH.

By default the bootstrap substitutes from the existing machine's binary cache (an S3 bucket
readable only from its VPC); without it, the first build compiles everything from repkgs' seed,
which takes hours.
