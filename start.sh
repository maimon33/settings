#!/usr/bin/env bash

# Git helper
if ! git config --global push.default current; then
    echo "Notice: 'could not lock config file ~/.gitconfig' means a leftover ~/.gitconfig.lock file is blocking git config. No git process is using it, so it is safe to remove: rm ~/.gitconfig.lock" >&2
fi
