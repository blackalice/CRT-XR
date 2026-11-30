// RetroAchievements end to end against the fixture core, with the server's
// replies written here: sign in, identify the game, unlock an achievement when
// the game's memory says so, report the unlock, keep progress, and read another
// game's list. Run once with SYSTEM_RAM only (Snes9x) and once with a published
// memory map (mGBA, Genesis Plus GX).
// Usage: crt-xr-achievements-test <fixture core> <rom> <save directory>
#include "achievements_engine.h"
#include "libretro_host.h"
#include "rc_consoles.h"
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
void check(bool value, const std::string& message) {
    if (!value) throw std::runtime_error(message);
    std::cout << "PASS: " << message << '\n';
}
bool has(const std::string& text, const std::string& part) { return text.find(part) != std::string::npos; }

const char* LOGIN = "{\"Success\":true,\"User\":\"Tester\",\"DisplayName\":\"Tester\",\"Token\":\"fixture-token\",\"Score\":0,\"SoftcoreScore\":15,\"Messages\":0}";
const char* GAME = "{\"Success\":true,\"GameId\":1234,\"Title\":\"Fixture Game\",\"ConsoleId\":3,"
    "\"ImageIconUrl\":\"https://media.retroachievements.org/Images/000001.png\",\"RichPresenceGameId\":1234,\"RichPresencePatch\":\"\","
    "\"Sets\":[{\"AchievementSetId\":1111,\"GameId\":1234,\"Title\":null,\"Type\":\"core\",\"ImageIconUrl\":\"https://media.retroachievements.org/Images/000001.png\","
    "\"Achievements\":[{\"ID\":5501,\"Title\":\"Press X\",\"Description\":\"Set the flag\",\"Flags\":3,\"Points\":10,\"MemAddr\":\"0xH0010=1\","
    "\"Author\":\"Fixture\",\"BadgeName\":\"00234\",\"Created\":1367266583,\"Modified\":1376929305},"
    "{\"ID\":5502,\"Title\":\"Never\",\"Description\":\"Stays locked\",\"Flags\":3,\"Points\":5,\"MemAddr\":\"0xH0011=9\","
    "\"Author\":\"Fixture\",\"BadgeName\":\"00235\",\"Created\":1367266583,\"Modified\":1376929305}],\"Leaderboards\":[]}]}";
const char* NO_UNLOCKS = "{\"Success\":true,\"Unlocks\":[],\"HardcoreUnlocks\":[],\"ServerNow\":1700000000}";
const char* AWARDED = "{\"Success\":true,\"Score\":0,\"SoftcoreScore\":25,\"AchievementID\":5501,\"AchievementsRemaining\":1}";
const char* MINE = "{\"Success\":true,\"UserUnlocks\":[5501],\"GameID\":1234,\"HardcoreMode\":false}";

std::string field(const std::string& post, const std::string& name) {
    const auto at = post.find(name + "=");
    if (at == std::string::npos || (at > 0 && post[at - 1] != '&')) return "";
    const auto start = at + name.size() + 1;
    return post.substr(start, post.find('&', start) - start);
}
std::string api(const crt_xr::AchievementRequest& request) { return field(request.post_data.empty() ? request.url.substr(request.url.find('?') + 1) : request.post_data, "r"); }

// Answers every queued request the way the server would; returns the APIs asked.
std::vector<std::string> serve(crt_xr::AchievementEngine& engine, int award_status = 200) {
    std::vector<std::string> asked;
    for (int round = 0; round < 8; ++round) {
        const auto requests = engine.take_requests();
        if (requests.empty()) break;
        for (const auto& request : requests) {
            const std::string name = api(request);
            asked.push_back(name);
            if (name == "login2") engine.finish_request(request.id, 200, LOGIN);
            else if (name == "achievementsets") engine.finish_request(request.id, 200, GAME);
            else if (name == "startsession") engine.finish_request(request.id, 200, NO_UNLOCKS);
            else if (name == "awardachievement") engine.finish_request(request.id, award_status, award_status == 200 ? AWARDED : "");
            else if (name == "unlocks") engine.finish_request(request.id, 200, MINE);
            else engine.finish_request(request.id, 200, "{\"Success\":true}");
        }
    }
    return asked;
}
std::string events_of(crt_xr::AchievementEngine& engine) {
    std::string all;
    for (const auto& event : engine.take_events()) all += event + "\n";
    return all;
}
}

