# The changes to FIFA 23's own program, by the build of its main module. Applied by dm/tools/patch_nso.py
# CUTS. In handheld mode the game draws its menus and overlays 5% larger than docked (its interface camera stands 100 units nearer: setting IonCameraZPosition + 100) and moves the match camera nearer.
# The app lowers the load of a hot phone by going from docked to handheld while the game runs, and the whole picture jumped. With these the sizes are the docked ones in both modes; the
# resolution, and the radar that is laid out in real pixels, still follow the mode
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
] + [
    # The pool for textures and models, 580 MB in the game's memoryfw.ini, gets 128 MB more out of the 241 that the game leaves free. With mods it ran full while a match was loading: the ball, heads and
    # badges came out magenta. Fifa::MemoryTypeToAddress rounds each pool's size up to 2 MB (size + 0x1fffff); the branch of this pool alone goes by way of two gaps between functions and adds 0x81fffff
    (0xa940, '02000014', 'c5ffff17', 'graphics memory: b 0xa854'),
    (0xa854, '00000000', 'ff0700f9', 'graphics memory: str xzr, [sp, #8], as at 0xa948'),
    (0xa858, '00000000', '680240f9', 'graphics memory: ldr x8, [x19], as at 0xa94c'),
    (0xa85c, '00000000', '7effff17', 'graphics memory: b 0xa654'),
    (0xa654, '00000000', 'e903a152', 'graphics memory: mov w9, #0x81f0000'),
    (0xa658, '00000000', 'e9ff9f72', 'graphics memory: movk w9, #0xffff'),
    (0xa65c, '00000000', 'be000014', 'graphics memory: b 0xa954'),
    # The practice arena's score panel stayed up in the match that followed when the player left the arena with the panel open: its words and background went with the arena's pictures, and an orange line was
    # left across the pitch. SkillGames::RatingOverlay is taken down without clearing what it shows; now its destructor does that first, as RatingOverlay::Hide does. By way of two gaps between functions
    (0x6949bc, 'fd030091', 'b6dcff17', 'score panel of the arena: b 0x68bc94'),
    (0x68bc94, '00000000', 'fd030091', 'score panel of the arena: mov x29, sp, as at 0x6949bc'),
    (0x68bc98, '00000000', 'f30300aa', 'score panel of the arena: mov x19, x0'),
    (0x68bc9c, '00000000', '4affff17', 'score panel of the arena: b 0x68b9c4'),
    (0x68b9c4, '00000000', 'ac1e0094', 'score panel of the arena: bl AbsOverlayController::HideView'),
    (0x68b9c8, '00000000', 'e00313aa', 'score panel of the arena: mov x0, x19'),
    (0x68b9cc, '00000000', 'fd230014', 'score panel of the arena: b 0x6949c0'),
]}
# Where the app's picture setting "wide" changes what the camera sees (fifa23/wide/wide.h); numbers as in dm/host/dm.h
OBS = {'4b713267a882da35b4789a5e45823ac4': [
    (0x984dc8, 23, 'aa0003f4', 'the camera of the picture, just fetched, in GameSceneManager::SetCamera'),
    (0x984e10, 24, '4ea91d20', 'what a camera sees, before SetViewWindow'),
    # when a match is being played and when a menu is open, for the log
    (0x10230b0, 28, 'a9bd7bfd', 'play: BallTouch'),
    (0x1024994, 29, 'f9402808', 'play: ExitPauseMenu'),
    (0xfeba18, 30, 'd10103ff', 'play: PresDoneEnterGameTransition'),
    (0x1024420, 31, 'd10103ff', 'menus: EnterPauseMenu'),
    (0x101d434, 32, 'd10103ff', 'menus: GameOver'),
    (0x101c188, 33, 'd10483ff', 'menus: EnterKitSelect'),
    (0x1025198, 34, 'd10103ff', 'menus: EnterSideSelect'),
    (0x1025298, 35, 'd10103ff', 'menus: EnterTeamSelect'),
    (0x1025018, 36, 'd10183ff', 'menus: ExitKitSelect'),
    (0x1027a30, 37, 'd10103ff', 'play: PracticeModeExitFE'),
    (0x101f2c4, 38, 'd10183ff', 'play: Kickoff'),
    (0x102369c, 39, 'd10103ff', 'menus: QuitMatch'),
    (0x1023734, 40, 'd10103ff', 'menus: EndMatch'),
    (0x17508, 41, '52800020', 'menus: a frame without a stadium, in Flow::GameFlow::Render before RenderFE'),
    # the function of PitchWear that prints feet and bodies into the pitch, called for each part of each player (fifa23/slide/slide.h)
    (0x9d5e94, 42, 'd10183ff', 'torn grass: a part of a player who may be down'),
    # where the game sets a stadium's light and weather: whether it rains on the players (fifa23/wet/wet.h)
    (0x12a4850, 43, 'd10243ff', 'rain: SportsRNA::SetAttribulatorLookupStadium'),
    # and where the manager's names come out of a save, cut to 32 bytes (fifa23/names/names.h)
    (0x2374088, 27, 'b9012660', 'the names of a career, in DataController::FillUserInfo'),
]}
