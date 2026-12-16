{
  description = "WFVM configuration of the shared Windows machine on EC2";

  inputs = {
    repkgs = {
      url = "github:repkgs-org/repkgs/windows-slop-fixes";
      flake = false;
    };
    wfvm = {
      url = "github:obsidiansystems/wfvm/repkgs";
      # the config's repkgs, not the one WFVM's lock pins, so layers and packages are one build
      inputs.repkgs.follows = "repkgs";
    };
  };

  outputs =
    { wfvm, repkgs, ... }:
    let
      # WFVM's own outputs are for its Linux VM tooling; in situ it runs on Windows
      system = "x86_64-windows";
    in
    {
      packages.${system}.default = import ./configuration.nix {
        wfvm = import "${wfvm}/wfvm" { inherit repkgs system; };
        repkgs = import repkgs { inherit system; };
      };
    };
}
