-- =============================================================================
-- daily_quests.lua — Định nghĩa và kiểm tra nhiệm vụ hàng ngày / hàng tuần
-- GameCardApp | scripts-lua/quests/daily_quests.lua
-- =============================================================================

-- =============================================================================
-- Danh sách nhiệm vụ
-- type:
--   "complete_session" → user_stats.sessions_today / sessions_week
--   "streak"           → user_stats.best_streak_today
--   "accuracy"         → user_stats.avg_accuracy_today (0–100)
--   "total_correct"    → user_stats.total_correct_today
--   "play_time"        → user_stats.play_time_today_secs
--   "win_streak"       → user_stats.win_streak_today (bài đạt ≥80%)
-- =============================================================================
QUESTS = {
    -- ── Daily ────────────────────────────────────────────────────────────────
    {
        id          = "q_daily_1",
        title       = "Làm 1 bài quiz",
        description = "Hoàn thành bất kỳ 1 bài quiz trong ngày",
        type        = "complete_session",
        target      = 1,
        reward      = 20,
        is_daily    = true,
    },
    {
        id          = "q_daily_2",
        title       = "Streak 5 câu đúng",
        description = "Trả lời đúng 5 câu liên tiếp trong cùng một bài",
        type        = "streak",
        target      = 5,
        reward      = 30,
        is_daily    = true,
    },
    {
        id          = "q_daily_3",
        title       = "Đạt 80% chính xác",
        description = "Hoàn thành 1 bài với ≥80% câu trả lời đúng",
        type        = "accuracy",
        target      = 80,
        reward      = 50,
        is_daily    = true,
    },
    {
        id          = "q_daily_4",
        title       = "Trả lời đúng 20 câu",
        description = "Tích lũy 20 câu trả lời đúng trong ngày",
        type        = "total_correct",
        target      = 20,
        reward      = 40,
        is_daily    = true,
    },
    {
        id          = "q_daily_5",
        title       = "Chơi 10 phút",
        description = "Dành ít nhất 10 phút chơi quiz trong ngày",
        type        = "play_time",
        target      = 600,   -- giây
        reward      = 25,
        is_daily    = true,
    },
    {
        id          = "q_daily_6",
        title       = "Thắng 2 bài liên tiếp",
        description = "Hoàn thành 2 bài đều đạt ≥80% trong ngày",
        type        = "win_streak",
        target      = 2,
        reward      = 60,
        is_daily    = true,
    },
    -- ── Weekly ───────────────────────────────────────────────────────────────
    {
        id          = "q_weekly_1",
        title       = "Hoàn thành 10 bài",
        description = "Hoàn thành 10 bài quiz trong tuần",
        type        = "complete_session",
        target      = 10,
        reward      = 200,
        is_daily    = false,
    },
    {
        id          = "q_weekly_2",
        title       = "Streak huyền thoại",
        description = "Đạt streak 10 câu đúng liên tiếp trong tuần",
        type        = "streak",
        target      = 10,
        reward      = 150,
        is_daily    = false,
    },
    {
        id          = "q_weekly_3",
        title       = "Chuyên gia tuần",
        description = "Duy trì ≥75% chính xác trung bình trong tuần",
        type        = "accuracy",
        target      = 75,
        reward      = 180,
        is_daily    = false,
    },
    {
        id          = "q_weekly_4",
        title       = "Trả lời đúng 150 câu",
        description = "Tích lũy 150 câu trả lời đúng trong tuần",
        type        = "total_correct",
        target      = 150,
        reward      = 220,
        is_daily    = false,
    },
    {
        id          = "q_weekly_5",
        title       = "Chơi 1 giờ trong tuần",
        description = "Tích lũy ít nhất 60 phút chơi quiz trong tuần",
        type        = "play_time",
        target      = 3600,  -- giây
        reward      = 160,
        is_daily    = false,
    },
}

-- =============================================================================
-- Hàm nội bộ: lấy giá trị thống kê phù hợp theo type nhiệm vụ
-- =============================================================================
local function get_stat_value(quest, user_stats)
    local t = quest.type

    if t == "complete_session" then
        if quest.is_daily then
            return tonumber(user_stats.sessions_today) or 0
        else
            return tonumber(user_stats.sessions_week) or 0
        end

    elseif t == "streak" then
        return tonumber(user_stats.best_streak_today) or 0

    elseif t == "accuracy" then
        -- avg_accuracy_today là 0.0–1.0, nhân 100 để so target (0–100)
        local acc = tonumber(user_stats.avg_accuracy_today) or 0
        if acc <= 1.0 then acc = acc * 100 end
        return acc

    elseif t == "total_correct" then
        return tonumber(user_stats.total_correct_today) or 0

    elseif t == "play_time" then
        return tonumber(user_stats.play_time_today_secs) or 0

    elseif t == "win_streak" then
        return tonumber(user_stats.win_streak_today) or 0

    end

    return 0
end

-- =============================================================================
-- check_quest_progress(user_stats)
--   → [{quest_id, old_progress, new_progress, completed}]
--
-- user_stats = {
--   sessions_today, sessions_week,
--   best_streak_today, avg_accuracy_today,
--   total_correct_today, play_time_today_secs,
--   win_streak_today,
--   prev_progress   -- table {[quest_id] = số progress cũ} (tùy chọn)
-- }
--
-- Nim gọi sau mỗi session kết thúc.
-- =============================================================================
function check_quest_progress(user_stats)
    local prev = user_stats.prev_progress or {}
    local results = {}

    for _, quest in ipairs(QUESTS) do
        local new_val = get_stat_value(quest, user_stats)
        local old_val = tonumber(prev[quest.id]) or 0

        -- Progress không giảm (dùng max)
        new_val = math.max(old_val, new_val)

        local completed = (new_val >= quest.target)

        if new_val ~= old_val or completed then
            table.insert(results, {
                quest_id     = quest.id,
                old_progress = old_val,
                new_progress = new_val,
                completed    = completed,
                reward       = completed and quest.reward or 0,
            })

            gc.log(string.format(
                "[quest] %s | %s → %d/%d%s",
                quest.id,
                quest.title,
                new_val,
                quest.target,
                completed and " ✅ HOÀN THÀNH" or ""))
        end
    end

    return results
end

-- =============================================================================
-- get_quest_list() → QUESTS
-- Tiện ích để Nim lấy toàn bộ danh sách quest.
-- =============================================================================
function get_quest_list()
    return QUESTS
end

gc.log("✅ daily_quests.lua loaded — " .. tostring(#QUESTS) .. " quests")
