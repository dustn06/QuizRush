-- =============================================================================
-- default.lua — Luật chơi mặc định cho GameCardApp
-- Người dùng chỉnh file này để thay đổi luật mà không cần build lại
-- =============================================================================

-- ── Hằng số cấu hình ──────────────────────────────────────────────────────
local CONFIG = {
    base_score        = 10,     -- điểm cơ bản mỗi câu trả lời đúng
    bonus_hard        = 15,     -- bonus cho câu độ khó 4-5
    bonus_streak      = 5,      -- bonus trả lời đúng liên tiếp 3 lần
    penalty_wrong     = 0,      -- phạt trả lời sai (0 = không phạt)
    time_bonus_max    = 10,     -- điểm bonus tối đa nếu trả lời nhanh
    round_multiplier  = 1.0,    -- nhân hệ số theo vòng (tăng dần)
}

-- ── Trạng thái nội bộ ─────────────────────────────────────────────────────
local state = {
    streaks = {},   -- {[teamIdx] = số lần đúng liên tiếp}
}

-- ── Hàm chính: tính điểm khi trả lời đúng ────────────────────────────────
-- Được Nim gọi: lua_engine.callFunction("on_correct_answer", {teamIdx, timeTaken})
function on_correct_answer(team_idx, time_taken_secs)
    local diff    = gc.cardDifficulty()
    local round   = gc.roundNumber()
    local score   = CONFIG.base_score

    -- Điểm theo độ khó
    if diff >= 4 then
        score = score + CONFIG.bonus_hard
        gc.log(string.format("Độ khó cao! +%d bonus", CONFIG.bonus_hard))
    end

    -- Streak bonus
    local idx = math.floor(team_idx)
    state.streaks[idx] = (state.streaks[idx] or 0) + 1
    if state.streaks[idx] >= 3 then
        score = score + CONFIG.bonus_streak
        gc.log(string.format("Streak x%d! +%d", state.streaks[idx], CONFIG.bonus_streak))
    end

    -- Time bonus (nếu trả lời trong 10s → full bonus)
    if time_taken_secs ~= nil and time_taken_secs > 0 then
        local time_bonus = math.floor(CONFIG.time_bonus_max *
                           math.max(0, (10 - time_taken_secs) / 10))
        score = score + time_bonus
        if time_bonus > 0 then
            gc.log(string.format("Nhanh! +%d time bonus", time_bonus))
        end
    end

    -- Hệ số vòng: vòng 1=1.0x, vòng 2=1.2x, vòng 3=1.5x, ...
    local mult = 1.0 + math.max(0, round - 1) * 0.2
    score = math.floor(score * mult)

    gc.addScore(team_idx, score)
    gc.log(string.format("Đội %d +%d điểm (vòng %d, hệ số %.1fx)",
           team_idx + 1, score, round, mult))
    return score
end

-- ── Hàm: trả lời sai ──────────────────────────────────────────────────────
function on_wrong_answer(team_idx)
    -- reset streak
    local idx = math.floor(team_idx)
    state.streaks[idx] = 0

    if CONFIG.penalty_wrong > 0 then
        gc.addScore(team_idx, -CONFIG.penalty_wrong)
        gc.log(string.format("Đội %d sai, -%d điểm", team_idx + 1, CONFIG.penalty_wrong))
    end
    return 0
end

-- ── Hàm: sự kiện thẻ đặc biệt ────────────────────────────────────────────
-- Được gọi sau khi rút thẻ; trả về string tên hiệu ứng (hoặc "" nếu không có)
function on_card_drawn()
    local cat  = gc.cardCategory()
    local diff = gc.cardDifficulty()

    -- Thẻ "Bí ẩn": ẩn category khỏi UI
    if cat == "Bí ẩn" then
        return "mystery"
    end

    -- Thẻ "Siêu khó": nhân đôi điểm
    if diff == 5 then
        return "double_points"
    end

    -- Thẻ "Đội chọn": đội hiện tại chọn đội nào trả lời
    if cat == "Chọn đội" then
        return "team_choice"
    end

    return ""
end

-- ── Hàm: điều kiện mở khóa câu hỏi ──────────────────────────────────────
-- Trả false nếu chưa đủ điều kiện rút thẻ trong category "Boss"
function can_draw_boss_card()
    local round = gc.roundNumber()
    -- Chỉ cho rút Boss card từ vòng 3 trở đi
    if round < 3 then
        gc.log("Boss card chưa mở khóa (cần vòng 3+)")
        return false
    end
    return true
end

-- ── Mini-game: Đấu nhanh ─────────────────────────────────────────────────
-- Hai đội đua trả lời, đội nào bấm trước + đúng được điểm
function minigame_buzzer(winner_team_idx)
    local bonus = 20
    gc.addScore(winner_team_idx, bonus)
    gc.log(string.format("🔔 Buzzer! Đội %d +%d", winner_team_idx + 1, bonus))
    return bonus
end

-- ── Hàm tiện ích: reset streak tất cả đội ────────────────────────────────
function reset_all_streaks()
    state.streaks = {}
    gc.log("Streaks đã reset")
end

gc.log("✅ default.lua loaded — luật chơi mặc định sẵn sàng")
