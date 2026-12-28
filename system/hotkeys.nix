# macOS system shortcuts that nix-darwin has no named option for. They live in
# com.apple.symbolichotkeys under undocumented numbered IDs, read off a Mac on
# macOS 27.2; a future release may renumber them. Only these IDs are written
# (defaults write -dict-add), so all other system shortcuts are left alone.
{config, ...}: let
  user = config.local.username;
  # XML plist syntax so numbers are stored as integers and enabled as a
  # boolean; the short '{ enabled = 0; ... }' syntax stores strings, which
  # macOS ignores.
  hotkey = id: enabled: ascii: code: mods: ''
    defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add ${toString id} '<dict><key>enabled</key>${
      if enabled
      then "<true/>"
      else "<false/>"
    }<key>value</key><dict><key>parameters</key><array><integer>${toString ascii}</integer><integer>${toString code}</integer><integer>${toString mods}</integer></array><key>type</key><string>standard</string></dict></dict>'
  '';
in {
  system.activationScripts.postActivation.text = ''
    echo "Setting system shortcuts for ${user}..."
    sudo -u ${user} /bin/bash <<'SYSTEM_HOTKEYS'
    # 263: Siri / Visual Intelligence screen capture on cmd-shift-space. Off, so
    # Homerow can use cmd-shift-space. (32 = space, 49 = its key code,
    # 1179648 = cmd + shift.)
    ${hotkey 263 false 32 49 1179648}
    /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    SYSTEM_HOTKEYS
  '';
}
