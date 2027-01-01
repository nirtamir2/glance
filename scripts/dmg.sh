#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift scripts/installer.swift
uvx --from dmgbuild==2.0.0 dmgbuild -s scripts/dmg.py Glance build/release/Glance.dmg
