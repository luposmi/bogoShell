#!/usr/bin/env bash
# The default alias works with any Secret Service (gnome-keyring names its collection "login", KWallet does not)
locked_state=$(busctl --user get-property org.freedesktop.secrets \
    /org/freedesktop/secrets/aliases/default \
    org.freedesktop.Secret.Collection Locked)
if [[ "${locked_state}" == "b false" ]]; then
    echo 'Keyring is unlocked' >&2
    exit 0
else
    echo 'Keyring is locked' >&2
    exit 1
fi
