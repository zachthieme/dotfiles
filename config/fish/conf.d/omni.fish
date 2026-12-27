# Omni service account "zach-mac" for omnictl and talosctl: no browser logins.
# Linked on home Macs only (contexts/home-manager/home.nix).
#
# The key is in the macOS login Keychain, which iCloud does NOT sync, so add it
# once per Mac (prompts for the key, keeping it out of shell history):
#   security add-generic-password -U -a zach -s omni-service-account-zach-mac -w
# Without it, omnictl falls back to browser login.
# Expires 2027-12-27. Renew: see ~/code/home-lab/runbooks/renew-logins.md
set -gx OMNI_ENDPOINT https://omni.internal:443/
set -l omni_key (security find-generic-password -a zach -s omni-service-account-zach-mac -w 2>/dev/null)
if test -n "$omni_key"
    set -gx OMNI_SERVICE_ACCOUNT_KEY $omni_key
end
