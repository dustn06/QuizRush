-- =============================================================================
-- shop_rules.lua — Quy tắc cửa hàng GameCardApp
-- GameCardApp | scripts-lua/quests/shop_rules.lua
-- =============================================================================

-- ── Định nghĩa sự kiện giảm giá ─────────────────────────────────────────────
-- weekday: 1=Mon … 7=Sun; day_of_month dùng cho sự kiện đặc biệt
SHOP_EVENTS = {
    {
        id          = "evt_weekend_sale",
        name        = "Khuyến mãi cuối tuần",
        discount_pct = 15,
        applies_to  = "all",          -- áp dụng toàn bộ shop
        weekdays    = {6, 7},         -- Thứ 7, CN
    },
    {
        id          = "evt_theme_sale",
        name        = "Tuần lễ Giao diện",
        discount_pct = 25,
        applies_to  = "theme",        -- chỉ item type=theme
        weekdays    = {1, 2, 3, 4, 5},
    },
    {
        id          = "evt_new_user",
        name        = "Ưu đãi người mới",
        discount_pct = 30,
        applies_to  = "all",
        required_level = nil,
        max_uses    = 1,              -- dùng 1 lần
        event_flag  = "is_new_user",
    },
    {
        id          = "evt_badge_day",
        name        = "Ngày Huy hiệu",
        discount_pct = 20,
        applies_to  = "badge",
        day_of_month = 15,            -- ngày 15 hàng tháng
    },
}

-- ── Định nghĩa bundle (mua nhóm rẻ hơn) ─────────────────────────────────────
SHOP_BUNDLES = {
    {
        id           = "bundle_starter",
        name         = "Gói Khởi đầu",
        item_ids     = {"theme_midnight", "avatar_fox", "badge_newcomer"},
        bundle_price = 180,          -- thay vì tổng 230
        description  = "Gói khởi đầu cho người mới: theme + avatar + badge",
    },
    {
        id           = "bundle_pro",
        name         = "Gói Pro",
        item_ids     = {"theme_neon", "theme_sakura", "sound_arcade", "badge_scholar"},
        bundle_price = 350,          -- thay vì tổng 460
        description  = "Combo Pro: 2 theme, âm thanh arcade và badge học giả",
    },
    {
        id           = "bundle_sound_pack",
        name         = "Gói Âm thanh",
        item_ids     = {"sound_arcade", "sound_chill", "sound_classic"},
        bundle_price = 150,          -- thay vì tổng 210
        description  = "Toàn bộ gói âm thanh với giá ưu đãi",
    },
}

-- ── Yêu cầu level tối thiểu theo item type ───────────────────────────────────
local ITEM_LEVEL_REQ = {
    theme   = 1,
    sound   = 1,
    badge   = 2,
    avatar  = 3,
}

-- =============================================================================
-- can_purchase(user_level, user_coins, item_id) → {ok, reason}
--
-- Nim truyền vào:
--   user_level  : int
--   user_coins  : int
--   item_id     : string — phải match với ITEM_CATALOG được inject bởi Nim,
--                 hoặc extra table có thể truyền qua tham số thứ 4.
-- Nếu Nim truyền thêm item_meta table: can_purchase(lvl, coins, id, item_meta)
-- =============================================================================
function can_purchase(user_level, user_coins, item_id, item_meta)
    -- Nim có thể inject bảng item (price, type, min_level)
    -- Nếu không có, dùng giá trị fallback an toàn
    item_meta = item_meta or {}
    local price     = tonumber(item_meta.price) or 0
    local itype     = item_meta.item_type or "unknown"
    local min_level = tonumber(item_meta.min_level)
                   or (ITEM_LEVEL_REQ[itype] or 1)

    -- Kiểm tra level
    if user_level < min_level then
        local reason = string.format(
            "Cần level %d để mua item '%s' (bạn đang ở level %d)",
            min_level, item_id, user_level)
        gc.log("[shop] ❌ " .. reason)
        return { ok = false, reason = reason }
    end

    -- Kiểm tra coins
    if user_coins < price then
        local reason = string.format(
            "Không đủ coins: cần %d, bạn có %d",
            price, user_coins)
        gc.log("[shop] ❌ " .. reason)
        return { ok = false, reason = reason }
    end

    gc.log(string.format("[shop] ✅ Có thể mua '%s' (giá=%d, coins=%d)",
        item_id, price, user_coins))
    return { ok = true, reason = "" }
