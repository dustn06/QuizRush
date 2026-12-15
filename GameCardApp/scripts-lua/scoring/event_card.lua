-- =============================================================================
-- event_card.lua — Xử lý thẻ sự kiện đặc biệt
-- GameCardApp | scripts-lua/scoring/event_card.lua
-- =============================================================================
-- Các loại thẻ:
--   "mystery"   – Bí ẩn: nhân đôi điểm đội hiện tại
--   "bomb"      – Bom: sai −20, đúng +50
--   "swap"      – Đổi điểm: hoán đổi điểm hai đội top
--   "challenge" – Thách thức: đội A chọn đội B; cả hai đúng +15; sai +0
--   "heal"      – Hồi phục: đội thấp điểm nhất +30
-- =============================================================================

-- ── Hằng số ──────────────────────────────────────────────────────────────────
local CARD_CONFIG = {
    mystery    = { multiplier = 2                    },
    bomb       = { bonus_correct = 50, penalty = -20 },
    swap       = {                                   },
    challenge  = { both_correct_bonus = 15           },
    heal       = { heal_amount = 30                  },
}

-- ── Hàm nội bộ ───────────────────────────────────────────────────────────────

-- Tìm chỉ số đội có điểm cao nhất (top-1 và top-2)
local function top_two_teams(team_scores)
    local first_idx, second_idx = 1, nil
    for i = 2, #team_scores do
        if team_scores[i] > team_scores[first_idx] then
            second_idx = first_idx
            first_idx  = i
        elseif second_idx == nil or team_scores[i] > team_scores[second_idx] then
            second_idx = i
        end
    end
    return first_idx, second_idx
end

-- Tìm chỉ số đội thấp điểm nhất
local function lowest_team(team_scores)
    local min_idx = 1
    for i = 2, #team_scores do
        if team_scores[i] < team_scores[min_idx] then
            min_idx = i
        end
    end
    return min_idx
end

-- Tạo bản sao table (shallow)
local function copy_scores(src)
    local t = {}
    for i, v in ipairs(src) do t[i] = v end
    return t
end

-- =============================================================================
-- process_event_card(card_type, team_scores, extra)
--   → {updated_scores, message, animation_id}
--
-- card_type   : string — một trong các loại trên
-- team_scores : array[int] — điểm hiện tại mỗi đội (1-indexed)
-- extra       : table tùy chọn, dùng cho "mystery" và "bomb":
--               extra.active_team   = chỉ số đội đang chơi (1-indexed)
--               extra.bomb_correct  = bool (đúng hay sai, dùng cho bomb)
--               extra.challenge_a   = chỉ số đội ra thách thức
--               extra.challenge_b   = chỉ số đội bị thách thức
--               extra.challenge_a_correct = bool
--               extra.challenge_b_correct = bool
-- =============================================================================
function process_event_card(card_type, team_scores, extra)
    extra = extra or {}
    local scores  = copy_scores(team_scores)
    local msg     = ""
    local anim_id = ""

    -- ── Thẻ Bí ẩn (mystery) ──────────────────────────────────────────────────
    if card_type == "mystery" then
        local team = extra.active_team or 1
        local old  = scores[team] or 0
        scores[team] = old * CARD_CONFIG.mystery.multiplier
        msg     = string.format("🌀 Bí ẩn! Đội %d: %d → %d (×2)", team, old, scores[team])
        anim_id = "mystery"
        gc.log(msg)

    -- ── Thẻ Bom (bomb) ───────────────────────────────────────────────────────
    elseif card_type == "bomb" then
        local team    = extra.active_team or 1
        local correct = extra.bomb_correct
        local delta   = correct and CARD_CONFIG.bomb.bonus_correct
                                 or  CARD_CONFIG.bomb.penalty
        scores[team] = math.max(0, (scores[team] or 0) + delta)
        if correct then
            msg = string.format("💣 Bom! Đội %d trả lời đúng! +%d", team, CARD_CONFIG.bomb.bonus_correct)
        else
            msg = string.format("💣 Bom! Đội %d trả lời sai! %d", team, CARD_CONFIG.bomb.penalty)
        end
        anim_id = "boom"
        gc.log(msg)

    -- ── Thẻ Đổi điểm (swap) ──────────────────────────────────────────────────
    elseif card_type == "swap" then
        local a, b = top_two_teams(scores)
        if b ~= nil then
            local tmp    = scores[a]
            scores[a]    = scores[b]
            scores[b]    = tmp
            msg     = string.format("🔄 Đổi điểm! Đội %d ↔ Đội %d", a, b)
            anim_id = "swap"
        else
            msg     = "🔄 Đổi điểm: chỉ có 1 đội, không hoán đổi được"
            anim_id = "swap"
        end
        gc.log(msg)

    -- ── Thẻ Thách thức (challenge) ───────────────────────────────────────────
    elseif card_type == "challenge" then
        local a      = extra.challenge_a or 1
        local b      = extra.challenge_b or 2
        local a_ok   = extra.challenge_a_correct
        local b_ok   = extra.challenge_b_correct
        local bonus  = CARD_CONFIG.challenge.both_correct_bonus

        if a_ok and b_ok then
            scores[a] = (scores[a] or 0) + bonus
            scores[b] = (scores[b] or 0) + bonus
            msg = string.format("🤝 Thách thức! Cả hai đội %d & %d đúng! Mỗi đội +%d", a, b, bonus)
        elseif a_ok and not b_ok then
            msg = string.format("🤝 Thách thức! Đội %d đúng, đội %d sai → không thưởng", a, b)
        elseif not a_ok and b_ok then
            msg = string.format("🤝 Thách thức! Đội %d sai, đội %d đúng → không thưởng", a, b)
        else
            msg = string.format("🤝 Thách thức! Cả hai đội %d & %d đều sai → không điểm", a, b)
        end
        anim_id = "challenge"
        gc.log(msg)

    -- ── Thẻ Hồi phục (heal) ──────────────────────────────────────────────────
    elseif card_type == "heal" then
        local low = lowest_team(scores)
        local old = scores[low] or 0
        scores[low] = old + CARD_CONFIG.heal.heal_amount
        msg     = string.format("💚 Hồi phục! Đội %d (thấp nhất): %d → %d (+%d)",
                      low, old, scores[low], CARD_CONFIG.heal.heal_amount)
        anim_id = "heal"
        gc.log(msg)

    else
        msg     = string.format("⚠️ Thẻ sự kiện không nhận ra: %s", tostring(card_type))
        anim_id = "mystery"
        gc.log(msg)
    end

    return {
        updated_scores = scores,
        message        = msg,
        animation_id   = anim_id,
    }
end

gc.log("✅ event_card.lua loaded")
