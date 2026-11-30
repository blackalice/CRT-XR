#include "retro_core.h"
#include "achievements.h"
#include "music_visualizer.h"
#include "radio_mp3.h"
#include "video_decoder.h"
#include <godot_cpp/godot.hpp>
#include <godot_cpp/core/class_db.hpp>

#ifndef _WIN32
#include <csignal>
#endif

using namespace godot;
#ifndef _WIN32
// Steam's Exit Game (and a launcher stopping the app) sends SIGTERM, which
// otherwise ends the engine on the spot: nothing saved, no resume point. Catch
// it and let the app quit cleanly (RetroCore.quit_requested, polled by main.gd).
static void on_terminate(int) { RetroCore::request_quit(); }
#endif
void initialize_crt_xr(ModuleInitializationLevel level) {
    if (level == MODULE_INITIALIZATION_LEVEL_SCENE) {
        ClassDB::register_class<MusicVisualizer>(); ClassDB::register_class<RetroCore>(); ClassDB::register_class<RetroAchievements>(); ClassDB::register_class<RadioMP3Decoder>(); ClassDB::register_class<VideoDecoder>();
#ifndef _WIN32
        struct sigaction action {};
        action.sa_handler = on_terminate;
        sigemptyset(&action.sa_mask);
        sigaction(SIGTERM, &action, nullptr);
#endif
    }
}
void uninitialize_crt_xr(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT crt_xr_library_init(
    GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr library, GDExtensionInitialization* initialization) {
    GDExtensionBinding::InitObject object(get_proc, library, initialization);
    object.register_initializer(initialize_crt_xr);
    object.register_terminator(uninitialize_crt_xr);
    object.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return object.init();
}
