        -- Cloning, channel retirement and setters may run other callbacks.
        -- Retire this request alone if its owner changes mid-dispatch.
        local container,template=ba.container,ba.template
        local function owned()
            return (not current or current()) and ba.is_ready(cue.bank)
                and ba.container==container and ba.template==template and ba.banks[cue.bank]==bank
                and live(container) and live(template)
        end
        if not owned() then return false,true end
        local copy=template:call("MemberwiseClone()")
        if not live(copy) or copy==template then return false,true end
        local info=copy:add_ref()
        if not live(info) or info==template then return false,true end
        info:set_field("_TriggerId",cue.trigger)
        if not live(info) then return false,true end
        info:set_field("_EventId",cue.event)
        if not live(info) then return false,true end
        info:set_field("_OffsetJointHash",cue.joint or 0xFFFFFFFF)
        if not live(info) then return false,true end
        info:set_field("_StopOnEffectVanished",false)
        if not owned() or not live(info) or not live(container) then return false,true end
        local id=container:call(PLAY,info)
        if not owned() then return false,true end
