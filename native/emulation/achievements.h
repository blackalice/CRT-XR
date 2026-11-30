#pragma once
#include "achievements_engine.h"
#include <memory>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

// RetroAchievements for GDScript (scripts/achievements/retro_achievements.gd).
// One lives for the whole session: signing in and the game page work with no
// game loaded. A RetroCore borrows it while a game plays (attach_achievements).
class RetroAchievements : public godot::RefCounted {
    GDCLASS(RetroAchievements, godot::RefCounted)
    std::unique_ptr<crt_xr::AchievementEngine> engine_ = std::make_unique<crt_xr::AchievementEngine>();
protected:
    static void _bind_methods();
public:
    crt_xr::AchievementEngine& engine() { return *engine_; }
    static godot::Dictionary console_ids();
    godot::String user_agent_clause();
    godot::Array take_requests();
    void finish_request(int64_t id, int status, const godot::PackedByteArray& body);
    int pending_requests();
    godot::PackedStringArray take_events();
    void login_password(const godot::String& username, const godot::String& password);
    void login_token(const godot::String& username, const godot::String& token);
    void logout();
    bool signed_in();
    godot::String hash_file(int console_id, const godot::String& path);
    void load_game(const godot::String& hash);
    bool game_loaded();
    void idle();
    void reset();
    godot::PackedByteArray progress();
    bool restore_progress(const godot::PackedByteArray& state);
    godot::String game();
    godot::String achievements();
    godot::String user();
    void fetch_summary(const godot::String& hash, const godot::String& tag);
    bool resend_award(int64_t achievement_id, const godot::String& hash, int64_t seconds_since_unlock);
};
