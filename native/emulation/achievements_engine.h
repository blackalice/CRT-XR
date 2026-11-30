#pragma once
// RetroAchievements through rcheevos' rc_client, without Godot: the Godot class
// (achievements.cpp) and the native test (tests/achievements_test.cpp) share it.
//
// Networking stays with the caller. rcheevos asks for a request, the engine
// queues it (take_requests), the caller sends it with its own user agent and
// hands the reply back (finish_request). What happens is reported as small JSON
// objects (take_events): sign-in, game loaded, unlocks, connection trouble.
//
// Threads: do_frame runs where the core's frames run (the stream worker for
// hardware cores); every other call comes from the caller's main thread. One
// recursive lock covers every call into rc_client.
#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <vector>

struct rc_client_t;
struct rc_api_server_response_t;
typedef struct rc_libretro_memory_regions_t rc_libretro_memory_regions_t;

namespace crt_xr {
class LibretroHost;

struct AchievementRequest {
    std::int64_t id = 0;
    std::string url, post_data, content_type;
};

class AchievementEngine {
public:
    AchievementEngine();
    ~AchievementEngine();
    AchievementEngine(const AchievementEngine&) = delete;
    AchievementEngine& operator=(const AchievementEngine&) = delete;

    // "rcheevos/12.5", for the end of the caller's User-Agent.
    std::string user_agent_clause();

    // Networking. Status: the HTTP status, or -2 when the request never reached
    // the server (rcheevos retries those).
    std::vector<AchievementRequest> take_requests();
    void finish_request(std::int64_t id, int status, const std::string& body);
    std::size_t pending_requests();
    std::vector<std::string> take_events(); // JSON objects, oldest first

    // Account. Only the token is ever kept by the caller; the password goes
    // straight into the login request.
    void login_password(const std::string& username, const std::string& password);
    void login_token(const std::string& username, const std::string& token);
    void logout();
    bool signed_in();

    // The hash RetroAchievements knows the game by (rc_hash: headers skipped,
    // N64 byte order fixed and so on). Empty when it cannot be made. Safe on
    // any thread; takes no lock.
    static std::string hash_buffer(std::uint32_t console_id, const std::uint8_t* data, std::size_t size);
    static std::string hash_file(std::uint32_t console_id, const std::string& path);

    // The playing game. attach before load_game, detach before the core closes.
    void attach(const LibretroHost* host, std::uint32_t console_id);
    void detach();
    bool attached() const { return host != nullptr; }
    void load_game(const std::string& hash);
    bool game_loaded();
    void do_frame(); // after every real emulated frame, never a preview frame
    void idle();     // about once a second while no frames run
    void reset();    // the game was reset
    std::vector<std::uint8_t> progress();
    bool restore_progress(const std::uint8_t* data, std::size_t size); // null: start afresh
    std::string game_json();
    std::string achievements_json();
    std::string user_json();

    // Any game, without starting a session: its achievements and which this
    // player has. Reported as a "summary" event carrying the tag.
    void fetch_summary(const std::string& hash, const std::string& tag);
    // An unlock from an earlier session that never reached the server.
    // Reported as "award_sent", "award_pending" or "award_rejected".
    bool resend_award(std::uint32_t achievement_id, const std::string& hash, std::uint32_t seconds_since_unlock);

    // Used by the C callbacks.
    void enqueue(const char* url, const char* post_data, const char* content_type,
        void (*callback)(const rc_api_server_response_t*, void*), void* callback_data,
        std::function<void(const rc_api_server_response_t&)> internal = {});
    void push_event(std::string json);
    std::uint32_t read_memory(std::uint32_t address, std::uint8_t* buffer, std::uint32_t bytes);
    std::recursive_mutex client_mutex;
    rc_client_t* client = nullptr;
private:
    struct Pending {
        void (*callback)(const rc_api_server_response_t*, void*) = nullptr;
        void* data = nullptr;
        std::function<void(const rc_api_server_response_t&)> internal;
        std::uint32_t award = 0; // the achievement an awardachievement request is for
    };
    std::mutex queue_mutex;
    std::deque<AchievementRequest> outgoing;
    std::map<std::int64_t, Pending> pending;
    std::int64_t next_request = 1;
    std::mutex event_mutex;
    std::deque<std::string> events;
    const LibretroHost* host = nullptr;
    std::uint32_t console = 0;
    rc_libretro_memory_regions_t* regions = nullptr;
    bool regions_ready = false;
    void build_regions();
};

// Minimal JSON text for events.
std::string json_quote(const std::string& text);
}
