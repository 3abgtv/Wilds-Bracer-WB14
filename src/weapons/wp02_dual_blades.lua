-- MODULE weapons/wp02_dual_blades
do
    local p = { id = "wp02", wp_type = 2, name = "Dual Blades", name_zh = "双刀", ready = false }

    -- Retail wp02 just-dodge family observed in single-player training
    -- (docs/wp02.md): neutral and front share bank 20 / motion 86 while the
    -- side directions carry their own motion numbers. Every confirmed row can
    -- be both the entry ("before") state and the switched-to ("after") action.
    local FAMILY = {
        cJustDodge = { 47, 20, 86 },
        cJustDodgeFront = { 48, 20, 86 },
        cJustDodgeLeft = { 50, 20, 87 },
        cJustDodgeRight = { 51, 20, 88 },
    }
    local LOG_LIMIT = 24

    p.stats = {
        evade_candidates = 0,
        evade_presses = 0,
        evade_same_seq = 0,
        evade_switched = 0,
        evade_events = 0,
        evade_reasons = {},
        last_evade = nil,
        evade_log = {},
    }

    local prev            -- snapshot of the immediately preceding observed frame
    local counted_seq     -- action sequence that already produced a candidate
    local blocked_prev    -- previous frame was a menu/UI/capture frame with stale input edges
    local FRAME_GAP_LIMIT = 0.25

    local function read_motion(layer)
        return layer:call("get_MotionBankID"), layer:call("get_MotionID")
    end

    local function read_action(m)
        local hunter = m.cache.hunter
        local _, cat, idx, short = m.current_action(hunter)
        local layer = m.cache.layer
        local bank, mot = nil, nil
        if layer then
            local ok, b, i = pcall(read_motion, layer)
            if ok then bank, mot = b, i end
        end
        return {
            short = short,
            cat = cat,
            idx = idx,
            bank = bank,
            mot = mot,
            drawn = m.is_weapon_drawn(hunter) == true,
        }
    end

    -- Records stay JSON-safe: scalars only, never engine object handles.
    local function read_view(s)
        if not s then return nil end
        return {
            short = s.short, cat = s.cat, idx = s.idx,
            bank = s.bank, mot = s.mot, drawn = s.drawn, seq = s.seq,
        }
    end

    local function in_family(s)
        if s == nil or s.drawn ~= true or s.cat ~= 2 then return false end
        local spec = FAMILY[s.short]
        return spec ~= nil and spec[1] == s.idx and spec[2] == s.bank and spec[3] == s.mot
    end

    local function push_record(m, now, reason, before, after, serial)
        local st = p.stats
        st.evade_events = st.evade_events + 1
        st.evade_reasons[reason] = (st.evade_reasons[reason] or 0) + 1
        local bs = m.boost.current()
        local entry = {
            n = st.evade_events,
            at = now,
            event = "dodge_edge",
            candidate = reason == "candidate_same_seq" or reason == "candidate_switched",
            reason = reason,
            boost_serial = serial,
            boost_remaining = bs and bs.remaining or nil,
            before = read_view(before),
            after = read_view(after),
        }
        st.last_evade = entry
        local log = st.evade_log
        if #log >= LOG_LIMIT then table.remove(log, 1) end
        log[#log + 1] = entry
        return entry
    end

    -- Observe only. Never consume the native dodge or start an unverified motion.
    -- The "before" side is the previous frame's snapshot; it is trusted only
    -- while frames are consecutive, the hunter is unchanged and the boost
    -- serial matches. Pause, menu, tent, hit actions, weapon swaps and boost
    -- end/restart all drop or replace it, so it can never replay a stale state.
    local function observe_evade(m, now)
        local input = m.input
        if (input.is_ui_open and input.is_ui_open()) or (m.hotkey and m.hotkey.capture) then
            prev = nil
            blocked_prev = true
            return
        end
        local blocked = blocked_prev
        blocked_prev = false
        if not m.boost.is_active() then
            prev = nil
            return
        end
        local hunter = m.cache.hunter
        local seq = input.action_seq
        local after = read_action(m)
        after.seq = seq
        local bs = m.boost.current() or {}
        local serial = bs.serial
        local tick_index = (m.stats.perf and m.stats.perf.ticks) or 0

        -- A frame right after a menu/capture period can expose a stale edge in
        -- input.edge; refresh the snapshot but do not treat it as a press.
        if input.edge.dodge and not blocked then
            p.stats.evade_presses = p.stats.evade_presses + 1
            local before = prev
            local reason
            if not after.drawn then
                reason = "not_drawn"
            elseif not before then
                reason = "no_prev"
            elseif before.ticks + 1 ~= tick_index or now - before.at > FRAME_GAP_LIMIT then
                reason = "not_continuous"
            elseif not m.same(before.hunter, hunter) then
                -- Normally sync_player tears the plugin down first; kept as defense.
                reason = "hunter_changed"
            elseif before.serial ~= serial or not before.active then
                reason = "boost_changed"
            elseif not before.drawn then
                reason = "prev_not_drawn"
            elseif not in_family(before) then
                reason = "prev_not_entry"
            elseif before.seq == after.seq then
                if not in_family(after) then
                    reason = "after_not_entry"
                elseif counted_seq == after.seq then
                    reason = "already_counted"
                else
                    reason = "candidate_same_seq"
                end
            else
                if not in_family(after) then
                    reason = "after_not_followup"
                elseif counted_seq == after.seq then
                    reason = "already_counted"
                else
                    reason = "candidate_switched"
                end
            end
            local rec = push_record(m, now, reason, before, after, serial)
            if rec.candidate then
                counted_seq = after.seq
                p.stats.evade_candidates = p.stats.evade_candidates + 1
                if reason == "candidate_same_seq" then
                    p.stats.evade_same_seq = p.stats.evade_same_seq + 1
                else
                    p.stats.evade_switched = p.stats.evade_switched + 1
                end
            end
        end

        prev = {
            ticks = tick_index,
            at = now,
            hunter = hunter,
            serial = serial,
            active = true,
            drawn = after.drawn,
            seq = seq,
            short = after.short,
            cat = after.cat,
            idx = after.idx,
            bank = after.bank,
            mot = after.mot,
        }
    end

    function p.on_activate()
        prev, counted_seq, blocked_prev = nil, nil, false
        p.ready = true
    end

    function p.on_boost_start()
        prev = nil
    end

    function p.on_boost_end()
        prev = nil
    end

    function p.on_tick(m, now)
        if not p.ready or m.active_plugin ~= p or m.boost.paused or m.boost.in_tent then
            prev, blocked_prev = nil, false
            return
        end
        observe_evade(m, now)
        if m.input.peek() == "boost" and m.input.consume("boost") then
            m.boost.activate("manual")
        end
    end

    function p.on_teardown()
        prev, counted_seq, blocked_prev = nil, nil, false
        p.ready = false
    end

    mod.register_weapon(p)
end
