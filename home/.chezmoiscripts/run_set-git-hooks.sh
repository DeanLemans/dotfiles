#!/bin/sh
# git only runs hooks from tracked folder when told to
git -C "$CHEZMOI_SOURCE_DIR" config core.hooksPath .githooks
