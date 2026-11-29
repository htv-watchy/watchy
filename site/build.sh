#!/bin/sh
# Builds the docs site into site/public. Brand marks come from ../brand so there is one copy.
set -eu
cd "$(dirname "$0")"
mkdir -p docs/assets/brand
cp ../brand/app-icon.svg ../brand/wordmark-dark-bg.svg ../brand/wordmark-light-bg.svg docs/assets/brand/
mkdocs build --strict --site-dir public "$@"
