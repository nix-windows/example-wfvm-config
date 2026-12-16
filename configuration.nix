# This machine's WFVM configuration: the shared Windows machine on EC2 the Windows port is
# developed on (a pet, not cattle), configured in situ, from inside it. Our machine, not part
# of WFVM, so it lives here rather than in WFVM's repository, like NixOS' /etc/nixos. What was
# set up by hand moves here bit by bit, harmless parts first. Apply with:
#   nix-build configuration.nix, then <out>\bin\wfvm-activate.cmd
let
  # the checkouts it is built from; rooted at the current drive, as this config is shared and so
  # no longer sits next to them
  wfvm = import /Users/jcericson/wfvm/wfvm {
    repkgs = /Users/jcericson/repkgs;
    system = "x86_64-windows";
  };
  repkgs = import /Users/jcericson/repkgs { system = "x86_64-windows"; };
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
    # software for every user, in the shared profile, whose bin leads the machine PATH: git, and
    # busybox-w32 for the sh git runs
    (wfvm.layers.system-packages [
      repkgs.git
      repkgs.busybox-w32
    ])
    (wfvm.layers.machine-path [ "%ProgramData%\\nix\\var\\nix\\profiles\\default\\bin" ])
    # the compile cache every repkgs build uses, from boot on
    wfvm.layers.jigd
  ];
}
