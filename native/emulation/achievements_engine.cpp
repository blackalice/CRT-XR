#include "achievements_engine.h"
#include "libretro_host.h"
#include "rc_client.h"
#include "rc_consoles.h"
#include "rc_hash.h"
#include "rc_api_runtime.h"
#include "rc_api_user.h"
#include "rc_libretro.h"
#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <memory>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <fstream>

namespace crt_xr {
namespace {
AchievementEngine* engine_of(rc_client_t* client) { return static_cast<AchievementEngine*>(rc_client_get_userdata(client)); }

// rc_libretro asks for core memory through a callback without user data.
thread_local const LibretroHost* memory_host = nullptr;
void RC_CCONV core_memory_info(std::uint32_t id, rc_libretro_core_memory_info_t* info) {
    info->data = memory_host ? static_cast<std::uint8_t*>(memory_host->memory_data(id)) : nullptr;
    info->size = memory_host && info->data ? memory_host->memory_size(id) : 0;
}

std::uint32_t RC_CCONV read_memory(std::uint32_t address, std::uint8_t* buffer, std::uint32_t bytes, rc_client_t* client) {
    return engine_of(client)->read_memory(address, buffer, bytes);
}

void RC_CCONV server_call(const rc_api_request_t* request, rc_client_server_callback_t callback, void* data, rc_client_t* client) {
    engine_of(client)->enqueue(request->url, request->post_data, request->content_type, callback, data);
}

std::string text(const char* value) { return value ? value : ""; }

std::string achievement_fields(const rc_client_achievement_t& achievement) {
    char badge[256] = "", locked[256] = "";
    rc_client_achievement_get_image_url(&achievement, RC_CLIENT_ACHIEVEMENT_STATE_UNLOCKED, badge, sizeof(badge));
    rc_client_achievement_get_image_url(&achievement, RC_CLIENT_ACHIEVEMENT_STATE_ACTIVE, locked, sizeof(locked));
    char numbers[160];
    std::snprintf(numbers, sizeof(numbers), "\"id\":%u,\"points\":%u,\"unlocked\":%s,\"unlock_time\":%lld,\"percent\":%.1f,",
        achievement.id, achievement.points, (achievement.unlocked & RC_CLIENT_ACHIEVEMENT_UNLOCKED_SOFTCORE) ? "true" : "false",
        static_cast<long long>(achievement.unlock_time), static_cast<double>(achievement.measured_percent));
    return std::string(numbers) + "\"title\":" + json_quote(text(achievement.title)) + ",\"description\":" + json_quote(text(achievement.description)) +
        ",\"progress\":" + json_quote(achievement.measured_progress) + ",\"badge_url\":" + json_quote(badge) + ",\"badge_locked_url\":" + json_quote(locked);
}

void RC_CCONV handle_event(const rc_client_event_t* event, rc_client_t* client) {
    AchievementEngine& engine = *engine_of(client);
    const auto simple = [&](const char* type) { engine.push_event(std::string("{\"type\":\"") + type + "\"}"); };
    const auto about = [&](const char* type) {
        if (!event->achievement) return simple(type);
        engine.push_event(std::string("{\"type\":\"") + type + "\"," + achievement_fields(*event->achievement) +
            ",\"at\":" + std::to_string(static_cast<long long>(std::time(nullptr))) + "}");
    };
    switch (event->type) {
    case RC_CLIENT_EVENT_ACHIEVEMENT_TRIGGERED: about("unlock"); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_SHOW: about("challenge"); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_CHALLENGE_INDICATOR_HIDE: about("challenge_hide"); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_SHOW:
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_UPDATE: about("progress"); break;
    case RC_CLIENT_EVENT_ACHIEVEMENT_PROGRESS_INDICATOR_HIDE: simple("progress_hide"); break;
    case RC_CLIENT_EVENT_GAME_COMPLETED: simple("mastered"); break;
    case RC_CLIENT_EVENT_RESET: simple("reset"); break;
    case RC_CLIENT_EVENT_DISCONNECTED: simple("disconnected"); break;
    case RC_CLIENT_EVENT_RECONNECTED: simple("reconnected"); break;
    case RC_CLIENT_EVENT_SERVER_ERROR:
        engine.push_event("{\"type\":\"server_error\",\"message\":" + json_quote(event->server_error ? text(event->server_error->error_message) : "") +
            ",\"api\":" + json_quote(event->server_error ? text(event->server_error->api) : "") + "}");
        break;
    default: break; // leaderboards stay off in Casual
    }
}

void RC_CCONV login_done(int result, const char* error, rc_client_t* client, void*) {
    AchievementEngine& engine = *engine_of(client);
    const rc_client_user_t* user = result == RC_OK ? rc_client_get_user_info(client) : nullptr;
    std::string json = "{\"type\":\"login\",\"ok\":" + std::string(user ? "true" : "false") + ",\"code\":" + std::to_string(result) +
        ",\"message\":" + json_quote(text(error));
    // The token goes to the caller once, to be kept; the password never comes back.
    if (user) json += ",\"username\":" + json_quote(text(user->username)) + ",\"display_name\":" + json_quote(text(user->display_name)) +
        ",\"token\":" + json_quote(text(user->token)) + ",\"score\":" + std::to_string(user->score_softcore);
    engine.push_event(json + "}");
}

void RC_CCONV game_done(int result, const char* error, rc_client_t* client, void*) {
    AchievementEngine& engine = *engine_of(client);
    const bool ok = result == RC_OK && rc_client_is_game_loaded(client);
    std::string json = "{\"type\":\"game\",\"ok\":" + std::string(ok ? "true" : "false") + ",\"code\":" + std::to_string(result) +
        ",\"message\":" + json_quote(text(error)) + ",\"unknown\":" + (result == RC_NO_GAME_LOADED ? "true" : "false");
    if (ok) json += ",\"game\":" + engine.game_json();
    engine.push_event(json + "}");
}

bool already_awarded(const char* message) {
    if (!message) return false;
    std::string lower(message);
    std::transform(lower.begin(), lower.end(), lower.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return lower.find("already") != std::string::npos;
}

// The achievement an awardachievement POST is for (its "a" field), else 0.
std::uint32_t award_target(const char* post_data) {
    if (!post_data || !std::strstr(post_data, "r=awardachievement")) return 0;
    const std::string body(post_data);
    for (std::size_t at = 0; at < body.size();) {
        const auto end = std::min(body.find('&', at), body.size());
        if (body.compare(at, 2, "a=") == 0) return static_cast<std::uint32_t>(std::strtoul(body.c_str() + at + 2, nullptr, 10));
        at = end + 1;
    }
    return 0;
}
}

std::string json_quote(const std::string& value) {
    std::string out = "\"";
    for (const unsigned char c : value) {
        switch (c) {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
            if (c < 0x20) { char escaped[8]; std::snprintf(escaped, sizeof(escaped), "\\u%04x", c); out += escaped; }
            else out += static_cast<char>(c);
        }
    }
    return out + "\"";
}

AchievementEngine::AchievementEngine() {
    client = rc_client_create(crt_xr::read_memory, server_call);
    rc_client_set_userdata(client, this);
    rc_client_set_event_handler(client, handle_event);
    // Casual only: CRT XR is not an approved client, and rcheevos starts in Hardcore.
    rc_client_set_hardcore_enabled(client, 0);
    rc_client_set_unofficial_enabled(client, 0);
    rc_client_set_encore_mode_enabled(client, 0);
    regions = new rc_libretro_memory_regions_t{};
}

AchievementEngine::~AchievementEngine() {
    detach();
    {
        std::lock_guard<std::recursive_mutex> lock(client_mutex);
        rc_client_destroy(client);
        client = nullptr;
    }
    delete regions;
}

std::string AchievementEngine::user_agent_clause() {
    char clause[64] = "";
    rc_client_get_user_agent_clause(client, clause, sizeof(clause));
    return clause;
}

void AchievementEngine::enqueue(const char* url, const char* post_data, const char* content_type,
    void (*callback)(const rc_api_server_response_t*, void*), void* callback_data, std::function<void(const rc_api_server_response_t&)> internal) {
    std::lock_guard<std::mutex> lock(queue_mutex);
    AchievementRequest request;
    request.id = next_request++;
    request.url = text(url);
    request.post_data = text(post_data);
    request.content_type = text(content_type);
    Pending entry;
    entry.callback = callback;
    entry.data = callback_data;
    entry.internal = std::move(internal);
    entry.award = award_target(post_data);
    pending[request.id] = std::move(entry);
    outgoing.push_back(std::move(request));
}

std::vector<AchievementRequest> AchievementEngine::take_requests() {
    std::lock_guard<std::mutex> lock(queue_mutex);
    std::vector<AchievementRequest> result(outgoing.begin(), outgoing.end());
    outgoing.clear();
    return result;
}

std::size_t AchievementEngine::pending_requests() {
    std::lock_guard<std::mutex> lock(queue_mutex);
    return pending.size();
}

void AchievementEngine::finish_request(std::int64_t id, int status, const std::string& body) {
    Pending entry;
    {
        std::lock_guard<std::mutex> lock(queue_mutex);
        const auto found = pending.find(id);
        if (found == pending.end()) return;
        entry = std::move(found->second);
        pending.erase(found);
    }
    rc_api_server_response_t response{body.c_str(), body.size(), status};
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    if (entry.internal) entry.internal(response);
    else if (entry.callback) entry.callback(&response, entry.data);
    // An unlock that reached the server (or was there already) can leave the
    // caller's offline list.
    if (entry.award && status == 200) {
        rc_api_award_achievement_response_t award{};
        if (rc_api_process_award_achievement_server_response(&award, &response) == RC_OK &&
            (award.response.succeeded || already_awarded(award.response.error_message)))
            push_event("{\"type\":\"award_sent\",\"id\":" + std::to_string(entry.award) + "}");
        rc_api_destroy_award_achievement_response(&award);
    }
}

void AchievementEngine::push_event(std::string json) {
    std::lock_guard<std::mutex> lock(event_mutex);
    events.push_back(std::move(json));
}

std::vector<std::string> AchievementEngine::take_events() {
    std::lock_guard<std::mutex> lock(event_mutex);
    std::vector<std::string> result(events.begin(), events.end());
    events.clear();
    return result;
}

void AchievementEngine::login_password(const std::string& username, const std::string& password) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    rc_client_begin_login_with_password(client, username.c_str(), password.c_str(), login_done, nullptr);
}

void AchievementEngine::login_token(const std::string& username, const std::string& token) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    rc_client_begin_login_with_token(client, username.c_str(), token.c_str(), login_done, nullptr);
}

