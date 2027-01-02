#!/bin/bash
# Changes made to a touchline23 checkout before building it.
# Usage: patch_source.sh <touchline23 checkout>
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$1"
# The owner's launcher and picture, and Thai words on the touch buttons
cp "$here/launcher/Launcher.swift" "$here"/launcher/fifa23-*.webp dm/ios/Sources/
git apply "$here/thai-buttons.patch"
# Mods: folders of changed game files, read in place of the game's own
cp "$here/mods/Mods.swift" dm/ios/Sources/
sed -i.bak "s#f'{ios}/Sources/Launcher.swift'\]#f'{ios}/Sources/Mods.swift', &#" dm/ios/tools/compile_check.py
grep -q Sources/Mods.swift dm/ios/tools/compile_check.py
# Bug reports that go to the owner
cp "$here"/report/Report{,Body}.swift dm/ios/Sources/
sed -i.bak "s#f'{ios}/Sources/Mods.swift'#f'{ios}/Sources/Report.swift', f'{ios}/Sources/ReportBody.swift', &#" dm/ios/tools/compile_check.py
grep -q Sources/ReportBody.swift dm/ios/tools/compile_check.py
# The key a player needs, and the update check
cp "$here"/access/{License,Updates}.swift dm/ios/Sources/
sed -i.bak "s#f'{ios}/Sources/Report.swift'#f'{ios}/Sources/License.swift', f'{ios}/Sources/Updates.swift', &#" dm/ios/tools/compile_check.py
grep -q Sources/License.swift dm/ios/tools/compile_check.py
# The players' chat, one room with the PES 2018 app
cp "$here"/chat/{Chat.m,Translate.swift} dm/ios/Sources/
sed -i.bak "s#f'{ios}/Sources/Report.swift'#f'{ios}/Sources/Translate.swift', &#" dm/ios/tools/compile_check.py
grep -q Sources/Translate.swift dm/ios/tools/compile_check.py
# iPhones before the A17 Pro have no BC textures: convert them on the GPU as they are uploaded
cp "$here"/bc/bcx_gpu.[hm] dm/gfx/tex/
python3 "$here/bc/embed.py" dm/gfx/tex/bcx_msl.inc "$here"/bc/bcx_tables.h "$here"/bc/bcx_core.h "$here"/bc/bcx_kernel.metal
git apply "$here/bc/bc-textures.patch"
# The game's own texture compression in the log: its options, and its blocks in the long-frame lines
git apply "$here/gamebc/compress-log.patch"
# Menus and replays, which the game holds at 30 fps, at 60 while the GPU has time (the launcher's frame rate setting at 60)
cp "$here/fps/nvn_f60.h" dm/gfx/nvn/
git apply "$here/fps/menus-60.patch"
# Mods that hold only what they change in a large game file
cp "$here/splice/splice.h" dm/host/
git apply "$here/splice/splice.patch"
# The game's memory in files when it does not fit iOS's limit for the app, and memory readings in Documents/memory.tsv
cp "$here/ram/guest_file.h" dm/host/
git apply "$here/ram/guest-files.patch"
# Game files picked where they are (PickedFiles)
git apply "$here/files/picked-files.patch"
# The Files app hides .txt, so a keys file saved as prod.keys.txt looks right and was not found
sed -i.bak 's/return lower.hasSuffix(".keys")/return lower.hasSuffix(".keys") || lower.hasSuffix(".keys.txt")/' dm/apple/ResourceDiscovery.swift
grep -q 'keys.txt' dm/apple/ResourceDiscovery.swift
# The performance HUD of the PES 2018 app in place of the frame-rate counter
cp "$here/hud/pes_hud.h" dm/ios/Sources/
git apply "$here/hud/hud.patch"
# The player's picture settings, and the settings that change while the game runs (the gear)
cp "$here/picture/pes_picture.h" "$here/picture/pes_extra.h" "$here/picture/pes_extra_msl.h" dm/gfx/nvn/
git apply "$here/picture/picture.patch"
# The settings' shader is the one that draws the picture on the screen (up to build 28 it stood in td_dump, and colours and sharpness did nothing)
sed -n '/^static void present_pipeline(MTLPixelFormat format) {/,/^}/p' dm/gfx/nvn/nvn_mtl.m | grep -q 'src_msl = PIC_MSL;'
# Pictures made between the frames of replays and cut scenes, which the game holds at 30 fps
cp "$here"/framegen/framegen{,_room}.h dm/gfx/nvn/
python3 "$here/bc/embed.py" dm/gfx/nvn/framegen_msl.inc "$here/framegen/framegen.metal"
git apply "$here/framegen/framegen.patch"
# iPhone 11: the drawing layer over Metal 3, for GPUs without Metal 4
cp "$here/metal3/metal3.h" dm/gfx/nvn/
git apply "$here/metal3/metal3.patch"
# The game on a TV over its whole screen, and each controller a player of its own
cp "$here/tv/pes_tv.h" dm/ios/Sources/
git apply "$here/tv/tv.patch"
# Less load while the phone is hot
cp "$here/heat/heat.h" dm/ios/Sources/
git apply "$here/heat/heat.patch"
# and the menus stay the same size when it does
cp "$here/heat/patches.py" dm/games/01001C8016B4E000/
# The locks of the game's own program, made to hold on an iPhone's processor (a match closed itself: one block of memory given out twice)
cp "$here/locks/fifa_locks.py" dm/tools/
python3 - <<'PY'
p = 'dm/tools/patch_nso.py'; s = open(p).read()
after = "    IMG[off:off + len(nb)] = nb\n"
assert s.count(after) == 1
s = s.replace(after, after + """if BUILD_ID == '4b713267a882da35b4789a5e45823ac4':
    from fifa_locks import acquire
    n_acquire = acquire(IMG, TEXT_END); print(f'locks: {n_acquire} ldxr made ldaxr'); assert n_acquire > 10000
""")
open(p, 'w').write(s)
PY
# Cheaper notes of what a submission writes, and where the submit thread spends its time in the log
cp "$here"/submit/{pages,where}.h dm/gfx/nvn/
git apply "$here/submit/submit.patch"
# Fewer spectators, in place of the made frames (off since build 41: ToTo prefers the game's own 30 in those scenes)
cp "$here/crowd/crowd.h" dm/gfx/nvn/
git apply "$here/crowd/crowd.patch"
# The picture over the whole screen, with the match in its own shape
cp "$here/wide/wide.h" dm/gfx/nvn/
git apply "$here/wide/wide.patch"
# The whole screen is where the setting starts (ToTo, build 52), once also for who has an older choice: up to build 51 the start was "fit", and the launcher had saved it for everybody
sed -i.bak 's/^        self.defaults = defaults$/&\
        if !defaults.bool(forKey: "picture.whole") { defaults.set(true, forKey: "picture.whole"); defaults.removeObject(forKey: "launcher.DM_PICTURE_FIT") }/' dm/apple/LauncherSettings.swift
