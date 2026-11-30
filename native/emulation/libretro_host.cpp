#include "libretro_host.h"
#include "gl_context.h"
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <ctime>
#include <mutex>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <thread>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#else
#include <dlfcn.h>
#endif

namespace crt_xr {
struct CoreThread::State {
    std::mutex mutex;
    std::condition_variable wake, done;
    std::function<void()> pending;
    bool quit = false;
    std::thread thread;
};
CoreThread::CoreThread() : state(std::make_unique<State>()) {
    state->thread = std::thread([state = state.get()] {
        std::unique_lock<std::mutex> lock(state->mutex);
        for (;;) {
            state->wake.wait(lock, [state] { return state->quit || state->pending; });
            if (!state->pending) return;
            auto task = std::move(state->pending);
            // Keep pending set until execution finishes, including while unlocked.
            state->pending = [] {};
            lock.unlock();
            task();
            lock.lock();
            state->pending = nullptr;
            state->done.notify_all();
        }
    });
}
CoreThread::~CoreThread() {
    { std::lock_guard<std::mutex> lock(state->mutex); state->quit = true; }
    state->wake.notify_all();
    state->thread.join();
}
bool CoreThread::is_current() const { return std::this_thread::get_id() == state->thread.get_id(); }
void CoreThread::run(const std::function<void()>& task) {
    post(task);
    wait();
}
void CoreThread::post(std::function<void()> task) {
    std::unique_lock<std::mutex> lock(state->mutex);
    state->done.wait(lock, [this] { return !state->pending; });
    state->pending = std::move(task);
    state->wake.notify_all();
}
bool CoreThread::ready() const {
    std::lock_guard<std::mutex> lock(state->mutex);
    return !state->pending;
}
void CoreThread::wait() const {
    std::unique_lock<std::mutex> lock(state->mutex);
    state->done.wait(lock, [this] { return !state->pending; });
}

thread_local LibretroHost* LibretroHost::active = nullptr;
std::array<std::atomic<LibretroHost*>, LibretroHost::callback_capacity> LibretroHost::callback_hosts{};
const std::array<LibretroHost::Callbacks, LibretroHost::callback_capacity> LibretroHost::callbacks =
    LibretroHost::callback_table(std::make_index_sequence<LibretroHost::callback_capacity>{});
LibretroHost::~LibretroHost() {
    close();
    worker.reset();
}
void LibretroHost::close_game() {
    on_core([&] {
        Use use(this);
        // The core lets go of its GL objects; the context stays for the next game.
        if (hw_active && destroy_context_first && hw.context_destroy) { hw.context_destroy(); hw.context_destroy = nullptr; }
        if (loaded) fn_unload_game();
        if (hw_active) {
            if (hw.context_destroy) hw.context_destroy();
            gl->destroy_framebuffer();
        }
        hw_active = false;
        hw = {};
        loaded = false;
        rom.clear(); rgba.clear(); pcm.clear();
        memory_map.clear(); memory_spaces.clear(); supports_achievements = false;
        { std::lock_guard<std::mutex> lock(audio_mutex); pending_pcm.clear(); audio_overflow = false; }
        width = height = 0;
        video_changed = false;
        display_aspect.store(0.0);
        rotation.store(0);
        insert_countdown = 0;
        std::fill(std::begin(analog), std::end(analog), 0);
        std::fill(std::begin(trigger_pressure), std::end(trigger_pressure), 0);
        input_buttons.store(0);
        for (auto& value : input_analog) value.store(0);
        for (auto& value : input_triggers) value.store(0);
    });
}
void LibretroHost::close() {
    close_game();
    on_core([&] {
        Use use(this);
        if (initialized) fn_deinit();
        initialized = false;
        gl.reset(); // destroyed on the thread it is current on
        if (library) {
#ifdef _WIN32
            FreeLibrary(static_cast<HMODULE>(library));
#else
            dlclose(library);
#endif
        }
        library = nullptr;
        if (callback_slot >= 0) {
            callback_hosts[callback_slot].store(nullptr);
            callback_slot = -1;
        }
        fn_vmu_lcd = nullptr;
        controller_ports = 2;
        options.clear();
        overrides.clear();
        disk = {};
    });
}
bool LibretroHost::load_core(const std::string& path) {
    close();
    if (hardware_rendering && !worker) worker = std::make_unique<CoreThread>();
    if (!hardware_rendering) worker.reset();
    return on_core([&] {
        error.clear();
#ifdef _WIN32
        library = LoadLibraryW(std::filesystem::u8path(path).wstring().c_str());
        auto symbol = [this](const char* name) { return reinterpret_cast<void*>(GetProcAddress(static_cast<HMODULE>(library), name)); };
#else
        library = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
        auto symbol = [this](const char* name) { return dlsym(library, name); };
#endif
        if (!library) { error = "Cannot load native core or one of its dependencies: " + path; return false; }
#define BIND(method) fn_##method = reinterpret_cast<decltype(fn_##method)>(symbol("retro_" #method)); if (!fn_##method) { error = "Core missing retro_" #method; close(); return false; }
        BIND(api_version); BIND(init); BIND(deinit); BIND(set_environment); BIND(set_video_refresh);
        fn_vmu_lcd = reinterpret_cast<decltype(fn_vmu_lcd)>(symbol("retro_crt_xr_vmu_lcd"));
        BIND(set_audio_sample); BIND(set_audio_sample_batch); BIND(set_input_poll); BIND(set_input_state);
        BIND(get_system_info); BIND(get_system_av_info); BIND(set_controller_port_device);
        BIND(load_game); BIND(unload_game); BIND(reset); BIND(run); BIND(serialize_size); BIND(serialize); BIND(unserialize);
        BIND(get_memory_data); BIND(get_memory_size);
#undef BIND
        if (fn_api_version() != RETRO_API_VERSION) { error = "Unsupported Libretro API version"; close(); return false; }
        Use use(this);
        pixel_format = RETRO_PIXEL_FORMAT_0RGB1555;
        for (unsigned slot = 0; slot < callback_capacity; ++slot) {
            LibretroHost* empty = nullptr;
            if (callback_hosts[slot].compare_exchange_strong(empty, this)) { callback_slot = static_cast<int>(slot); break; }
        }
        if (callback_slot < 0) { error = "Too many simultaneous emulator instances"; close(); return false; }
        const auto& cb = callbacks[callback_slot];
        fn_set_environment(cb.environment);
        fn_set_video_refresh(cb.video);
        fn_set_audio_sample(cb.audio);
        fn_set_audio_sample_batch(cb.audio_batch);
        fn_set_input_poll(cb.input_poll);
        fn_set_input_state(cb.input);
        retro_system_info info{};
        fn_get_system_info(&info);
        name = info.library_name ? info.library_name : "Libretro";
        if (info.library_version) name += std::string(" ") + info.library_version;
        // init waits until load_game so directory callbacks are already valid.
        return true;
    });
}
bool LibretroHost::load_game(const std::string& path, const std::string& directory) {
    if (!library) { error = "No core loaded"; return false; }
    shutdown_requested = false;
    close_game();
    return on_core([&] {
        Use use(this);
        error.clear();
        save_dir = directory;
        system_dir = directory;
        std::ifstream file(std::filesystem::u8path(path), std::ios::binary | std::ios::ate);
        if (!file) { error = "Cannot open ROM: " + path; return false; }
        const auto size = file.tellg();
        rom.clear();
        if (!initialized) { fn_init(); initialized = true; }
        retro_system_info info{};
        fn_get_system_info(&info);
        retro_game_info game{};
        game.path = path.c_str();
        if (info.need_fullpath) {
            // Disc images (for example Sega CD .cue/.bin) exceed the cartridge
            // buffer cap; the core opens the path itself.
            if (size <= 0) { error = "ROM file is empty: " + path; return false; }
            game.data = nullptr;
            game.size = 0;
        } else {
            // 64 MiB is the largest Nintendo 64 cartridge.
            if (size <= 0 || size > 64 * 1024 * 1024) { error = "ROM must contain 1 byte to 64 MiB"; return false; }
            rom.resize(static_cast<std::size_t>(size));
            file.seekg(0);
            if (!file.read(reinterpret_cast<char*>(rom.data()), size)) { rom.clear(); error = "Failed reading ROM"; return false; }
            game.data = rom.data();
            game.size = rom.size();
        }
        if (!fn_load_game(&game)) {
            if (error.empty()) error = "Core rejected ROM";
            rom.clear(); hw_active = false; hw = {};
            return false;
        }
        loaded = true;
        fn_set_controller_port_device(0, port_device);
        for (unsigned port = 1; port < controller_ports; ++port) fn_set_controller_port_device(port, RETRO_DEVICE_NONE);
        retro_system_av_info av{};
        fn_get_system_av_info(&av);
        // context_destroy answers a context_reset that has not happened yet on
        // these two failure paths, so the core must not be told to destroy.
        if (!av_info(av)) { hw.context_destroy = nullptr; close_game(); return false; }
        if (hw_active) {
            // The core draws into a framebuffer as large as its largest frame,
            // then sets up its GL state (Libretro's context_reset).
            const unsigned w = std::max(av.geometry.max_width, av.geometry.base_width);
            const unsigned h = std::max(av.geometry.max_height, av.geometry.base_height);
            if (w == 0 || h == 0 || w > 4096 || h > 4096 || !gl->resize(w, h, hw.depth, hw.stencil, error)) {
                if (error.empty()) error = "Core reported an unsupported frame size";
                hw.context_destroy = nullptr; close_game(); return false;
            }
            if (hw.context_reset) hw.context_reset();
        }
        return true;
    });
}
bool LibretroHost::av_info(const retro_system_av_info& info) {
    if (!std::isfinite(info.timing.fps) || info.timing.fps < 1 || info.timing.fps > 240 ||
        !std::isfinite(info.timing.sample_rate) || info.timing.sample_rate < 8000 || info.timing.sample_rate > 192000) {
        error = "Core reported unsupported audio/video timing"; return false;
    }
    fps = info.timing.fps;
    sample_rate = info.timing.sample_rate;
    const double aspect = info.geometry.aspect_ratio;
    display_aspect.store(std::isfinite(aspect) && aspect > 0.0 && aspect <= 8.0 ? aspect : 0.0);
    return true;
}
bool LibretroHost::step(std::uint16_t mask) {
    if (!loaded) { error = "No game loaded"; return false; }
    return on_core([&] {
        Use use(this);
        buttons = mask;
        input_buttons.store(mask, std::memory_order_relaxed);
        for (unsigned i = 0; i < 4; ++i) input_analog[i].store(analog[i], std::memory_order_relaxed);
        for (unsigned i = 0; i < 2; ++i) input_triggers[i].store(trigger_pressure[i], std::memory_order_relaxed);
        pcm.clear();
        video_changed = false;
        error.clear();
        readback_usec = 0;
        const auto started = std::chrono::steady_clock::now();
        fn_run();
        {
            // Dolphin delivers audio on its CPU thread. Presentation only reads
            // pcm; callbacks queue the next batch under their own short lock.
            std::lock_guard<std::mutex> lock(audio_mutex);
            pcm.swap(pending_pcm);
            if (audio_overflow) error = "Core audio batch exceeds safety limit";
            audio_overflow = false;
        }
        step_usec = std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - started).count();
        if (insert_countdown > 0 && --insert_countdown == 0 && disk.set_eject_state) disk.set_eject_state(false);
        if (shutdown_requested && error.empty()) error = "The emulator stopped: the game could not be started";
        return error.empty();
    });
}
void LibretroHost::set_async_readback(bool enabled) {
    on_core([&] {
        if (async_readback == enabled) return;
        async_readback = enabled;
        if (!enabled && gl) gl->discard_async();
    });
}
int LibretroHost::collect_readback() {
    if (!loaded) return -1;
    return on_core([&] {
        if (!async_readback || !hw_active || !gl) return -1;
        unsigned w = 0, h = 0;
        const int result = gl->poll_async(rgba, w, h);
        if (result == 1) { width = w; height = h; }
        return result;
    });
}
std::vector<std::uint8_t> LibretroHost::vmu_lcd(unsigned index) const {
    if (!loaded || !fn_vmu_lcd || index >= 8) return {};
    return on_core([&] {
        Use use(this);
        std::vector<std::uint8_t> pixels(48 * 32);
        if (!fn_vmu_lcd(index, pixels.data(), pixels.size())) pixels.clear();
        return pixels;
    });
}
void* LibretroHost::memory_data(unsigned id) const {
    if (!loaded || !fn_get_memory_data) return nullptr;
    return on_core([&] { Use use(this); return fn_get_memory_data(id); });
}
std::size_t LibretroHost::memory_size(unsigned id) const {
    if (!loaded || !fn_get_memory_size) return 0;
    return on_core([&] { Use use(this); return fn_get_memory_size(id); });
}
bool LibretroHost::reset() {
    if (!loaded) { error = "No game loaded"; return false; }
    return on_core([&] {
        Use use(this);
        error.clear();
        fn_reset(); // The console's reset button; cartridge SRAM is kept.
        if (async_readback && gl) gl->discard_async();
        return error.empty();
    });
}
bool LibretroHost::set_hw_render(retro_hw_render_callback& callback) {
    if (!hardware_rendering || !worker) return false; // only on the core's own thread
    const bool core_profile = callback.context_type == RETRO_HW_CONTEXT_OPENGL_CORE;
    if (!core_profile && callback.context_type != RETRO_HW_CONTEXT_OPENGL) return false;
    // A compatibility request below 3.3 is met by 3.3, which is a superset.
    unsigned major = callback.version_major, minor = callback.version_minor;
    if (major < 3 || (major == 3 && minor < 3 && !core_profile)) { major = 3; minor = core_profile ? std::max(minor, 2u) : 3; }
    if (!gl) gl = std::make_unique<GlContext>();
    std::string problem;
    if (!gl->create(major, minor, core_profile, problem)) {
        error = "Hardware rendering unavailable: " + problem;
        log(RETRO_LOG_ERROR, "%s\n", error.c_str());
        return false;
    }
    callback.get_current_framebuffer = callbacks[callback_slot].framebuffer;
    callback.get_proc_address = proc_address;
    hw = callback;
    hw_active = true;
    return true;
}
std::uintptr_t LibretroHost::current_framebuffer() { return active && active->gl ? active->gl->framebuffer() : 0; }
retro_proc_address_t LibretroHost::proc_address(const char* name) { return reinterpret_cast<retro_proc_address_t>(GlContext::proc(name)); }
bool LibretroHost::environment(unsigned command, void* data) {
    if (!active) return false;
    switch (command) {
    case RETRO_ENVIRONMENT_GET_CAN_DUPE: *static_cast<bool*>(data) = true; return true;
    case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY: *static_cast<const char**>(data) = active->system_dir.c_str(); return true;
    case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: *static_cast<const char**>(data) = active->save_dir.c_str(); return true;
    case RETRO_ENVIRONMENT_GET_LOG_INTERFACE: static_cast<retro_log_callback*>(data)->log = log; return true;
    case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION: *static_cast<unsigned*>(data) = 0; return true;
    case RETRO_ENVIRONMENT_SET_VARIABLES: {
        const auto* option = static_cast<const retro_variable*>(data);
        for (; option && option->key; ++option) {
            const std::string choices = option->value ? option->value : "";
            const auto separator = choices.find(';');
            if (separator == std::string::npos) continue;
            const auto start = choices.find_first_not_of(' ', separator + 1);
            if (start == std::string::npos) continue;
            active->options[option->key] = choices.substr(start, choices.find('|', start) - start);
        }
        return true;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE: {
        auto* variable = static_cast<retro_variable*>(data);
        const std::string key = variable->key ? variable->key : "";
        variable->value = nullptr;
        if (const auto chosen = active->overrides.find(key); chosen != active->overrides.end()) variable->value = chosen->second.c_str();
        else if (const auto initial = active->options.find(key); initial != active->options.end()) variable->value = initial->second.c_str();
        return variable->value != nullptr;
    }
    case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE: *static_cast<bool*>(data) = false; return true;
    case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
        const auto format = *static_cast<retro_pixel_format*>(data);
        if (format != RETRO_PIXEL_FORMAT_XRGB8888 && format != RETRO_PIXEL_FORMAT_RGB565 && format != RETRO_PIXEL_FORMAT_0RGB1555) return false;
        active->pixel_format = format; return true;
    }
    case RETRO_ENVIRONMENT_SET_GEOMETRY: {
        if (!data) return false;
        const double aspect = static_cast<retro_game_geometry*>(data)->aspect_ratio;
        if (!std::isfinite(aspect) || aspect > 8.0) return false;
        active->display_aspect.store(std::max(aspect, 0.0));
        return true; // callback dimensions still determine the uploaded raster
    }
    case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: return active->av_info(*static_cast<retro_system_av_info*>(data));
    case RETRO_ENVIRONMENT_SET_ROTATION:
        // The frontend turns the picture (vertical arcade games); the core keeps
        // drawing in its own orientation and reports the aspect of that drawing.
        if (!data) return false;
        active->rotation.store(static_cast<int>(*static_cast<const unsigned*>(data) & 3u));
        return true;
    case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS: return true;
    // Bit 0 video, bit 1 audio. Preview instances skip audio synthesis.
    case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE: *static_cast<int*>(data) = 1 | (active->want_audio ? 2 : 0); return true;
    case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
        if (!active->hardware_rendering) return false;
        *static_cast<unsigned*>(data) = RETRO_HW_CONTEXT_OPENGL_CORE; return true;
    case RETRO_ENVIRONMENT_SET_HW_RENDER: return data && active->set_hw_render(*static_cast<retro_hw_render_callback*>(data));
    case RETRO_ENVIRONMENT_SET_HW_SHARED_CONTEXT: return active->hardware_rendering;
    case RETRO_ENVIRONMENT_GET_DISK_CONTROL_INTERFACE_VERSION: *static_cast<unsigned*>(data) = 1; return true;
    case RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE: {
        // Null takes the tray away again (Genesis Plus GX does so for cartridges).
        active->disk = {};
        if (!data) return true;
        // The original interface is the extended one's leading fields.
        const auto& basic = *static_cast<const retro_disk_control_callback*>(data);
        active->disk.set_eject_state = basic.set_eject_state; active->disk.get_eject_state = basic.get_eject_state;
        active->disk.get_image_index = basic.get_image_index; active->disk.set_image_index = basic.set_image_index;
        active->disk.get_num_images = basic.get_num_images; active->disk.replace_image_index = basic.replace_image_index;
        active->disk.add_image_index = basic.add_image_index;
        return true;
    }
    case RETRO_ENVIRONMENT_SET_DISK_CONTROL_EXT_INTERFACE:
        active->disk = data ? *static_cast<const retro_disk_control_ext_callback*>(data) : retro_disk_control_ext_callback{};
        return true;
    case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO: {
        if (!data) return false;
        const auto* ports = static_cast<const retro_controller_info*>(data);
        unsigned count = 0;
        while (count < 16 && ports[count].types) ++count;
        active->controller_ports = std::max(2u, count);
        return true;
    }
    case RETRO_ENVIRONMENT_SET_MEMORY_MAPS: {
        // Where the console's memory lives in the core (mGBA, Genesis Plus GX,
        // Gambatte…), for RetroAchievements. A later call replaces the map.
        if (!data) return false;
        const auto& map = *static_cast<const retro_memory_map*>(data);
        if (map.num_descriptors > 4096 || (map.num_descriptors && !map.descriptors)) return false;
        active->memory_map.clear(); active->memory_spaces.clear();
        for (unsigned i = 0; i < map.num_descriptors; ++i) {
            retro_memory_descriptor descriptor = map.descriptors[i];
            if (descriptor.addrspace) {
                active->memory_spaces.push_back(std::make_unique<std::string>(descriptor.addrspace));
                descriptor.addrspace = active->memory_spaces.back()->c_str();
            }
            active->memory_map.push_back(descriptor);
        }
        return true;
    }
    case RETRO_ENVIRONMENT_SET_SUPPORT_ACHIEVEMENTS:
        active->supports_achievements = data && *static_cast<const bool*>(data);
        return true;
    case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
    case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
    case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO: return true;
    // A core that cannot run what it loaded (PPSSPP after a failed boot) asks to stop.
    case RETRO_ENVIRONMENT_SHUTDOWN: active->shutdown_requested = true; return true;
    default: return false;
    }
}
namespace {
// RGBA8 (little-endian bytes R,G,B,A) for every 16-bit pixel value: one table
// read per pixel instead of shifts, multiplies and divides. 256 KiB each.
const std::vector<std::uint32_t>& lookup(bool rgb565) {
    static std::vector<std::uint32_t> tables[2];
    auto& table = tables[rgb565 ? 1 : 0];
    if (table.empty()) {
        table.resize(65536);
        for (std::uint32_t value = 0; value < 65536; ++value) {
            const std::uint32_t r = ((value >> (rgb565 ? 11 : 10)) & 31) * 255 / 31;
            const std::uint32_t g = ((value >> 5) & (rgb565 ? 63 : 31)) * 255 / (rgb565 ? 63 : 31);
            const std::uint32_t b = (value & 31) * 255 / 31;
            table[value] = r | (g << 8) | (b << 16) | 0xFF000000u;
        }
    }
    return table;
}
}
void LibretroHost::video(const void* data, unsigned w, unsigned h, std::size_t pitch) {
    if (!active) return;
    LibretroHost& host = *active;
    const bool async = host.async_readback && host.hw_active && host.gl && host.gl->async_available();
    if (!data) { // a duplicate frame
        // A read still in flight would otherwise stay unseen until the next new frame.
        unsigned rw = 0, rh = 0;
        if (async && host.gl->finish_async(host.rgba, rw, rh) == 1) { host.width = rw; host.height = rh; host.video_changed = true; }
        return;
    }
    if (data == RETRO_HW_FRAME_BUFFER_VALID) {
        // The core drew into the hidden framebuffer: read it back for the TV.
        const auto started = std::chrono::steady_clock::now();
        if (!host.hw_active || w == 0 || h == 0 || w > 4096 || h > 4096) { host.error = "Unsupported core video buffer"; return; }
        if (async) {
            unsigned rw = 0, rh = 0;
            const int result = host.gl->read_async(w, h, host.hw.bottom_left_origin, host.rgba, rw, rh);
            if (result < 0) { host.error = "Unsupported core video buffer"; return; }
            if (result == 1) { host.width = rw; host.height = rh; host.video_changed = true; }
        } else {
            if (!host.gl->read(w, h, host.hw.bottom_left_origin, host.rgba)) { host.error = "Unsupported core video buffer"; return; }
            host.width = w; host.height = h; host.video_changed = true;
        }
        host.readback_usec += std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - started).count();
        return;
    }
    const unsigned bytes = host.pixel_format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4 : 2;
    if (w == 0 || h == 0 || w > 1024 || h > 1024 || pitch < w * bytes) {
        host.error = "Unsupported core video buffer"; return;
    }
    host.rgba.resize(static_cast<std::size_t>(w) * h * 4);
    // Locals and one 32-bit store per pixel: byte writes through rgba.data()
    // could alias anything, forcing the compiler to reload host state per pixel.
    auto* out = reinterpret_cast<std::uint32_t*>(host.rgba.data());
    const auto* source = static_cast<const std::uint8_t*>(data);
    if (bytes == 4) {
        for (unsigned y = 0; y < h; ++y, out += w) {
            const auto* row = reinterpret_cast<const std::uint32_t*>(source + y * pitch);
            for (unsigned x = 0; x < w; ++x) {
                const std::uint32_t value = row[x];
                out[x] = ((value >> 16) & 0xFF) | (value & 0xFF00) | ((value & 0xFF) << 16) | 0xFF000000u;
            }
        }
    } else {
        const std::uint32_t* table = lookup(host.pixel_format == RETRO_PIXEL_FORMAT_RGB565).data();
        for (unsigned y = 0; y < h; ++y, out += w) {
            const auto* row = reinterpret_cast<const std::uint16_t*>(source + y * pitch);
            for (unsigned x = 0; x < w; ++x) out[x] = table[row[x]];
        }
    }
    host.width = w; host.height = h; host.video_changed = true;
}
void LibretroHost::audio(std::int16_t left, std::int16_t right) {
    const std::int16_t pair[] = {left, right};
    audio_batch(pair, 1);
}
std::size_t LibretroHost::audio_batch(const std::int16_t* data, std::size_t frames) {
    if (!active || !data) return 0;
    if (!active->want_audio) return frames;
    std::lock_guard<std::mutex> lock(active->audio_mutex);
    if (frames > 32768 || active->pending_pcm.size() + frames * 2 > 65536) {
        active->audio_overflow = true; return 0;
    }
    active->pending_pcm.insert(active->pending_pcm.end(), data, data + frames * 2);
    return frames;
}
void LibretroHost::input_poll() {}
std::int16_t LibretroHost::input(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (!active || port != 0) return 0;
    const auto mask = active->input_buttons.load(std::memory_order_relaxed);
    if ((device & RETRO_DEVICE_MASK) == RETRO_DEVICE_ANALOG) {
        if (index == RETRO_DEVICE_INDEX_ANALOG_BUTTON && id >= RETRO_DEVICE_ID_JOYPAD_L2 && id <= RETRO_DEVICE_ID_JOYPAD_R2) {
            const auto pressure = active->input_triggers[id - RETRO_DEVICE_ID_JOYPAD_L2].load(std::memory_order_relaxed);
            return pressure > 0 ? pressure : ((mask >> id) & 1 ? 0x7FFF : 0);
        }
        if (index == RETRO_DEVICE_INDEX_ANALOG_BUTTON) return id < 16 && (mask >> id) & 1 ? 0x7FFF : 0;
        return index < 2 && id < 2 ? active->input_analog[index * 2 + id].load(std::memory_order_relaxed) : 0;
    }
    if (index != 0 || (device & RETRO_DEVICE_MASK) != RETRO_DEVICE_JOYPAD) return 0;
    if (id == RETRO_DEVICE_ID_JOYPAD_MASK) return static_cast<std::int16_t>(mask);
    return id < 16 ? (mask >> id) & 1 : 0;
}
// Cores' warnings and errors also go to <state>/crt_xr/core.log (XDG_STATE_HOME,
// else ~/.local/state), one flushed line at a time, so a core's last words survive
// a crash; the Steam session log only carries Godot's own output. So do LRPS2's
// game-database lines, info though they are: the disc serial it looked up and
// each fix it applied, which is what says whether a PS2 game got its fixes.
static std::FILE* core_log_file() {
    static std::FILE* file = [] {
        std::string folder;
        if (const char* state = std::getenv("XDG_STATE_HOME"); state && *state) folder = state;
        else if (const char* home = std::getenv("HOME"); home && *home) folder = std::string(home) + "/.local/state";
        else return static_cast<std::FILE*>(nullptr);
        std::error_code ignored;
        std::filesystem::create_directories(folder + "/crt_xr", ignored);
        return std::fopen((folder + "/crt_xr/core.log").c_str(), "a");
    }();
    return file;
}
void LibretroHost::log(retro_log_level level, const char* format, ...) {
    std::fputs("[Libretro] ", stderr);
    va_list arguments; va_start(arguments, format); std::vfprintf(stderr, format, arguments); va_end(arguments);
    const bool game_database = level == RETRO_LOG_INFO && format
        && (std::strncmp(format, "(GameDB)", 8) == 0 || std::strncmp(format, "[GameDB]", 8) == 0);
    if (level < RETRO_LOG_WARN && !game_database) return;
    static std::mutex file_mutex;
    std::lock_guard<std::mutex> lock(file_mutex);
    if (std::FILE* file = core_log_file()) {
        const auto now = std::chrono::system_clock::to_time_t(std::chrono::system_clock::now());
        char stamp[32]; std::strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", std::localtime(&now));
        std::fprintf(file, "%s %s ", stamp, level == RETRO_LOG_ERROR ? "ERROR" : level == RETRO_LOG_WARN ? "WARN" : "INFO");
        va_list copy; va_start(copy, format); std::vfprintf(file, format, copy); va_end(copy);
        std::fflush(file);
    }
}
std::vector<std::uint8_t> LibretroHost::serialize() {
    std::vector<std::uint8_t> state;
    if (!serialize_into(state)) return {};
    return state;
}
bool LibretroHost::serialize_into(std::vector<std::uint8_t>& state) {
    if (!loaded) { error = "No game loaded"; return false; }
    return on_core([&] {
        Use use(this);
        const auto size = fn_serialize_size();
        // GameCube states include RAM, ARAM, GPU state and memory cards.
        if (size == 0 || size > 256 * 1024 * 1024) { error = "Core returned unsupported state size: " + std::to_string(size); return false; }
        state.resize(size);
        if (!fn_serialize(state.data(), state.size())) { error = "Core failed to save state"; return false; }
        return true;
    });
}
bool LibretroHost::unserialize(const std::uint8_t* data, std::size_t size) {
    return on_core([&] {
        Use use(this);
        if (!loaded || size == 0 || size > 256 * 1024 * 1024 || !fn_unserialize(data, size)) { error = "Core rejected save state"; return false; }
        // A read started before the restore shows the old moment: drop it.
        if (async_readback && gl) gl->discard_async();
        return true;
    });
}
std::vector<std::uint8_t> LibretroHost::save_ram() const {
    if (!loaded) return {};
    return on_core([&] {
        Use use(this);
        const auto size = fn_get_memory_size(RETRO_MEMORY_SAVE_RAM);
        const auto* data = static_cast<const std::uint8_t*>(fn_get_memory_data(RETRO_MEMORY_SAVE_RAM));
        if (!data || size == 0 || size > 16 * 1024 * 1024) return std::vector<std::uint8_t>{};
        return std::vector<std::uint8_t>(data, data + size);
    });
}
bool LibretroHost::set_save_ram(const std::uint8_t* data, std::size_t size) {
    if (!loaded) { error = "SRAM size does not match this game"; return false; }
    return on_core([&] {
        Use use(this);
        if (size != fn_get_memory_size(RETRO_MEMORY_SAVE_RAM)) { error = "SRAM size does not match this game"; return false; }
        auto* memory = fn_get_memory_data(RETRO_MEMORY_SAVE_RAM);
        if (!memory || !data) return false;
        std::memcpy(memory, data, size); return true;
    });
}
void LibretroHost::set_option(const std::string& key, const std::string& value) { overrides[key] = value; }
unsigned LibretroHost::disc_count() const {
    if (!loaded || !disk.get_num_images) return 0;
    return on_core([&] { Use use(this); return disk.get_num_images(); });
}
unsigned LibretroHost::disc_index() const {
    if (!loaded || !disk.get_image_index) return 0;
    return on_core([&] { Use use(this); return disk.get_image_index(); });
}
std::string LibretroHost::disc_label(unsigned index) const {
    if (!loaded || !disk.get_image_label) return {};
    return on_core([&] {
        Use use(this);
        char label[256] = {};
        return std::string(disk.get_image_label(index, label, sizeof(label)) ? label : "");
    });
}
bool LibretroHost::change_disc(unsigned index) {
    if (!loaded || !disk.set_eject_state || !disk.set_image_index || index >= disc_count()) { error = "This game has no other disc"; return false; }
    return on_core([&] {
        Use use(this);
        if (!disk.set_eject_state(true) || !disk.set_image_index(index)) { error = "The core could not change disc"; return false; }
        insert_countdown = std::max(1, static_cast<int>(std::lround(fps)));
        return true;
    });
}
}
