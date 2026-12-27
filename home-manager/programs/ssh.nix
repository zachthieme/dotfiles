# SSH configuration
{
  config,
  lib,
  pkgs,
  ...
}: let
  keys = config.dotfiles.ssh.authorizedKeys;
  keyFile = pkgs.writeText "dotfiles-authorized-keys" (lib.concatStringsSep "\n" keys + "\n");
in {
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;
    # Type a key's passphrase once: the agent keeps the unlocked key, and on
    # macOS UseKeychain stores the passphrase so later sessions (and reboots)
    # unlock it silently. UseKeychain is Apple-only; Linux ssh rejects it.
    settings."*" =
      {AddKeysToAgent = "yes";}
      // lib.optionalAttrs pkgs.stdenv.isDarwin {UseKeychain = "yes";};
  };

  # Linux has no system module, so authorized keys are written from Home
  # Manager. Not a home.file symlink: sshd's StrictModes rejects a key file
  # whose path runs through the group-writable /nix/store. Instead the keys are
  # kept as a marked block inside a real ~/.ssh/authorized_keys, so lines added
  # by hand (or ssh-copy-id) outside the block survive every switch.
  home.activation.authorizedKeys = lib.mkIf (pkgs.stdenv.isLinux && keys != []) (
    lib.hm.dag.entryAfter ["writeBoundary"] ''
      file="$HOME/.ssh/authorized_keys"
      begin="# BEGIN dotfiles (hosts/definitions.nix) — edits inside this block are overwritten"
      end="# END dotfiles"
      tmp=$(mktemp)
      {
        if [ -f "$file" ]; then
          ${pkgs.gawk}/bin/awk -v b="$begin" -v e="$end" '$0 == b {skip = 1; next} $0 == e {skip = 0; next} !skip' "$file"
        fi
        echo "$begin"
        cat ${keyFile}
        echo "$end"
      } > "$tmp"
      run mkdir -p "$HOME/.ssh"
      run chmod 700 "$HOME/.ssh"
      run install -m 600 "$tmp" "$file"
      rm -f "$tmp"
    ''
  );
}
