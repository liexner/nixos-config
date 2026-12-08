{ ... }:
let
  # Home Assistant automation "NixOS upgrade notification" (automations.nix) pushes it to the phones.
  webhook = "http://localhost:8123/api/webhook/nixos-upgrade-02edc48bc11d3be0";
  # Must be running after an upgrade, or it's rolled back.
  critical = [ "home-assistant" "caddy" "tailscaled" ];
in
{
  den.aspects.auto-upgrade = {
    nixos = { config, lib, pkgs, ... }: {
      # Only the `tested` branch: CI moves it after main builds (.github/workflows/eval.yml).
      system.autoUpgrade = {
        enable = true;
        flake = "github:liexner/nixos-config/tested";
        dates = "Tue 04:00";
        allowReboot = true;
      };

      systemd.services.nixos-upgrade = {
        onSuccess = [ "nixos-upgrade-check.service" ];
        onFailure = [ "nixos-upgrade-notify@failed.service" ];
      };

      # ponytail: only checks after a live switch; a kernel bump reboots first and skips this.
      # Add a boot-time check if a bad reboot ever bites.
      systemd.services.nixos-upgrade-check = {
        path = [ config.nix.package pkgs.systemd ];
        serviceConfig.Type = "oneshot";
        script = ''
          for _ in $(seq 30); do
            systemctl is-active --quiet ${lib.concatStringsSep " " critical} && exit 0
            sleep 10
          done
          down=$(for u in ${lib.concatStringsSep " " critical}; do systemctl is-active --quiet "$u" || echo "$u"; done)
          echo "still down after 5 min: $down, rolling back"
          nix-env --profile /nix/var/nix/profiles/system --rollback
          /nix/var/nix/profiles/system/bin/switch-to-configuration switch
          systemctl start "nixos-upgrade-notify@rolled-back.service"
          exit 1
        '';
      };

      # %i: failed | rolled-back. Retries ride out HA restarting after a rollback.
      systemd.services."nixos-upgrade-notify@" = {
        path = [ pkgs.curl ];
        serviceConfig.Type = "oneshot";
        scriptArgs = "%i";
        script = ''
          curl -fsS --retry 30 --retry-connrefused --retry-delay 10 \
            -H 'Content-Type: application/json' \
            -d "{\"message\": \"elitedesk upgrade $1, see journalctl -u nixos-upgrade -u nixos-upgrade-check\"}" \
            ${webhook}
        '';
      };
    };
  };
}
