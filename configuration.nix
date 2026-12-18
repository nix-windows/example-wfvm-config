# This machine's WFVM configuration: the shared Windows machine on EC2 the Windows port is
# developed on (a pet, not cattle), configured in situ, from inside it. Our machine, not part
# of WFVM, so it lives here rather than in WFVM's repository, like NixOS' /etc/nixos. What was
# set up by hand moves here bit by bit, harmless parts first. Apply with:
#   nix build github:nix-windows/example-wfvm-config, then result\bin\wfvm-activate.cmd
# (`-DryRun` first, to see what it would change). WFVM and repkgs come from flake.nix's inputs,
# so a bare machine needs only Nix to apply it
{
  wfvm,
  repkgs,
  repkgs-msvc,
  spreadsheet-torch-xll,
}:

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
wfvm.system {

  # what repkgs needs of Nix, and profiles in Nix's state directory, as on Unix with XDG base
  # directories, rather than ~\.nix-profile
  nix.conf = ''
    experimental-features = nix-command ca-derivations dynamic-derivations recursive-nix flakes
    use-xdg-base-directories = true
  '';

  # builds (every Nix process, and the builders under it) at below-normal CPU priority and low
  # I/O priority, so RDP sessions stay responsive while builds saturate the machine
  nix.priority = {
    cpu = "BelowNormal";
    io = "Low";
  };

  # software for every user, in the shared profile, whose bin leads the machine PATH: git,
  # busybox-w32 for the sh git runs, Nix itself, and Quake (Chocolate Quake with LibreQuake's
  # free data, software-rendered), built natively by repkgs; and Claude Code, Anthropic's
  # Windows build as it publishes it
  environment.systemPackages = [
    repkgs.git
    repkgs.busybox-w32
    repkgs.nix
    repkgs.quake
    repkgs.claude-code
  ];

  # who may log in, as an administrator, by key. In their own profile, only what is theirs
  # alone: the Excel add-in their Excel loads (below); everything else is in the shared one.
  # Its bin is on their PATH
  users.jcericson = {
    admin = true;
    keys = githubKeys "Ericson2314" "0x0iq5p8w9caki1vz22sp0hymhid8hmmmm66i8z6laacd4hj2dqw";
    # spreadsheet-torch.xll and its .ini, at the profile's top
    packages = [ spreadsheet-torch-xll ];
    # dark mode, for apps and for Windows itself (taskbar, Start)
    registry."Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize" = {
      AppsUseLightTheme = 0;
      SystemUsesLightTheme = 0;
    };
    # Office (Excel) follows Windows' theme: 6 is "Use system setting"
    registry."Software\\Microsoft\\Office\\16.0\\Common"."UI Theme" = 6;
    # Excel's "Trust access to the VBA project object model": xlwings writes its worksheet
    # functions' VBA wrappers into a workbook through it
    registry."Software\\Microsoft\\Office\\16.0\\Excel\\Security".AccessVBOM = 1;
    # Excel loads the add-ins named by OPEN, OPEN1, OPEN2, … at startup, each a quoted path:
    # the XLL through their profile, a path that stays put across rebuilds (the .ini read
    # beside it). Excel rewrites these values itself when add-ins are toggled in its dialog
    registry."Software\\Microsoft\\Office\\16.0\\Excel\\Options".OPEN =
      ''"C:\Users\jcericson\AppData\Local\nix\state\profile\spreadsheet-torch.xll"'';
  };

  # RDP logons with the same SSH keys (github:nix-windows/rdp-pubkey)
  rdp-pubkey.enable = true;

  # the compile cache every repkgs build uses, from boot on
  jigd.enable = true;

  # the Nix daemon for the machine's store, ready for `store = daemon`
  nix-daemon.enable = true;

  # off for build speed, for now: Defender scans every file and program a build touches
  defender.realtime = false;

  # administrators elevate without a prompt; local administrators' network logons filtered; no
  # Ctrl+Alt+Del at the logon screen, which a VNC viewer's own desktop would take for itself
  registry."HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Policies\\System" = {
    ConsentPromptBehaviorAdmin = 0;
    LocalAccountTokenFilterPolicy = 0;
    DisableCAD = 1;
  };

  # repkgs' sshd on port 22, in place of Windows' own (stopped and disabled, not removed)
  disabledServices = [ "sshd" ];
  sshd.enable = true;

  # TightVNC on the console session, listening on 127.0.0.1:5900 only and without a VNC password:
  # it is reached through SSH (`ssh -L 5900:localhost:5900 ...`), so SSH keys are what let one in
  services.tightvnc = {
    program = "${repkgs-msvc.tightvnc}\\bin\\tvnserver.exe";
    args = [ "-service" ];
  };

  # Office Home & Business 2024 (Word, Excel, PowerPoint, Outlook, OneNote), on the Current
  # channel and updating itself, as it was installed here by hand. Lower quality than the rest:
  # Microsoft's Click-to-Run installs whatever Microsoft serves, run only where it is not installed
  # yet (WFVM's README, "Impure settings"). Signing in to activate it stays by hand
  impure.office = {
    products = [ "HomeBusiness2024Retail" ];
    languages = [ "en-us" ];
    channel = "Current";
  };

  # NVIDIA's data-center GPU driver, for GPU support. Installed on a matching GPU when there is
  # one, only staged in the driver store otherwise
  drivers = [ repkgs.nvidia-driver ];

  # every user's PowerShell: Ctrl+D on an empty line exits, as in a Unix shell (PSReadLine, the line
  # editor, loads in interactive sessions only)
  files."%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\profile.ps1".text = ''
    if (Get-Module PSReadLine) {
      Set-PSReadLineKeyHandler -Chord Ctrl+d -Function DeleteCharOrExit
    }
  '';

  # PowerShell, not cmd.exe, for SSH sessions
  registry."HKLM:\\SOFTWARE\\OpenSSH".DefaultShell =
    "C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe";

  registry."HKLM:\\SOFTWARE\\TightVNC\\Server" = {
    LoopbackOnly = 1;
    AllowLoopback = 1;
    RfbPort = 5900;
    AcceptHttpConnections = 0;
    UseVncAuthentication = 0;
  };
}
