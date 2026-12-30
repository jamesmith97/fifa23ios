#!/bin/bash
# The whole translation is most of the game's text, so it lies in the private repository; thai.csv here is the first part of it.
# Usage: get.sh <file to write>. Needs GH_TOKEN. A new translation: commit it there and put that commit here.
set -euo pipefail
rev=9bd5ffd22545a91cca138789c8954264b611a10e
gh api -H 'Accept: application/vnd.github.raw' "repos/jamesmith97/fifa23build/contents/thai/thai.csv?ref=$rev" > "$1"
echo "$(wc -l < "$1") lines in the translation"
