{
  description = "Nix config — home-manager (small start) + system-manager (sshd)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    system-manager = {
      url = "github:numtide/system-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    crit = {
      url = "github:tomasz-tomczyk/crit";
    };

    herdr = {
      url = "github:ogulcancelik/herdr";
    };

    # Nous Research's Hermes Agent (not in nixpkgs)
    hermes = {
      url = "github:NousResearch/hermes-agent";
    };
  };

  outputs = { self, nixpkgs, home-manager, system-manager, crit, herdr, hermes, ... }:
    let
      # hostModules: extra home-manager modules for that host only (hosts/*.nix).
      mkHome = { system, username, homeDirectory, hostModules ? [ ] }:
        home-manager.lib.homeManagerConfiguration {
          pkgs = import nixpkgs { inherit system; };
          extraSpecialArgs = {
            critPkg = crit.packages.${system}.default;
            herdrPkg = herdr.packages.${system}.default;
            hermesPkg = hermes.packages.${system}.default;
          };
          modules = [
            ./home.nix
            {
              home.username = username;
              home.homeDirectory = homeDirectory;
            }
          ] ++ hostModules;
        };
    in
    {
      # One entry per host. Entry names should match `hostname -s`;
      # the Makefile picks the matching entry automatically.
      homeConfigurations = {
        # Raspberry Pi 5 (Ubuntu)
        "masatonoguchi-raspi5" = mkHome {
          system = "aarch64-linux";
          username = "masatonoguchi";
          homeDirectory = "/home/masatonoguchi";
        };

        # WSL2 (Ubuntu)
        "EVO-X3" = mkHome {
          system = "x86_64-linux";
          username = "joe-re";
          homeDirectory = "/home/joe-re";
          hostModules = [ ./hosts/evo-x3.nix ];
        };

        # macOS — adjust entry name / system / username / homeDirectory per machine.
        # system: "aarch64-darwin" for Apple Silicon, "x86_64-darwin" for Intel.
        "macbook" = mkHome {
          system = "aarch64-darwin";
          username = "masatonoguchi";
          homeDirectory = "/Users/masatonoguchi";
        };
      };

      # system-manager: sshd (Linux only). Entry names match `hostname -s`,
      # like homeConfigurations; `default` stays as the Raspberry Pi's alias.
      systemConfigs =
        let
          mkSystem = { hostPlatform, sshUser }:
            system-manager.lib.makeSystemConfig {
              modules = [ ./modules/ssh.nix ];
              extraSpecialArgs = { inherit hostPlatform sshUser; };
            };
          raspi5 = mkSystem {
            hostPlatform = "aarch64-linux";
            sshUser = "masatonoguchi";
          };
        in
        {
          default = raspi5;
          "masatonoguchi-raspi5" = raspi5;

          # WSL2: reached from the Mac over Tailscale (Windows-side client,
          # networkingMode=mirrored).
          "EVO-X3" = mkSystem {
            hostPlatform = "x86_64-linux";
            sshUser = "joe-re";
          };
        };
    };
}