void AchievementEngine::logout() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    rc_client_logout(client);
}

bool AchievementEngine::signed_in() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    return rc_client_get_user_info(client) != nullptr;
}

std::string AchievementEngine::hash_buffer(std::uint32_t console_id, const std::uint8_t* data, std::size_t size) {
    char hash[33] = "";
    if (!data || !size || !rc_hash_generate_from_buffer(hash, console_id, data, size)) return "";
    return hash;
}

std::string AchievementEngine::hash_file(std::uint32_t console_id, const std::string& path) {
    // Read here rather than by rc_hash's fopen, which on Windows cannot open
    // every UTF-8 path. Cartridges only: 64 MiB at most.
    std::ifstream file(std::filesystem::u8path(path), std::ios::binary | std::ios::ate);
    if (!file) return "";
    const auto size = file.tellg();
    if (size <= 0 || size > 64 * 1024 * 1024) return "";
    std::vector<std::uint8_t> bytes(static_cast<std::size_t>(size));
    file.seekg(0);
    if (!file.read(reinterpret_cast<char*>(bytes.data()), size)) return "";
    return hash_buffer(console_id, bytes.data(), bytes.size());
}

void AchievementEngine::attach(const LibretroHost* core, std::uint32_t console_id) {
    detach();
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    host = core;
    console = console_id;
}

