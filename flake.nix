{
  description = "WFVM configuration of the shared Windows machine on EC2";

  inputs = {
    wfvm.url = "github:obsidiansystems/wfvm/repkgs";
    # WFVM's repkgs, so layers and packages here are one build
    repkgs.follows = "wfvm/repkgs";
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
