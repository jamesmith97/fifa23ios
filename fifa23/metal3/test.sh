#!/bin/bash
# The project's own tests of the drawing layer, over the Metal 3 path. Usage: test.sh <patched touchline23 checkout> ["test ..."]
# The GPU of a virtual Mac has no Metal 4, so there the path is taken by itself; DM_METAL3=1 asks for it elsewhere.
set -uo pipefail
cd "$1/dm/gfx/tests"; export GAME=01001C8016B4E000 DM_METAL3=1 MTL_DEBUG_LAYER=1
grep -q dm_guest_file_active t_host_stubs.c || echo "__attribute__((weak)) int dm_guest_file_active(void) { return 0; }" >> t_host_stubs.c
tests="t_nvn t_readback t_linear_readback t_present_crop t_reorder_chain t_defer_chain t_zskip t_xv t_ub t_vbuf t_geometry t_mip_extent t_rt_depth_ro t_rt_range_shape t_rt_range_ro t_rt_range t_pso_pending t_pfv t_view_levels t_view_swizzle t_integer_blend t_primitive_restart t_clear_ds t_upgrade_alias t_stencil_view t_fuse_check"
tests=${2:-$tests}
make -k -j4 FW="-framework Metal -framework MetalFX -framework Foundation -framework QuartzCore -framework ImageIO -framework CoreGraphics -framework UniformTypeIdentifiers" $tests > make.log 2>&1 || { grep -E 'error:|referenced from|ld:' make.log | sort | uniq | head -40; }
bad=0
for t in $tests; do
  [ -x "$t" ] || { echo "== $t: not built"; bad=1; continue; }
  for enc in 0 1 0 1; do   # twice: what goes wrong only now and then is an ordering mistake
    [ $t$enc = t_rt_range1 ] && continue   # it copies with options, which the encode thread does not take
    DM_NVN_ENC_THREAD=$enc perl -e 'alarm 300; exec @ARGV' "./$t" > "$t.$enc.log" 2>&1; r=$?
    echo "== $t (encode thread $enc): $([ $r = 0 ] && echo ok || echo "FAILED $r")"
    [ $r = 0 ] || { bad=1; grep -E '✗|✘|MISMATCH|FAIL' "$t.$enc.log" | head -20; grep -vE '^\[dm\].*(memory|TBDR)' "$t.$enc.log" | grep -vE '^\[dm\] *(\*x|x[0-9]| *0x)|^\[dm\]   ' | tail -15 | cut -c1-900; }
  done
done
exit $bad
