// Link Sentinel's stock engine.cpp. Pipe extras/sentinel-1.0.2.json to stdin.
// All configuration and synthetic chat live only in this process.
#include "engine.h"

#include <iostream>
#include <iterator>
#include <stdexcept>
#include <string>

static void check(bool ok, const char* message) {
    if (!ok) throw std::runtime_error(message);
}

int main() try {
    const std::string text(std::istreambuf_iterator<char>{std::cin}, {});
    const auto alerts = sentinel::parse_import(text);
    check(alerts.size() == 7, "Expected five clean calls and two legacy rules");
    sentinel::Engine engine;
    engine.config = sentinel::normalize_config({{"alerts", alerts}});
    sentinel::Snapshot player;
    player.in_zone = player.alive = true;
    player.character = "Liora";
    const std::string handoff = "Mira tells you, '[LL 1234abcd] Mira Healing on Thorne - Liora next in 2.5s'";
    const std::string sos = "Brom tells the raid, '[LL 1234abcd] Brom Extra heals needed on Thorne'";
    check(engine.chat(player, handoff, 257, 0).empty(), "Import must start quiet");
    for (auto& rule : engine.config["alerts"]) {
        check(!rule.at("enabled").get<bool>(), "Each rule requires explicit activation");
        check(rule.at("overlay").get<bool>() && rule.at("sound").get<bool>(), "Banner or sound missing");
        check(!rule.at("chat").get<bool>() && !rule.at("speech").get<bool>(), "Unexpected output");
        rule["enabled"] = true;
    }
    const auto expect = [&](const std::string& line, unsigned ms, const std::string& name) {
        const auto out = engine.chat(player, line, 0, ms);
        if (name.empty()) check(out.empty(), "Unexpected notification");
        else check(out.size() == 1 && out.front().name == name && !out.front().test, "Wrong notification");
    };
    expect(handoff, 1000, "Lifeline handoff");
    expect(handoff, 1350, "");
    expect("Mira tells HealTeam:2, '[LL 98fedcba] Mira CALL on Thorne - LIORA next'", 1500, "Lifeline handoff");
    expect("Brom tells the group, '[LL 00000000] Brom SKIP on Vera - Liora next in 4.167s'", 2000, "Lifeline handoff");
    expect(sos, 2100, "Lifeline emergency");
    expect(sos, 3500, "");
    expect(sos, 4100, "Lifeline emergency");
    expect("[LL 1234abcd] Mira Healing on Thorne - Liorana next in 2.5s", 5000, "");
    expect("[LL 1234abcd] Mira Healing on Liora - Aldren next in 2.5s", 6000, "");
    expect("[LL SY1] A Liora 1234567890 1234abcd Accepted", 7000, "");
    expect("Mira Healing on Thorne - Liora next", 8000, "");
    const std::string clean = "Mira tells the group, 'Healing Thorne - Liora next in 2.5s'";
    const std::string emergency = "Brom tells the raid, 'Extra heals needed on Thorne'";
    expect(clean, 9000, "Lifeline heal");
    expect(clean, 9250, "");
    expect(clean, 9500, "Lifeline heal");
    expect("Brom tells you, 'Skipping Vera - Liora next in 4.167s'", 10000, "Lifeline skip");
    expect("Mira tells HealTeam:2, 'Handoff for Thorne - LIORA next'", 10500, "Lifeline relay");
    expect("Brom tells the raid, 'Skipping Vera - Liora next'", 11000, "Lifeline relay skip");
    expect(emergency, 11500, "Lifeline SOS");
    expect(emergency, 12000, "");
    expect("Mira tells you, 'Healing Thorne - Liorana next in 2.5s'", 13000, "");
    expect("Mira tells the group, 'Healing Liora - Aldren next in 2.5s'", 13500, "");
    expect("Mira tells you, 'Healing Thorne - Liora next in a moment'", 14000, "");
    expect("Mira tells you, 'Healing Thorne - Liora next in 2.5s or later'", 14500, "");
    expect("Mira tells you, 'Pulling Thorne - Liora next in 2.5s'", 15000, "");
    expect("Mira tells you, 'Skipping Vera - Liora next week'", 15500, "");
    expect("Mira tells you, 'I saw Extra heals needed on Thorne'", 16000, "");
    expect("You tell the group, 'Extra heals needed on Thorne'", 16500, "");
    expect("Healing Thorne - Liora next in 2.5s", 17000, "");
    player.character = "Mira";
    expect(handoff, 17500, "");
    expect(clean, 18000, "");
    engine.config["enabled"] = false;
    expect(sos, 18500, "");
    expect(emergency, 19000, "");
    std::cout << "Sentinel kit import, clean and tagged calls, character matching, cooldown and master pause passed.\n";
    return 0;
} catch (const std::exception& error) {
    std::cerr << error.what() << '\n';
    return 1;
}