// The console's address space over the core's memory: its published map, or
// SYSTEM_RAM and SAVE_RAM. Built on first read, once the game (and with it the
// console RetroAchievements files it under, GB or GBC) is known.
void AchievementEngine::build_regions() {
    if (regions_ready || !host) return;
    const rc_client_game_t* game = rc_client_get_game_info(client);
    const std::uint32_t id = game && game->console_id ? game->console_id : console;
    const auto& descriptors = host->memory_descriptors();
    retro_memory_map map{descriptors.data(), static_cast<unsigned>(descriptors.size())};
    memory_host = host;
    regions_ready = rc_libretro_memory_init(regions, descriptors.empty() ? nullptr : &map, core_memory_info, id) != 0;
    memory_host = nullptr;
}

std::uint32_t AchievementEngine::read_memory(std::uint32_t address, std::uint8_t* buffer, std::uint32_t bytes) {
    build_regions();
    return regions_ready ? rc_libretro_memory_read(regions, address, buffer, bytes) : 0;
}

void AchievementEngine::detach() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    // Unload first: nothing may read the core's memory once it closes.
    if (client) rc_client_unload_game(client);
    if (regions_ready) rc_libretro_memory_destroy(regions);
    *regions = {};
    regions_ready = false;
    host = nullptr;
    console = 0;
}

