#!/bin/bash
# Verify compatibility without touching TCC, the login keychain or the installed app.
set -euo pipefail
candidate=${1:?pass a signed app}
installed=${2:-"$HOME/Applications/Shini.app"}
requirement() {
    codesign -d -r- "$1" 2>&1 | sed -n 's/^# //;s/^designated => //p'
}
codesign --verify --deep --strict "$candidate"
next=$(requirement "$candidate")
[[ "$next" == *'identifier "com.shinigamiyo.shini"'* && "$next" == *'certificate '* ]] || {
    echo 'A certificate-bound Shini signature is required.' >&2; exit 1
}
[[ -e "$installed" ]] || exit 0
codesign --verify --deep --strict "$installed"
prior=$(requirement "$installed")
if [[ "$prior" == cdhash* && ${MIGRATE_ADHOC:-0} == 1 ]]; then
    codesign --verify -R='identifier "com.shinigamiyo.shini"' "$installed"
    echo 'Initial switch from ad hoc signing. macOS may request permissions again.'
    exit 0
fi
[[ -n "$prior" ]] || exit 1
codesign --verify -R="$prior" "$candidate"
codesign --verify -R="$next" "$installed"
echo 'Verified compatible Shini signatures in both directions.'
