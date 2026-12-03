# This machine's WFVM configuration: the shared Windows machine on EC2 the Windows port is
# developed on (a pet, not cattle), configured in situ, from inside it. Our machine, not part
# of WFVM, so it lives here rather than in WFVM's repository, like NixOS' /etc/nixos. What was
# set up by hand moves here bit by bit, harmless parts first. Apply with:
#   nix-build configuration.nix, then <out>\bin\wfvm-activate.cmd
let
  wfvm = import ../wfvm/wfvm {
    repkgs = ../repkgs;
    system = "x86_64-windows";
  };
in
wfvm.inSitu {
  layers = [
    # what repkgs needs of Nix
    (wfvm.layers.nix-conf "experimental-features = nix-command ca-derivations dynamic-derivations recursive-nix")
    # claude, git's tools and the release Nix were put here by hand
    (wfvm.layers.user-path [ "%USERPROFILE%\\.local\\bin" ])
  ];
}
