-- =============================================================================
-- init.lua — Bootstrap: nạp toàn bộ Lua scripts cho GameCardApp
-- GameCardApp | scripts-lua/init.lua
-- =============================================================================
-- Thứ tự nạp:
--   1. gc namespace (inject từ Nim hoặc fallback stub)
--   2. scoring/default_quiz
--   3. scoring/strict_exam
--   4. scoring/event_card
--   5. quests/daily_quests
--   6. quests/shop_rules
-- =============================================================================

-- ── 1. Namespace gc (Nim inject; stub dùng khi test độc lập) ────────────────
if gc == nil then
    gc = {}
end

-- gc.log — in ra stdout (stub)
if gc.log == nil then
    gc.log = function(msg)
        print("[gc.log] " .. tostring(msg))
    end
end

-- gc.getConfig — đọc cấu hình từ Nim; stub trả về nil
if gc.getConfig == nil then
    local _stub_config = {
        pass_threshold  = 60,
        points_per_q    = 10,
        time_limit      = 20,
    }
    gc.getConfig = function(key)
        return _stub_config[key]
    end
    gc.log("[init] gc.getConfig: dùng stub")
end

-- gc.playerCount — số người chơi
if gc.playerCount == nil then
    gc.playerCount = function() return 1 end
    gc.log("[init] gc.playerCount: dùng stub → 1")
end

-- gc.roundNumber — vòng hiện tại
if gc.roundNumber == nil then
    gc.roundNumber = function() return 1 end
    gc.log("[init] gc.roundNumber: dùng stub → 1")
end

-- gc.streakOf — số câu đúng liên tiếp của player
if gc.streakOf == nil then
    local _streaks = {}
    gc.streakOf = function(player_id)
        return _streaks[tostring(player_id)] or 0
    end
    -- Hàm nội bộ dùng khi test: đặt streak thủ công
    gc._setStreak = function(player_id, n)
        _streaks[tostring(player_id)] = n
    end
    gc.log("[init] gc.streakOf: dùng stub")
end

-- gc.timeLimit — time limit của câu hỏi hiện tại (giây)
if gc.timeLimit == nil then
    gc.timeLimit = function()
        return tonumber(gc.getConfig("time_limit")) or 20
    end
    gc.log("[init] gc.timeLimit: dùng stub → " .. tostring(gc.timeLimit()))
end

-- gc.addScore — cộng điểm cho team (stub log only)
if gc.addScore == nil then
    gc.addScore = function(team_idx, delta)
        gc.log(string.format("[gc.addScore] team=%s delta=%s", tostring(team_idx), tostring(delta)))
    end
    gc.log("[init] gc.addScore: dùng stub")
end

-- gc.cardDifficulty — độ khó thẻ hiện tại
if gc.cardDifficulty == nil then
    gc.cardDifficulty = function() return 1 end
    gc.log("[init] gc.cardDifficulty: dùng stub → 1")
end

-- gc.cardCategory — category thẻ hiện tại
if gc.cardCategory == nil then
    gc.cardCategory = function() return "Mặc định" end
    gc.log("[init] gc.cardCategory: dùng stub → Mặc định")
end

gc.log("✅ gc namespace sẵn sàng")

-- ── 2. Registry module ────────────────────────────────────────────────────────
local _registry = {}

local function safe_require(module_path)
    local ok, result = pcall(require, module_path)
    if not ok then
        gc.log(string.format("[init] ⚠️ Không nạp được '%s': %s", module_path, tostring(result)))
        return nil
    end
    gc.log(string.format("[init] ✔ Loaded: %s", module_path))
    return result
end

-- ── 3. Nạp các module theo thứ tự dependency ─────────────────────────────────

-- Scoring
_registry["default_quiz"]  = safe_require("scoring.default_quiz")
_registry["strict_exam"]   = safe_require("scoring.strict_exam")
_registry["event_card"]    = safe_require("scoring.event_card")

-- Quests & shop
_registry["daily_quests"]  = safe_require("quests.daily_quests")
_registry["shop_rules"]    = safe_require("quests.shop_rules")

-- ── 4. API công khai ──────────────────────────────────────────────────────────

-- get_script(name) → module đã load hoặc nil
function get_script(name)
    local mod = _registry[name]
    if mod == nil then
        gc.log(string.format("[init] ⚠️ Script '%s' chưa được nạp hoặc không tồn tại", tostring(name)))
    end
    return mod
end

-- list_scripts() → {name, loaded}[]
function list_scripts()
    local out = {}
    for name, mod in pairs(_registry) do
        table.insert(out, { name = name, loaded = (mod ~= nil) })
    end
    -- sort theo name để ổn định
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- ── 5. Log trạng thái ─────────────────────────────────────────────────────────
gc.log("── Script registry ──")
for _, entry in ipairs(list_scripts()) do
    gc.log(string.format("  %s : %s",
        entry.name,
        entry.loaded and "✅ loaded" or "❌ failed"))
end
gc.log("✅ init.lua hoàn tất")
