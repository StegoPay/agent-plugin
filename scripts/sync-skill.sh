#!/bin/sh
# Rebuild skills/stegopay/SKILL.md from the live integration guide, so the skill and the guide never drift.
set -eu
cd "$(dirname "$0")/.."
guide=$(curl -fsSL https://api.stegopay.com/agent.md)
{
  cat scripts/skill-header.md
  printf '\n'
  printf '%s\n' "$guide"
} > skills/stegopay/SKILL.md
echo "skills/stegopay/SKILL.md updated"
