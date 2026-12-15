-- =============================================================================
-- strict_exam.lua — Tính điểm chế độ Kiểm tra nghiêm túc
-- GameCardApp | scripts-lua/scoring/strict_exam.lua
-- =============================================================================
-- Quy tắc:
--   • Không có speed bonus, không có streak bonus
--   • Sai: trừ points_base × 0.25 (làm tròn xuống)
--   • Không hiện đáp án sau khi trả lời (flag show_answer = false)
--   • Coins = 0 trong lúc làm bài; chỉ cộng khi kết thúc nếu đạt pass_threshold
--   • pass_threshold mặc định 60% (có thể override qua gc.getConfig)
-- =============================================================================

-- ── Cấu hình ────────────────────────────────────────────────────────────────
local function get_pass_threshold()
    local v = gc.getConfig("pass_threshold")
    if v ~= nil then return tonumber(v) end
    return 60   -- mặc định 60%
end

-- Thang điểm chữ
local GRADE_SCALE = {
    { min_pct = 90, grade = "A" },
    { min_pct = 80, grade = "B" },
    { min_pct = 65, grade = "C" },
    { min_pct = 50, grade = "D" },
    { min_pct =  0, grade = "F" },
}

-- =============================================================================
-- calc_score(player_id, is_correct, time_taken_ms, difficulty, points_base)
--   → {score, coins, streak_bonus, speed_bonus, show_answer, penalty}
-- =============================================================================
function calc_score(player_id, is_correct, time_taken_ms, difficulty, points_base)
    local base    = points_base or 10
    local score   = 0
    local penalty = 0

    if is_correct then
        score = base
        gc.log(string.format("[exam] Player %s đúng → +%d", tostring(player_id), score))
    else
        penalty = math.floor(base * 0.25)
        score   = -penalty
        gc.log(string.format("[exam] Player %s sai → -%d (phạt 25%%)", tostring(player_id), penalty))
    end

    return {
        score        = score,
        coins        = 0,          -- không cộng coins trong lúc thi
        streak_bonus = 0,          -- không có streak bonus
        speed_bonus  = 0,          -- không có speed bonus
        show_answer  = false,      -- không lộ đáp án
        penalty      = penalty,
    }
end

-- =============================================================================
-- on_session_end(player_id, total_correct, total_questions, total_score)
--   → {final_score, coins_total, rank_label, grade, passed}
-- =============================================================================
function on_session_end(player_id, total_correct, total_questions, total_score)
    local pass_threshold = get_pass_threshold()
    local accuracy_pct   = 0
    if total_questions > 0 then
        accuracy_pct = (total_correct / total_questions) * 100
    end

    local passed      = is_passing(total_score, total_questions * (gc.getConfig("points_per_q") or 10))
    local grade       = get_grade(accuracy_pct)
    local coins_total = 0

    if passed then
        -- Chỉ nhận coins khi đậu
        coins_total = math.floor(total_score / 10)
        gc.log(string.format("[exam] ✅ Đậu! Grade=%s Accuracy=%.1f%%", grade, accuracy_pct))
    else
        gc.log(string.format("[exam] ❌ Rớt. Grade=%s Accuracy=%.1f%%", grade, accuracy_pct))
    end

    gc.log(string.format(
        "[exam] Kết thúc | Player %s | %d/%d | điểm=%d | passed=%s | coins=%d",
        tostring(player_id), total_correct, total_questions,
        total_score, tostring(passed), coins_total))

    return {
        final_score  = total_score,
        coins_total  = coins_total,
        rank_label   = grade,
        grade        = grade,
        passed       = passed,
    }
end

-- =============================================================================
-- is_passing(score, max_score) → bool
--
-- Trả true nếu score / max_score >= pass_threshold%.
-- =============================================================================
function is_passing(score, max_score)
    if max_score == nil or max_score <= 0 then return false end
    local pct = (score / max_score) * 100
    return pct >= get_pass_threshold()
end

-- =============================================================================
-- get_grade(accuracy) → string  ("A" / "B" / "C" / "D" / "F")
--
-- accuracy là phần trăm 0–100.
-- =============================================================================
function get_grade(accuracy)
    for _, entry in ipairs(GRADE_SCALE) do
        if accuracy >= entry.min_pct then
            return entry.grade
        end
    end
    return "F"
end

-- =============================================================================
-- can_earn_bonus(player_id) → bool
-- Chế độ kiểm tra nghiêm túc không có bonus.
-- =============================================================================
function can_earn_bonus(player_id)
    return false
end

gc.log("✅ strict_exam.lua loaded")