end

-- =============================================================================
-- apply_discount(item_id, base_price, event_id) → discounted_price
--
-- Áp dụng sự kiện giảm giá. event_id = nil → Nim tự phát hiện sự kiện active.
-- Nếu nhiều sự kiện áp dụng được, lấy giảm giá cao nhất.
-- Nim có thể truyền thêm item_type làm tham số thứ 4.
-- =============================================================================
function apply_discount(item_id, base_price, event_id, item_type)
    item_type = item_type or "unknown"
    local best_pct = 0
    local best_evt = nil

    for _, evt in ipairs(SHOP_EVENTS) do
        -- Lọc theo event_id nếu được chỉ định
        if event_id ~= nil and evt.id ~= event_id then
            goto continue
        end

        -- Lọc theo loại item
        if evt.applies_to ~= "all" and evt.applies_to ~= item_type then
            goto continue
        end

        if evt.discount_pct > best_pct then
            best_pct = evt.discount_pct
            best_evt = evt
        end

        ::continue::
    end

    if best_evt == nil or best_pct == 0 then
        return base_price
    end

    local discounted = math.floor(base_price * (1 - best_pct / 100))
    gc.log(string.format("[shop] Giảm giá %d%% (%s): %d → %d",
        best_pct, best_evt.name, base_price, discounted))
    return discounted
end

-- =============================================================================
-- on_equip(user_id, item_type, item_id) → {ok, side_effects}
--
-- Được gọi khi người dùng trang bị/kích hoạt một item đã mua.
-- side_effects: table mô tả những thay đổi UI/state cần áp dụng.
-- =============================================================================
function on_equip(user_id, item_type, item_id)
    local side_effects = {}

    if item_type == "theme" then
        table.insert(side_effects, { action = "set_theme", value = item_id })
        gc.log(string.format("[shop] User %s trang bị theme '%s'", tostring(user_id), item_id))

    elseif item_type == "sound" then
        table.insert(side_effects, { action = "set_sound_pack", value = item_id })
        gc.log(string.format("[shop] User %s trang bị sound pack '%s'", tostring(user_id), item_id))

    elseif item_type == "avatar" then
        table.insert(side_effects, { action = "set_avatar", value = item_id })
        gc.log(string.format("[shop] User %s trang bị avatar '%s'", tostring(user_id), item_id))

    elseif item_type == "badge" then
        -- Badge không "trang bị" theo nghĩa thông thường; thêm vào showcase
        table.insert(side_effects, { action = "add_badge_showcase", value = item_id })
        gc.log(string.format("[shop] User %s trưng bày badge '%s'", tostring(user_id), item_id))

    else
        gc.log(string.format("[shop] ⚠️ item_type '%s' không nhận ra", tostring(item_type)))
        return { ok = false, side_effects = {} }
    end

    return { ok = true, side_effects = side_effects }
end

-- =============================================================================
-- get_bundle_price(bundle_id, user_coins) → {price, can_afford, item_ids}
-- Tiện ích lấy giá bundle.
-- =============================================================================
function get_bundle_price(bundle_id, user_coins)
    for _, b in ipairs(SHOP_BUNDLES) do
        if b.id == bundle_id then
            return {
                price      = b.bundle_price,
                can_afford = (user_coins or 0) >= b.bundle_price,
                item_ids   = b.item_ids,
            }
        end
    end
    return { price = 0, can_afford = false, item_ids = {} }
end

gc.log("✅ shop_rules.lua loaded")
