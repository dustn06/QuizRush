-- =============================================================================
-- minigame_quiz.lua — Mini-game: Vòng câu hỏi nhanh 60 giây
-- Nạp thêm script này khi muốn chạy vòng đặc biệt
-- =============================================================================

local QUIZ = {
    duration_secs = 60,
    questions_per_round = 10,
    base_score = 5,
    time_started = nil,
    q_count = 0,
}

function quiz_start()
    QUIZ.time_started = os.clock()
    QUIZ.q_count = 0
    gc.log("⏱ Quiz nhanh bắt đầu! 60 giây, 10 câu")
end

function quiz_answered(team_idx, correct)
    if QUIZ.time_started == nil then
        gc.log("Quiz chưa bắt đầu!")
        return 0
    end
    local elapsed = os.clock() - QUIZ.time_started
    if elapsed > QUIZ.duration_secs then
        gc.log("⏰ Hết giờ!")
        return 0
    end
    QUIZ.q_count = QUIZ.q_count + 1
    if correct then
        -- Điểm giảm dần theo thời gian: đầu vòng nhiều hơn
        local time_ratio = 1 - (elapsed / QUIZ.duration_secs)
        local score = math.floor(QUIZ.base_score * (1 + time_ratio))
        gc.addScore(team_idx, score)
        gc.log(string.format("Đội %d đúng: +%d (câu %d/%d)",
               team_idx+1, score, QUIZ.q_count, QUIZ.questions_per_round))
        return score
    else
        gc.log(string.format("Đội %d sai câu %d", team_idx+1, QUIZ.q_count))
        return 0
    end
end

function quiz_end()
    QUIZ.time_started = nil
    gc.log(string.format("🏁 Quiz kết thúc! %d câu hoàn thành", QUIZ.q_count))
end

gc.log("✅ minigame_quiz.lua loaded")
