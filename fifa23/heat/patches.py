# In handheld mode the game draws its menus and overlays 5% larger than docked (its interface camera stands 100 units nearer: setting IonCameraZPosition + 100) and moves the match camera nearer.
# The app lowers the load of a hot phone by going from docked to handheld while the game runs, and the whole picture jumped. With these the sizes are the docked ones in both modes; the
# resolution, and the radar that is laid out in real pixels, still follow the mode. Applied by dm/tools/patch_nso.py
_near = ('0859a852', '08008052', 'interface camera: no step nearer in handheld mode')   # mov w8, #0x42c80000 (100.0f) -> mov w8, #0
_docked = ('20008052', 'match camera: the docked one in handheld mode')                 # bl isDocked -> mov w0, #1
CUTS = {'4b713267a882da35b4789a5e45823ac4': [(off,) + _near for off in (                # FIFA 23 1.0.3, main
    0x7818f0,                                     # the undock message itself, as sent by the dispatcher (the handler's body is a second copy, next)
    0x74ffa4, 0x7e7a9c, 0x204c784, 0x204ea90)     # where the front end, a match and its end set the camera again
] + [(off, was) + _docked for off, was in (
    (0x67d998, 'd1f22894'),                       # the stadium's default zoom
    (0xfebde4, 'be390394'), (0x1004a94, '92d60294'),   # skill games, twice as above
    (0xfeca44, 'a6360394'), (0xfee9a0, 'cf2e0394'))    # the pitch's size for the camera, a new camera
] + [
    (0xfe9dc0, '28008052', '08008052', 'match camera: undocking leaves it docked'),   # mov w8, #1 -> #0, the camera's handheld flag
    (0xfde8bc, '28008052', '08008052', 'match camera: undocking leaves it docked'),
    (0xfe9e48, '21008052', '01008052', 'match camera: undocking leaves it docked'),   # mov w1, #1 -> #0, the camera's settings of handheld mode
]}
