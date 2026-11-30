#include "achievements.h"
#include "rc_consoles.h"
#include <godot_cpp/core/class_db.hpp>
#include <algorithm>
#include <cstring>

using namespace godot;

namespace {
std::string utf8(const String& text) { return text.utf8().get_data(); }
String from(const std::string& text) { return String::utf8(text.c_str()); }
}

void RetroAchievements::_bind_methods() {
    ClassDB::bind_static_method("RetroAchievements", D_METHOD("console_ids"), &RetroAchievements::console_ids);
    ClassDB::bind_method(D_METHOD("user_agent_clause"), &RetroAchievements::user_agent_clause);
    ClassDB::bind_method(D_METHOD("take_requests"), &RetroAchievements::take_requests);
    ClassDB::bind_method(D_METHOD("finish_request", "id", "status", "body"), &RetroAchievements::finish_request);
    ClassDB::bind_method(D_METHOD("pending_requests"), &RetroAchievements::pending_requests);
    ClassDB::bind_method(D_METHOD("take_events"), &RetroAchievements::take_events);
    ClassDB::bind_method(D_METHOD("login_password", "username", "password"), &RetroAchievements::login_password);
    ClassDB::bind_method(D_METHOD("login_token", "username", "token"), &RetroAchievements::login_token);
    ClassDB::bind_method(D_METHOD("logout"), &RetroAchievements::logout);
    ClassDB::bind_method(D_METHOD("signed_in"), &RetroAchievements::signed_in);
    ClassDB::bind_method(D_METHOD("hash_file", "console_id", "path"), &RetroAchievements::hash_file);
    ClassDB::bind_method(D_METHOD("load_game", "hash"), &RetroAchievements::load_game);
    ClassDB::bind_method(D_METHOD("game_loaded"), &RetroAchievements::game_loaded);
    ClassDB::bind_method(D_METHOD("idle"), &RetroAchievements::idle);
    ClassDB::bind_method(D_METHOD("reset"), &RetroAchievements::reset);
    ClassDB::bind_method(D_METHOD("progress"), &RetroAchievements::progress);
    ClassDB::bind_method(D_METHOD("restore_progress", "state"), &RetroAchievements::restore_progress);
    ClassDB::bind_method(D_METHOD("game"), &RetroAchievements::game);
    ClassDB::bind_method(D_METHOD("achievements"), &RetroAchievements::achievements);
    ClassDB::bind_method(D_METHOD("user"), &RetroAchievements::user);
    ClassDB::bind_method(D_METHOD("fetch_summary", "hash", "tag"), &RetroAchievements::fetch_summary);
    ClassDB::bind_method(D_METHOD("resend_award", "achievement_id", "hash", "seconds_since_unlock"), &RetroAchievements::resend_award);
}

// RetroAchievements' console numbers for CRT XR's systems in scope: cartridge
// consoles whose cores RetroAchievements accepts. NES (Nestopia) and
// PlayStation (PCSX ReARMed) are left out on purpose: RetroAchievements marks
// those cores unusable. Game Boy covers Color too (decided by the game's file).
Dictionary RetroAchievements::console_ids() {
    Dictionary ids;
    ids["snes"] = RC_CONSOLE_SUPER_NINTENDO;
    ids["gameboy"] = RC_CONSOLE_GAMEBOY;
    ids["gameboy_color"] = RC_CONSOLE_GAMEBOY_COLOR;
    ids["gba"] = RC_CONSOLE_GAMEBOY_ADVANCE;
    ids["megadrive"] = RC_CONSOLE_MEGA_DRIVE;
    ids["mastersystem"] = RC_CONSOLE_MASTER_SYSTEM;
    ids["gamegear"] = RC_CONSOLE_GAME_GEAR;
    ids["atari2600"] = RC_CONSOLE_ATARI_2600;
    ids["atarilynx"] = RC_CONSOLE_ATARI_LYNX;
    ids["ngpc"] = RC_CONSOLE_NEOGEO_POCKET;
    ids["vectrex"] = RC_CONSOLE_VECTREX;
    ids["pcengine"] = RC_CONSOLE_PC_ENGINE;
    return ids;
}

String RetroAchievements::user_agent_clause() { return from(engine_->user_agent_clause()); }

Array RetroAchievements::take_requests() {
    Array result;
    for (const auto& request : engine_->take_requests()) {
        Dictionary entry;
        entry["id"] = request.id;
        entry["url"] = from(request.url);
        entry["post_data"] = from(request.post_data);
        entry["content_type"] = from(request.content_type);
        result.push_back(entry);
    }
    return result;
}

void RetroAchievements::finish_request(int64_t id, int status, const PackedByteArray& body) {
    const std::string text(reinterpret_cast<const char*>(body.ptr()), static_cast<std::size_t>(body.size()));
    engine_->finish_request(id, status, text);
}

int RetroAchievements::pending_requests() { return static_cast<int>(engine_->pending_requests()); }

PackedStringArray RetroAchievements::take_events() {
    PackedStringArray result;
    for (const auto& event : engine_->take_events()) result.push_back(from(event));
    return result;
}

void RetroAchievements::login_password(const String& username, const String& password) { engine_->login_password(utf8(username), utf8(password)); }
void RetroAchievements::login_token(const String& username, const String& token) { engine_->login_token(utf8(username), utf8(token)); }
void RetroAchievements::logout() { engine_->logout(); }
bool RetroAchievements::signed_in() { return engine_->signed_in(); }
String RetroAchievements::hash_file(int console_id, const String& path) { return from(crt_xr::AchievementEngine::hash_file(static_cast<std::uint32_t>(console_id), utf8(path))); }
void RetroAchievements::load_game(const String& hash) { engine_->load_game(utf8(hash)); }
bool RetroAchievements::game_loaded() { return engine_->game_loaded(); }
void RetroAchievements::idle() { engine_->idle(); }
void RetroAchievements::reset() { engine_->reset(); }

PackedByteArray RetroAchievements::progress() {
    const auto bytes = engine_->progress();
    PackedByteArray result;
    result.resize(static_cast<int64_t>(bytes.size()));
    if (!bytes.empty()) std::memcpy(result.ptrw(), bytes.data(), bytes.size());
    return result;
}

bool RetroAchievements::restore_progress(const PackedByteArray& state) {
    return engine_->restore_progress(state.is_empty() ? nullptr : state.ptr(), static_cast<std::size_t>(state.size()));
}

String RetroAchievements::game() { return from(engine_->game_json()); }
String RetroAchievements::achievements() { return from(engine_->achievements_json()); }
String RetroAchievements::user() { return from(engine_->user_json()); }
void RetroAchievements::fetch_summary(const String& hash, const String& tag) { engine_->fetch_summary(utf8(hash), utf8(tag)); }
bool RetroAchievements::resend_award(int64_t achievement_id, const String& hash, int64_t seconds_since_unlock) {
    if (achievement_id <= 0 || seconds_since_unlock < 0) return false;
    return engine_->resend_award(static_cast<std::uint32_t>(achievement_id), utf8(hash), static_cast<std::uint32_t>(std::min<int64_t>(seconds_since_unlock, 0xFFFFFFFF)));
}