void AchievementEngine::load_game(const std::string& hash) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    if (!host || hash.empty()) {
        push_event("{\"type\":\"game\",\"ok\":false,\"code\":0,\"message\":\"No game to identify\",\"unknown\":true}");
        return;
    }
    rc_client_begin_load_game(client, hash.c_str(), game_done, nullptr);
}

bool AchievementEngine::game_loaded() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    return rc_client_is_game_loaded(client) != 0;
}

void AchievementEngine::do_frame() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    if (host) rc_client_do_frame(client);
}

void AchievementEngine::idle() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    rc_client_idle(client);
}

void AchievementEngine::reset() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    rc_client_reset(client);
}

std::vector<std::uint8_t> AchievementEngine::progress() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    if (!rc_client_is_game_loaded(client)) return {};
    std::vector<std::uint8_t> bytes(rc_client_progress_size(client));
    if (bytes.empty() || rc_client_serialize_progress_sized(client, bytes.data(), bytes.size()) != RC_OK) return {};
    return bytes;
}

bool AchievementEngine::restore_progress(const std::uint8_t* data, std::size_t size) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    if (!rc_client_is_game_loaded(client)) return false;
    return rc_client_deserialize_progress_sized(client, size ? data : nullptr, size) == RC_OK;
}

std::string AchievementEngine::game_json() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    const rc_client_game_t* game = rc_client_get_game_info(client);
    if (!game || !rc_client_is_game_loaded(client)) return "{}";
    rc_client_user_game_summary_t summary{};
    rc_client_get_user_game_summary(client, &summary);
    char badge[256] = "";
    rc_client_game_get_image_url(game, badge, sizeof(badge));
    char numbers[200];
    std::snprintf(numbers, sizeof(numbers), "{\"id\":%u,\"console_id\":%u,\"achievements\":%u,\"unlocked\":%u,\"points\":%u,\"points_unlocked\":%u,\"unsupported\":%u,",
        game->id, game->console_id, summary.num_core_achievements, summary.num_unlocked_achievements, summary.points_core, summary.points_unlocked, summary.num_unsupported_achievements);
    return std::string(numbers) + "\"title\":" + json_quote(text(game->title)) + ",\"hash\":" + json_quote(text(game->hash)) + ",\"badge_url\":" + json_quote(badge) + "}";
}

