#!/bin/bash
# The translation is most of the game's text, so it lies in the private repository, not here.
# Usage: get.sh <file to write>. Needs GH_TOKEN. A new translation: commit it there and put that commit here.
set -euo pipefail
rev=768c907c982e5bbb13021c9814e38e86b7f43ad4
gh api -H 'Accept: application/vnd.github.raw' "repos/jamesmith97/fifa23build/contents/thai/thai.csv?ref=$rev" > "$1"
echo "$(wc -l < "$1") lines in the translation"
