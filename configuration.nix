# This machine's WFVM configuration: the shared Windows machine on EC2 the Windows port is
# developed on (a pet, not cattle), configured in situ, from inside it. Our machine, not part
# of WFVM, so it lives here rather than in WFVM's repository, like NixOS' /etc/nixos. What was
# set up by hand moves here bit by bit, harmless parts first. Apply with:
#   nix build github:nix-windows/example-wfvm-config, then result\bin\wfvm-activate.cmd
# WFVM and repkgs come from flake.nix's inputs, so a bare machine needs only Nix to apply it
{ wfvm, repkgs }:

let
  # an account's public keys as GitHub serves them, pinned by hash: keys added or removed there
  # show up here as a hash mismatch, to be looked at before they are let in
  githubKeys =
    user: sha256:
    builtins.filter (l: builtins.isString l && l != "") (
      builtins.split "\n" (
        builtins.readFile (
          builtins.fetchurl {
            url = "https://github.com/${user}.keys";
            inherit sha256;
          }
        )
      )
    );
in
wfvm.inSitu {
  layers = [
    # what repkgs needs of Nix, and profiles in Nix's state directory, as on Unix with XDG base
    # directories, rather than ~\.nix-profile
    (wfvm.layers.nix-conf ''
      experimental-features = nix-command ca-derivations dynamic-derivations recursive-nix
      use-xdg-base-directories = true
    '')
    # claude, git's tools and the release Nix were put here by hand; the user profile's bin
    # where use-xdg-base-directories puts it
    (wfvm.layers.user-path [
      "%USERPROFILE%\\.local\\bin"
      "%LOCALAPPDATA%\\nix\\state\\profile\\bin"
    ])
    # software for every user, in the shared profile, whose bin leads the machine PATH: git,
    # busybox-w32 for the sh git runs, and Nix itself, built natively by repkgs
    (wfvm.layers.system-packages [
      repkgs.git
      repkgs.busybox-w32
      repkgs.nix
    ])
    (wfvm.layers.machine-path [ "%ProgramData%\\nix\\var\\nix\\profiles\\default\\bin" ])
    # the compile cache every repkgs build uses, from boot on
    wfvm.layers.jigd
    # the Nix daemon for the machine's store, ready for `store = daemon`
    wfvm.layers.nix-daemon
    # off for build speed, for now: Defender scans every file and program a build touches
    (wfvm.layers.defender-realtime false)
    # administrators elevate without a prompt; local administrators' network logons filtered
    (wfvm.layers.uac {
      ConsentPromptBehaviorAdmin = 0;
      LocalAccountTokenFilterPolicy = 0;
    })
    # who may log in, as an administrator, by key
    (wfvm.layers.users {
      jcericson = {
        admin = true;
        keys = githubKeys "Ericson2314" "0x0iq5p8w9caki1vz22sp0hymhid8hmmmm66i8z6laacd4hj2dqw";
      };
    })
    # nothing of jcericson's own: everything is in the shared profile. After `users`, which
    # makes the account
    (wfvm.layers.user-packages "jcericson" [ ])
    # repkgs' sshd on port 22, in place of Windows' own (stopped and disabled, not removed)
    (wfvm.layers.disable-service "sshd")
    (wfvm.layers.sshd { })
  ];
}