std::string AchievementEngine::achievements_json() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    std::string json = "[";
    rc_client_achievement_list_t* list = rc_client_create_achievement_list(client, RC_CLIENT_ACHIEVEMENT_CATEGORY_CORE, RC_CLIENT_ACHIEVEMENT_LIST_GROUPING_PROGRESS);
    if (!list) return "[]";
    bool first = true;
    for (std::uint32_t b = 0; b < list->num_buckets; ++b) {
        const auto& bucket = list->buckets[b];
        for (std::uint32_t i = 0; i < bucket.num_achievements; ++i) {
            if (!first) json += ",";
            first = false;
            json += "{" + achievement_fields(*bucket.achievements[i]) + ",\"group\":" + json_quote(text(bucket.label)) + "}";
        }
    }
    rc_client_destroy_achievement_list(list);
    return json + "]";
}

std::string AchievementEngine::user_json() {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    const rc_client_user_t* user = rc_client_get_user_info(client);
    if (!user) return "{}";
    return "{\"username\":" + json_quote(text(user->username)) + ",\"display_name\":" + json_quote(text(user->display_name)) +
        ",\"score\":" + std::to_string(user->score_softcore) + "}";
}

void AchievementEngine::fetch_summary(const std::string& hash, const std::string& tag) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    const auto fail = [this, tag](const std::string& message) {
        push_event("{\"type\":\"summary\",\"tag\":" + json_quote(tag) + ",\"ok\":false,\"message\":" + json_quote(message) + "}");
    };
    const rc_client_user_t* user = rc_client_get_user_info(client);
    if (!user) return fail("Sign in to RetroAchievements first.");
    if (hash.empty()) return fail("This game couldn't be read.");
    const std::string username = text(user->username), token = text(user->token);
    rc_api_fetch_game_sets_request_t params{};
    params.username = username.c_str();
    params.api_token = token.c_str();
    params.game_hash = hash.c_str();
    rc_api_request_t request{};
    if (rc_api_init_fetch_game_sets_request(&request, &params) != RC_OK) return fail("The request couldn't be made.");
    enqueue(request.url, request.post_data, request.content_type, nullptr, nullptr, [this, tag, username, token, fail](const rc_api_server_response_t& reply) {
        rc_api_fetch_game_sets_response_t sets{};
        const int result = rc_api_process_fetch_game_sets_server_response(&sets, &reply);
        if (result != RC_OK || !sets.response.succeeded) {
            const std::string message = reply.http_status_code < 0 ? "offline" : text(sets.response.error_message);
            rc_api_destroy_fetch_game_sets_response(&sets);
            // An unrecognised hash is an answer, not a failure.
            if (reply.http_status_code == 200 && message.find("Unknown") != std::string::npos) {
                push_event("{\"type\":\"summary\",\"tag\":" + json_quote(tag) + ",\"ok\":true,\"known\":false}");
                return;
            }
            return fail(message.empty() ? "RetroAchievements didn't answer." : message);
        }
        if (!sets.id) {
            rc_api_destroy_fetch_game_sets_response(&sets);
            push_event("{\"type\":\"summary\",\"tag\":" + json_quote(tag) + ",\"ok\":true,\"known\":false}");
            return;
        }
        struct Entry { std::uint32_t id, points; std::string title, description, badge, locked; };
        auto entries = std::make_shared<std::vector<Entry>>();
        for (std::uint32_t s = 0; s < sets.num_sets; ++s) {
            const auto& set = sets.sets[s];
            if (set.type != RC_ACHIEVEMENT_SET_TYPE_CORE) continue;
            for (std::uint32_t a = 0; a < set.num_achievements; ++a) {
                const auto& achievement = set.achievements[a];
                if (achievement.category != RC_ACHIEVEMENT_CATEGORY_CORE) continue;
                entries->push_back({achievement.id, achievement.points, text(achievement.title), text(achievement.description), text(achievement.badge_url), text(achievement.badge_locked_url)});
            }
        }
        char numbers[64];
        std::snprintf(numbers, sizeof(numbers), "{\"id\":%u,\"console_id\":%u,", sets.id, sets.console_id);
        const std::string game = std::string(numbers) + "\"title\":" + json_quote(text(sets.title)) + ",\"badge_url\":" + json_quote(text(sets.image_url)) + "}";
        const std::uint32_t game_id = sets.id;
        rc_api_destroy_fetch_game_sets_response(&sets);
        rc_api_fetch_user_unlocks_request_t unlock_params{};
        unlock_params.username = username.c_str();
        unlock_params.api_token = token.c_str();
        unlock_params.game_id = game_id;
        unlock_params.hardcore = 0;
        rc_api_request_t unlocks{};
        if (rc_api_init_fetch_user_unlocks_request(&unlocks, &unlock_params) != RC_OK) return fail("The request couldn't be made.");
        enqueue(unlocks.url, unlocks.post_data, unlocks.content_type, nullptr, nullptr, [this, tag, game, entries, fail](const rc_api_server_response_t& answer) {
            rc_api_fetch_user_unlocks_response_t mine{};
            const int code = rc_api_process_fetch_user_unlocks_server_response(&mine, &answer);
            if (code != RC_OK || !mine.response.succeeded) {
                rc_api_destroy_fetch_user_unlocks_response(&mine);
                return fail(answer.http_status_code < 0 ? "offline" : "Your unlocks couldn't be read.");
            }
            std::vector<std::uint32_t> have(mine.achievement_ids, mine.achievement_ids + mine.num_achievement_ids);
            rc_api_destroy_fetch_user_unlocks_response(&mine);
            std::string list = "[";
            for (std::size_t i = 0; i < entries->size(); ++i) {
                const Entry& e = (*entries)[i];
                const bool unlocked = std::find(have.begin(), have.end(), e.id) != have.end();
                if (i) list += ",";
                list += "{\"id\":" + std::to_string(e.id) + ",\"points\":" + std::to_string(e.points) + ",\"unlocked\":" + (unlocked ? "true" : "false") +
                    ",\"title\":" + json_quote(e.title) + ",\"description\":" + json_quote(e.description) + ",\"badge_url\":" + json_quote(e.badge) +
                    ",\"badge_locked_url\":" + json_quote(e.locked) + "}";
            }
            push_event("{\"type\":\"summary\",\"tag\":" + json_quote(tag) + ",\"ok\":true,\"known\":true,\"game\":" + game + ",\"achievements\":" + list + "]}");
        });
        rc_api_destroy_request(&unlocks);
    });
    rc_api_destroy_request(&request);
}