grep -q '"picture.whole"' dm/apple/LauncherSettings.swift
# Names in a career's save, cut in the middle of a Thai letter
cp "$here/names/names.h" dm/gfx/nvn/
git apply "$here/names/names.patch"
# Torn grass where a player slides
cp "$here/slide/slide.h" dm/gfx/nvn/
git apply "$here/slide/slide.patch"
# How busy the graphics chip is, for the performance HUD
git apply "$here/hud/load.patch"
# The shadows setting, and less load on a hot phone only when its frames come late
cp "$here/shadow/shadow.h" dm/gfx/nvn/
git apply "$here/shadow/shadow.patch"
# Players wet in the rain: water in the shaders that draw them, which makes this a shader library of its own version
cp "$here/wet/wet.h" dm/gfx/nvn/
git apply "$here/wet/wet.patch"
python3 "$here/wet/wet.py" dm/gfx/tools/dmsh_build.py
# The shadow under players, in the shaders that draw and use it
python3 "$here/shadow/ground.py" dm/gfx/tools/dmsh_build.py
python3 dm/gfx/tools/dmsh_chain.py --header
# The right stick on the screen goes back to its place when the finger leaves it
git apply "$here/pad/stick.patch"
# Smooth play on a warm phone: a frame that is late by a millisecond counts too, and the picture's way to the screen is made cheaper before the game goes to 720p
git apply "$here/heat/smooth.patch"
# Smooth edges and a glow round bright things, each a switch; they go before the game does when the phone is hot and late
git apply "$here/picture/extra.patch"
# The load of a hot phone is lowered again for everybody, once: up to build 59 it gave up the picture even where the phone kept up, and was turned off for it
sed -i.bak 's/^        self.defaults = defaults$/&\
        if !defaults.bool(forKey: "heat.late") { defaults.set(true, forKey: "heat.late"); defaults.removeObject(forKey: "launcher.DM_HEAT") }/' dm/apple/LauncherSettings.swift
grep -q '"heat.late"' dm/apple/LauncherSettings.swift
sed -i.bak 's/^        UIStatusBarHidden: true$/&\
        NSPhotoLibraryAddUsageDescription: "บันทึกรูปจากแชทหรือรูป QR สนับสนุนผู้พัฒนาลงในอัลบั้ม"/' dm/ios/project.yml
grep -q NSPhotoLibraryAddUsageDescription dm/ios/project.yml
# The A18 target lets the compiler use instructions that an M1 iPad does not have (nxnative saw SIGILL); the A13 (iPhone 11) is the oldest chip supported
sed -i.bak 's/-mcpu=apple-a18/-mcpu=apple-a13/' dm/ios/project.yml dm/ios/tools/compile_check.py
grep -q -- '-mcpu=apple-a13' dm/ios/project.yml
[ -z "${SKIP_SHADER_TOOLS:-}" ] || exit 0
# With another Metal compiler than the locked one, build through the project's own wrapper, which still insists on the locked translator
if ! differing=$(python3 dm/gfx/tools/dmsh_chain.py --check-tools); then
  if [ -z "$differing" ] || grep -vE 'lock file: metal_(macosx|iphoneos): ' <<< "$differing" | grep .; then
    echo "::error::The shader tools do not match the lock, or the check could not run"; exit 1
  fi
  echo "::warning::Building shaders with a Metal compiler the project was not tested with: $(xcrun -sdk iphoneos metal --version | head -1)"
  sed -i.bak "s#'dm/gfx/tools/dmsh_build.py', pkg#'dm/gfx/tools/own_compilers.py', pkg#" scripts/touchline_build.py
  sed -i.bak "/'dmsh_chain.py', '--check-tools'/d" scripts/build_fifa23.py
  grep -q "own_compilers.py', pkg" scripts/touchline_build.py
fi
