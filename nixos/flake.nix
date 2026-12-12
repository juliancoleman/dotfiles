{
  description = "Julian's NixOS build with Niri + Quickshell";
  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    apple-silicon = {
      url = "github:nix-community/nixos-apple-silicon";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    qs = {
      url = "path:../qs";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    omp = {
      url = "github:can1357/oh-my-pi";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs = { nixpkgs, home-manager, ... }@inputs:
  let
    # A host is its own configuration plus the shared Home Manager setup.
    mkHost = { system, modules }: nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs; };
      modules = modules ++ [
        home-manager.nixosModules.home-manager
        {
          home-manager = {
            useGlobalPkgs = true;
            useUserPackages = true;
            users.julian = ./shared/home.nix;
            backupFileExtension = "backup";
            extraSpecialArgs = { inherit inputs; };
          };
        }
      ];
    };
  in {
    # Desktop — Nvidia GTX 1080, B450 Tomahawk Max
    nixosConfigurations.desktop = mkHost {
      system = "x86_64-linux";
      modules = [ ./hosts/desktop/configuration.nix ];
    };
    # MacBook Pro — Apple M2 Pro, Asahi Linux
    nixosConfigurations.macbook-pro = mkHost {
      system = "aarch64-linux";
      modules = [ ./hosts/macbook/configuration.nix ];
    };
    # The same MacBook on Asahi's developer kernel, to try a display over USB-C. An experiment: see
    # hosts/macbook/usbc-display.nix before using it.
    nixosConfigurations.macbook-pro-usbc = mkHost {
      system = "aarch64-linux";
      modules = [ ./hosts/macbook/configuration.nix ./hosts/macbook/usbc-display.nix ];
    };
    # TEMPORARY: the two above, able to restart with nobody at the laptop (hosts/macbook/unattended.nix).
    nixosConfigurations.macbook-pro-unattended = mkHost {
      system = "aarch64-linux";
      modules = [ ./hosts/macbook/configuration.nix ./hosts/macbook/unattended.nix ];
    };
    nixosConfigurations.macbook-pro-usbc-unattended = mkHost {
      system = "aarch64-linux";
      modules = [
        ./hosts/macbook/configuration.nix
        ./hosts/macbook/usbc-display.nix
        ./hosts/macbook/unattended.nix
      ];
    };
  };
}