bool AchievementEngine::resend_award(std::uint32_t achievement_id, const std::string& hash, std::uint32_t seconds_since_unlock) {
    std::lock_guard<std::recursive_mutex> lock(client_mutex);
    const rc_client_user_t* user = rc_client_get_user_info(client);
    if (!user || !achievement_id) return false;
    rc_api_award_achievement_request_t params{};
    params.username = user->username;
    params.api_token = user->token;
    params.achievement_id = achievement_id;
    params.hardcore = 0;
    params.game_hash = hash.c_str();
    params.seconds_since_unlock = seconds_since_unlock;
    rc_api_request_t request{};
    if (rc_api_init_award_achievement_request(&request, &params) != RC_OK) return false;
    // finish_request reports award_sent itself (the POST names the achievement);
    // this only tells the caller about the other outcomes.
    enqueue(request.url, request.post_data, request.content_type, nullptr, nullptr, [this, achievement_id](const rc_api_server_response_t& reply) {
        if (reply.http_status_code != 200) {
            push_event("{\"type\":\"award_pending\",\"id\":" + std::to_string(achievement_id) + "}");
            return;
        }
        rc_api_award_achievement_response_t award{};
        const int code = rc_api_process_award_achievement_server_response(&award, &reply);
        if (code == RC_OK && !award.response.succeeded && !already_awarded(award.response.error_message))
            push_event("{\"type\":\"award_rejected\",\"id\":" + std::to_string(achievement_id) + ",\"message\":" + json_quote(text(award.response.error_message)) + "}");
        else if (code != RC_OK)
            push_event("{\"type\":\"award_pending\",\"id\":" + std::to_string(achievement_id) + "}");
        rc_api_destroy_award_achievement_response(&award);
    });
    rc_api_destroy_request(&request);
    return true;
}
}
