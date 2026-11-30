{ den, ... }:
{
  den.aspects.zot = {
    includes = [ den.aspects.caddy den.aspects.secrets ];

    nixos = { config, pkgs, ... }:
      let
        # Pocket ID group whose members may push; everyone else who logs in can only pull.
        admins = "registry-admins";
        all = [ "read" "create" "update" "delete" ];
        zotConfig = pkgs.writeText "zot.json" (builtins.toJSON {
          distSpecVersion = "1.1.1";
          storage = { rootDirectory = "/var/lib/zot"; dedupe = true; gc = true; };
          http = {
            address = "0.0.0.0";
            port = "5000";
            externalUrl = "https://cr.exner.dev";
            compat = [ "docker2s2" ]; # accept docker-format manifests, not just OCI
            auth = {
              apikey = true; # docker login uses a key generated in the UI
              openid.providers.oidc = {
                name = "Pocket ID";
                issuer = "https://id.exner.dev";
                credentialsFile = "/etc/zot/oidc.json";
                scopes = [ "openid" "profile" "email" "groups" ];
              };
            };
            accessControl = {
              repositories."**" = {
                policies = [{ groups = [ admins ]; actions = all; }];
                defaultPolicy = [ "read" ];
              };
              adminPolicy = { groups = [ admins ]; actions = all; };
            };
          };
          extensions = { search.enable = true; ui.enable = true; };
        });
      in
      {
        # {"clientid":"…","clientsecret":"…"} from the Pocket ID OIDC client
        sops.secrets.zot.restartUnits = [ "podman-zot.service" ];

        # ponytail: not in nixpkgs, so run the upstream image; bump the tag to upgrade
        virtualisation.oci-containers.containers.zot = {
          image = "ghcr.io/project-zot/zot-linux-amd64:v2.1.23";
          ports = [ "127.0.0.1:5000:5000" ];
          volumes = [
            "${zotConfig}:/etc/zot/config.json:ro"
            "${config.sops.secrets.zot.path}:/etc/zot/oidc.json:ro"
            "/var/lib/zot:/var/lib/zot"
          ];
        };
        systemd.tmpfiles.rules = [ "d /var/lib/zot 0700 root root -" ];

        services.caddy.virtualHosts."cr.exner.dev".extraConfig = ''
          reverse_proxy localhost:5000
        '';
      };
  };
}
