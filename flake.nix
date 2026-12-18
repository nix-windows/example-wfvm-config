{
  description = "WFVM configuration of the shared Windows machine on EC2";

  inputs = {
    # `impure.office`: Office by Click-to-Run, unpinned
    wfvm = {
      url = "github:obsidiansystems/wfvm/repkgs";
      # one repkgs for WFVM, the plugin and the packages here, so they are one build. As a
      # flake (WFVM takes it as a plain source), for the plugin's `dev`, which follows
      # `repkgs/nixpkgs`
      inputs.repkgs.follows = "repkgs";
    };
    repkgs.url = "github:obsidiansystems/repkgs/windows-slop-fixes";
    # the Excel add-in (XLL) of spreadsheet-python-gpu-plugin
    spreadsheet = {
      url = "github:obsidiansystems/spreadsheet-python-gpu-plugin";
      inputs.repkgs.follows = "repkgs";
    };
  };

  outputs =
    {
      wfvm,
      repkgs,
      spreadsheet,
      ...
    }:
    let
      # WFVM's own outputs are for its Linux VM tooling; in situ it runs on Windows
      system = "x86_64-windows";
    in
    {
      packages.${system} = {
        default = import ./configuration.nix {
          wfvm = import "${wfvm}/wfvm" { inherit repkgs system; };
          repkgs = import repkgs { inherit system; };
          # the packages that build for the msvc ABI only, from Visual Studio projects
          repkgs-msvc = import repkgs {
            inherit system;
            platform = "x86_64-windows-msvc";
          };
          spreadsheet-torch-xll = spreadsheet.packages.${system}.xll;
        };
      };
    };
}
