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

    # Screenshot shortcuts, all off: AeroSpace uses cmd-shift-<n> (move window to
    # workspace n) and cmd-shift-ctrl-<n> (move and follow). Screenshot.app and
    # the Screenshot toolbar still work from Launchpad/Spotlight.
    # (1179648 = cmd+shift, 1441792 = cmd+shift+ctrl; key codes 20/21/22/23 = 3/4/6/5.)
    ${hotkey 28 false 51 20 1179648}  # cmd-shift-3: save picture of screen
    ${hotkey 29 false 51 20 1441792}  # ctrl-cmd-shift-3: copy picture of screen
    ${hotkey 30 false 52 21 1179648}  # cmd-shift-4: save picture of selected area
    ${hotkey 31 false 52 21 1441792}  # ctrl-cmd-shift-4: copy picture of selected area
    ${hotkey 184 false 53 23 1179648} # cmd-shift-5: screenshot and recording options
    ${hotkey 181 false 54 22 1179648} # cmd-shift-6: save picture of the Touch Bar
    ${hotkey 182 false 54 22 1441792} # ctrl-cmd-shift-6: copy picture of the Touch Bar
    # 261: Ask Siri about selected area, default cmd-shift-6. Off: AeroSpace
    # needs cmd-shift-6. (54 = 6, 22 = its key code.)
    ${hotkey 261 false 54 22 1179648}
    /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    SYSTEM_HOTKEYS
  '';
}
