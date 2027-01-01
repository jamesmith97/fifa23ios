# The game's own menus and overlays are drawn 5% larger in handheld mode than docked: its interface camera stands 100 units nearer (setting IonCameraZPosition + 100). The app lowers the
# load of a hot phone by going from docked to handheld while the game runs, and the whole picture jumped. Without the 100 the interface keeps its docked size in both modes.
# mov w8, #0x42c80000 (100.0f) -> mov w8, #0, in the message handler of undocking and where the front end, a match and its end set the camera again. Applied by dm/tools/patch_nso.py
_mov = ('0859a852', '08008052', 'interface camera: no step nearer in handheld mode')
CUTS = {'4b713267a882da35b4789a5e45823ac4': [(off,) + _mov for off in (0x74ffa4, 0x7e7a9c, 0x204c784, 0x204ea90)]}   # FIFA 23 1.0.3, main