int main(int argc, char** argv) {
    if (argc != 4) return 2;
    try {
        std::ifstream file(argv[2], std::ios::binary);
        const std::vector<std::uint8_t> rom((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
        const std::string hash = crt_xr::AchievementEngine::hash_file(RC_CONSOLE_SUPER_NINTENDO, argv[2]);
        check(hash.size() == 32 && hash == crt_xr::AchievementEngine::hash_buffer(RC_CONSOLE_SUPER_NINTENDO, rom.data(), rom.size()), "The cartridge's hash is read from its file");
        check(crt_xr::AchievementEngine::hash_file(RC_CONSOLE_SUPER_NINTENDO, "/missing/game.sfc").empty(), "A missing file has no hash");
        for (const bool mapped : {false, true}) {
            const std::string how = mapped ? " (memory map)" : " (SYSTEM_RAM)";
#ifdef _WIN32
            _putenv_s("CRT_XR_TEST_MEMORY_MAP", mapped ? "1" : "");
#else
            if (mapped) setenv("CRT_XR_TEST_MEMORY_MAP", "1", 1); else unsetenv("CRT_XR_TEST_MEMORY_MAP");
#endif
            crt_xr::LibretroHost host;
            check(host.load_core(argv[1]) && host.load_game(argv[2], argv[3]), "Fixture game loads" + how);
            check(mapped == (host.memory_descriptors().size() == 1), "The core's memory map is kept only when it publishes one" + how);
            if (mapped) check(std::string(host.memory_descriptors()[0].addrspace) == "WRAM" && host.memory_descriptors()[0].start == 0x7E0000, "Memory descriptors are copied with their address space");

            crt_xr::AchievementEngine engine;
            check(engine.user_agent_clause().rfind("rcheevos/", 0) == 0, "rcheevos names itself for the user agent");
            engine.login_password("Tester", "pa$$word");
            auto login = engine.take_requests();
            check(login.size() == 1 && api(login[0]) == "login2", "Signing in sends one login request");
            engine.finish_request(login[0].id, 200, LOGIN);
            const std::string signed_in = events_of(engine);
            check(has(signed_in, "\"type\":\"login\",\"ok\":true") && has(signed_in, "\"token\":\"fixture-token\"") && !has(signed_in, "pa$$word"),
                "Sign-in reports the token, never the password");
            check(engine.signed_in(), "The engine is signed in");

            engine.attach(&host, RC_CONSOLE_SUPER_NINTENDO);
            engine.load_game(hash);
            const auto asked = serve(engine);
            const std::string loaded = events_of(engine);
            check(has(loaded, "\"type\":\"game\",\"ok\":true") && has(loaded, "\"title\":\"Fixture Game\"") && has(loaded, "\"achievements\":2"), "The game is identified with its achievements" + how);
            bool session = false;
            for (const auto& name : asked) session = session || name == "startsession";
            check(session, "A Casual session starts");

            for (int frame = 0; frame < 6; ++frame) { host.step(0); engine.do_frame(); }
            check(!has(events_of(engine), "\"type\":\"unlock\""), "Nothing unlocks while the memory says no");
            const auto before = engine.progress();
            check(!before.empty(), "Progress can be kept with a save state");
            host.step(1 << RETRO_DEVICE_ID_JOYPAD_X);
            engine.do_frame();
            const std::string unlocked = events_of(engine);
            check(has(unlocked, "\"type\":\"unlock\"") && has(unlocked, "\"id\":5501") && has(unlocked, "\"title\":\"Press X\"") && has(unlocked, "\"points\":10"),
                "The achievement unlocks when the game's memory says so" + how);
            check(has(engine.achievements_json(), "\"id\":5501,\"points\":10,\"unlocked\":true"), "The list shows it unlocked");

            // The unlock reaches the server: offline first, then sent again.
            const auto offline = serve(engine, -2);
            bool award_tried = false;
            for (const auto& name : offline) award_tried = award_tried || name == "awardachievement";
            check(award_tried, "The unlock is sent to RetroAchievements");
            engine.idle(); // rcheevos raises connection changes on its next frame or idle call
            check(has(events_of(engine), "\"type\":\"disconnected\""), "A failed send is reported as disconnected");
            engine.take_requests(); // its own retry, if already due: answered by the resend below
            check(engine.resend_award(5501, hash, 30), "An unsent unlock can be sent again later");
            const auto resent = engine.take_requests();
            check(resent.size() == 1 && api(resent[0]) == "awardachievement" && field(resent[0].post_data, "a") == "5501" && field(resent[0].post_data, "h") == "0",
                "The resent unlock is a Casual award for that achievement");
            engine.finish_request(resent[0].id, 200, AWARDED);
            check(has(events_of(engine), "\"type\":\"award_sent\",\"id\":5501"), "A delivered unlock is reported");

            check(engine.restore_progress(before.data(), before.size()) && engine.restore_progress(nullptr, 0), "Progress restores, and can start afresh");

            engine.fetch_summary(hash, "page");
            const auto summary_asked = serve(engine);
            const std::string summary = events_of(engine);
            check(summary_asked.size() == 2 && summary_asked[0] == "achievementsets" && summary_asked[1] == "unlocks", "A game page asks for the list and the player's unlocks");
            check(has(summary, "\"type\":\"summary\",\"tag\":\"page\",\"ok\":true,\"known\":true") && has(summary, "\"id\":5501,\"points\":10,\"unlocked\":true") &&
                has(summary, "\"id\":5502,\"points\":5,\"unlocked\":false"), "The game page's list marks what the player has");

            engine.detach();
            check(!engine.game_loaded(), "Detaching unloads the game before the core closes");
            host.step(1 << RETRO_DEVICE_ID_JOYPAD_X);
            engine.do_frame(); // must not touch the detached core
            engine.logout();
            check(!engine.signed_in(), "Signing out forgets the session");
        }
    } catch (const std::exception& error) {
        std::cerr << "FAIL: " << error.what() << '\n';
        return 1;
    }
    return 0;
}
