# macOS window-tiling shortcuts (System Settings → Keyboard → Keyboard
# Shortcuts → Windows). macOS keeps them in com.apple.symbolichotkeys under
# numbered IDs. The IDs aren't documented by Apple: these were read off this
# Mac on macOS 27.2 and may move in a future release. If one stops working
# after an upgrade, set it once in System Settings, then find its new ID with:
#   plutil -convert json -o - ~/Library/Preferences/com.apple.symbolichotkeys.plist
#
# Only these IDs are written (defaults write -dict-add), so the other system
# shortcuts (Spotlight, screenshots, input sources...) are left alone. Changes
# made in System Settings are overwritten on the next rebuild: edit them here.
{
  lib,
  config,
  ...
}: let
  # Modifier bits macOS uses in the third parameter.
  modBits = {
    shift = 131072;
    ctrl = 262144;
    opt = 524288;
    cmd = 1048576;
    fn = 8388608;
  };

  # char: the key's character (null for arrows and other non-printing keys)
  # code: the key's virtual key code (h=4, j=38, k=40, l=37, m=46, p=35,
  #       c=8, r=15, left=123, right=124, down=125, up=126)
  shortcuts = [
    { id = 237; action = "Fill"; enabled = true; char = "m"; code = 46; mods = ["ctrl" "cmd"]; }
    { id = 240; action = "Left half"; enabled = true; char = "h"; code = 4; mods = ["ctrl" "cmd"]; }
    { id = 241; action = "Right half"; enabled = true; char = "l"; code = 37; mods = ["ctrl" "cmd"]; }
    { id = 242; action = "Top half"; enabled = true; char = "k"; code = 40; mods = ["ctrl" "cmd"]; }
    { id = 243; action = "Bottom half"; enabled = true; char = "j"; code = 38; mods = ["ctrl" "cmd"]; }
    { id = 235; action = "Zoom"; enabled = false; char = "p"; code = 35; mods = ["ctrl" "cmd"]; }
    { id = 238; action = "Center"; enabled = false; char = "c"; code = 8; mods = ["ctrl" "fn"]; }
    { id = 239; action = "Return to previous size"; enabled = false; char = "r"; code = 15; mods = ["ctrl" "fn"]; }
    { id = 248; action = "Arrange left and right"; enabled = false; char = null; code = 123; mods = ["shift" "ctrl" "fn"]; }
    { id = 249; action = "Arrange right and left"; enabled = false; char = null; code = 124; mods = ["shift" "ctrl" "fn"]; }
    { id = 250; action = "Arrange top and bottom"; enabled = false; char = null; code = 126; mods = ["shift" "ctrl" "fn"]; }
    { id = 251; action = "Arrange bottom and top"; enabled = false; char = null; code = 125; mods = ["shift" "ctrl" "fn"]; }
  ];

  ascii = c:
    if c == null
    then 65535
    else lib.strings.charToInt c;

  # XML plist syntax, so the numbers are stored as integers and enabled as a
  # boolean. The shorter '{ enabled = 1; ... }' syntax stores them as strings,
  # which macOS ignores.
  int = n: "<integer>${toString n}</integer>";
  entry = s: let
    mask = lib.foldl' (acc: m: acc + modBits.${m}) 0 s.mods;
    params = lib.concatMapStrings int [(ascii s.char) s.code mask];
    enabled =
      if s.enabled
      then "<true/>"
      else "<false/>";
  in ''
    # ${s.action}
    defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add ${toString s.id} '<dict><key>enabled</key>${enabled}<key>value</key><dict><key>parameters</key><array>${params}</array><key>type</key><string>standard</string></dict></dict>'
  '';

  user = config.local.username;
  script = lib.concatMapStrings entry shortcuts;
in {
  # Activation runs as root; these are per-user settings, so write them as the user.
  system.activationScripts.postActivation.text = ''
    echo "Setting window-tiling shortcuts for ${user}..."
    sudo -u ${user} /bin/bash <<'WINDOW_SHORTCUTS'
    ${script}
    # Apply now instead of at next login.
    /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
    WINDOW_SHORTCUTS
  '';
}
