# Lists the app reads

The launcher reads `updates.json` from `main` each time it opens and when the player taps อัปเดต. Changing it needs no new build and starts none. It is laid out as in pes2018-ios `store/`.

- `latest_build`: the number at the end of the newest IPA (`FIFA23-<n>.ipa`). Players on an older build are shown `notes` and the buttons below.
- `url`: the download page, https. The private release opens only for its owner; other players need a page they can open.
- `ipa_url` (optional, https): the IPA itself, not a page. With it the app can fetch the file and hand it to a signing app. `ipa_sha256` (optional) is its sum; a file that differs is refused.
