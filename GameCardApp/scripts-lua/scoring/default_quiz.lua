-- =============================================================================
-- default_quiz.lua — Tính điểm chế độ Quiz thông thường
-- GameCardApp | scripts-lua/scoring/default_quiz.lua
-- =============================================================================
-- API được inject bởi Nim qua namespace gc.*:
--   gc.log(msg)
--   gc.getConfig(key) → value
--   gc.playerCount() → int
--   gc.roundNumber() → int
--   gc.streakOf(player_id) → int
--   gc.timeLimit() → int (seconds)
-- =============================================================================

-- ── Hằng số nội bộ ──────────────────────────────────────────────────────────
local STREAK_THRESHOLDS = {
    { min = 10, bonus = 20 },
    { min = 5,  bonus = 10 },
    { min = 3,  bonus = 5  },
}

local RANK = {
    { min_pct = 90, label = "⭐ Xuất sắc" },
    { min_pct = 70, label = "✅ Tốt"      },
    { min_pct = 50, label = "📈 Khá"      },
    { min_pct =  0, label = "💪 Cố lên"  },
}

-- ── Hàm nội bộ: tính speed bonus ────────────────────────────────────────────
local function calc_speed_bonus(points_base, time_taken_ms, time_limit_secs)
    if time_taken_ms == nil or time_taken_ms <= 0 then return 0 end
    local limit_ms  = time_limit_secs * 1000
    local ratio     = time_taken_ms / limit_ms   -- 0..1

    local pct = 0
    if ratio <= 0.25 then
        pct = 50
    elseif ratio <= 0.50 then
        pct = 25
    elseif ratio <= 0.75 then
        pct = 10
    end

    return math.floor(points_base * pct / 100)
end

-- ── Hàm nội bộ: tính streak bonus ───────────────────────────────────────────
local function calc_streak_bonus(player_id)
    local streak = gc.streakOf(player_id)
    for _, entry in ipairs(STREAK_THRESHOLDS) do
        if streak >= entry.min then
            return entry.bonus, streak
        end
    end
    return 0, streak
end

-- ── Hàm nội bộ: lấy rank label ──────────────────────────────────────────────
local function get_rank_label(correct, total)
    if total == 0 then return "💪 Cố lên" end
    local pct = (correct / total) * 100
    for _, entry in ipairs(RANK) do
        if pct >= entry.min_pct then
            return entry.label, pct
        end
    end
    return "💪 Cố lên", 0
end

-- =============================================================================
-- calc_score(player_id, is_correct, time_taken_ms, difficulty, points_base)
--   → {score, coins, streak_bonus, speed_bonus}
--
-- Nim gọi hàm này sau MỖI câu trả lời.
-- difficulty: 1–5 (không dùng trực tiếp để nhân điểm, points_base đã encode)
-- =============================================================================
function calc_score(player_id, is_correct, time_taken_ms, difficulty, points_base)
    if not is_correct then
        gc.log(string.format("[quiz] Player %s sai → 0 điểm", tostring(player_id)))
        return { score = 0, coins = 0, streak_bonus = 0, speed_bonus = 0 }
    end

    local time_limit   = gc.timeLimit()          -- giây
    local base         = points_base or 10

    -- Speed bonus
    local spd = calc_speed_bonus(base, time_taken_ms, time_limit)

    -- Streak bonus
    local str_bonus, cur_streak = calc_streak_bonus(player_id)

    local total = base + spd + str_bonus
    local coins = math.max(1, math.floor(total / 10))

    gc.log(string.format(
        "[quiz] Player %s đúng | base=%d spd=+%d streak(x%d)=+%d → tổng=%d coins=%d",
        tostring(player_id), base, spd, cur_streak, str_bonus, total, coins))

    return {
        score        = total,
        coins        = coins,
        streak_bonus = str_bonus,
        speed_bonus  = spd,
    }
end

-- =============================================================================
-- on_session_end(player_id, total_correct, total_questions, total_score)
--   → {final_score, coins_total, rank_label}
--
-- Nim gọi khi kết thúc toàn bộ bài quiz.
-- =============================================================================
function on_session_end(player_id, total_correct, total_questions, total_score)
    local final = total_score
    local rank_label, pct = get_rank_label(total_correct, total_questions)
    pct = pct or 0

    -- Perfect bonus: 100% đúng → ×1.5
    if total_questions > 0 and total_correct == total_questions then
        final = math.floor(final * 1.5)
        gc.log(string.format("[quiz] 🏆 Perfect bonus! %d → %d (×1.5)", total_score, final))
    end

    local coins_total = math.max(0, math.floor(final / 10))

    gc.log(string.format(
        "[quiz] Kết thúc | Player %s | %d/%d (%.1f%%) | điểm=%d | %s | coins=%d",
        tostring(player_id), total_correct, total_questions, pct,
        final, rank_label, coins_total))

    return {
        final_score  = final,
        coins_total  = coins_total,
        rank_label   = rank_label,
    }
end

-- =============================================================================
-- can_earn_bonus(player_id) → bool
--
-- Nim gọi để kiểm tra player có đủ điều kiện nhận bonus không.
-- Điều kiện: đã trả lời đúng liên tiếp ít nhất 3 câu.
-- =============================================================================
function can_earn_bonus(player_id)
    local streak = gc.streakOf(player_id)
    local ok = streak >= 3
    gc.log(string.format("[quiz] can_earn_bonus player=%s streak=%d → %s",
        tostring(player_id), streak, tostring(ok)))
    return ok
end

gc.log("✅ default_quiz.lua loaded")
