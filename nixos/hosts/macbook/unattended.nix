# TEMPORARY (2026-12-11): restarts with nobody at the laptop, to try a kernel. Goes away with the trial.
#
# A restart normally stops at the disk passphrase, typed on the laptop's own keyboard. While this is in:
#   - The disk also opens with a key file carried in the initrd, which sits on the unencrypted boot
#     partition: whoever holds the laptop can open the disk. The key has its own slot and is not the
#     passphrase. Ending it: `sudo cryptsetup luksRemoveKey <partition> /var/lib/secrets/trial-unlock.key`,
#     delete that file, and rebuild the normal host so the initrd no longer carries it.
#   - A new boot entry that never finishes starting gets three tries before the boot menu passes over it,
#     and a kernel that panics restarts after 30 s rather than sitting there.
#   - trial-guard: a system that starts but is not confirmed within 15 minutes (`touch
#     /run/trial-confirmed`, over ssh) goes back to the entry named in /boot/loader/trial-fallback, with
#     the saved /boot/m1n1/boot.bin.good, and restarts. Once only: it deletes that file first.
{ pkgs, ... }:
{
  boot.initrd.secrets."/trial-unlock.key" = "/var/lib/secrets/trial-unlock.key";
  boot.initrd.luks.devices.cryptroot.keyFile = "/trial-unlock.key";

  boot.loader.systemd-boot.bootCounting.enable = true;
  boot.kernelParams = [ "panic=30" ];

  systemd.services.trial-guard = {
    description = "Go back to the last good system when a trial start is not confirmed";
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.coreutils ];
    serviceConfig.Type = "exec";
    script = ''
      fallback=/boot/loader/trial-fallback
      [ -s "$fallback" ] || exit 0
      sleep 900
      [ -e /run/trial-confirmed ] && exit 0
      entry=$(cat "$fallback")
      [ -e "/boot/loader/entries/$entry" ] || exit 0
      rm -f "$fallback"
      if [ -e /boot/m1n1/boot.bin.good ]; then
        cp /boot/m1n1/boot.bin.good /boot/m1n1/boot.bin.new
        mv /boot/m1n1/boot.bin.new /boot/m1n1/boot.bin
      fi
      printf 'timeout 5\ndefault %s\nconsole-mode keep\n' "$entry" > /boot/loader/loader.conf.new
      mv /boot/loader/loader.conf.new /boot/loader/loader.conf
      sync
      systemctl reboot
    '';
  };
}
