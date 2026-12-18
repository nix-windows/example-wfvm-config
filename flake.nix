{
  description = "WFVM configuration of the shared Windows machine on EC2";

  inputs = {
    # per-user registry values (dark mode), on list-valued ones (REG_MULTI_SZ, for rdp-pubkey)
    wfvm.url = "github:obsidiansystems/wfvm/user-registry";
    # WFVM's repkgs, so layers and packages here are one build
    repkgs.follows = "wfvm/repkgs";
    # RDP logon with SSH keys (an LSA security package and a credential provider)
    rdp-pubkey = {
      url = "github:nix-windows/rdp-pubkey";
      flake = false;
    };
  };

  outputs =
    {
      wfvm,
      repkgs,
      rdp-pubkey,
      ...
    }:
    let
      # WFVM's own outputs are for its Linux VM tooling; in situ it runs on Windows
      system = "x86_64-windows";
      # rdp-pubkey, out of repkgs' tree
      rdppk =
        (import repkgs {
          inherit system;
          packages.rdp-pubkey = "${rdp-pubkey}/nix";
        }).rdp-pubkey;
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
          rdp-pubkey = import "${rdp-pubkey}/nix/wfvm.nix";
          rdp-pubkey-package = rdppk;
        };
        rdp-pubkey = rdppk;
      };
    };
}
