#!/bin/sh
# git only runs hooks from a tracked folder when told to, once per clone
git -C "$CHEZMOI_SOURCE_DIR" config core.hooksPath .githooks
