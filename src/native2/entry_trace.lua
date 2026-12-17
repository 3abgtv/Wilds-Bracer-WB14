-- Separate developer build. Count calls between validated samples of one local
-- owner. Never decode ACTION_ID, retain args or call any game method in the hook.
do
    local native=mod.native2
    local owner,calls,lost=nil,0,false
    local function count(args)
        local address=sdk.to_int64(args[2])
        if not mod.valid(address) or address<=0 then lost=true
        elseif address==owner then calls=calls+1 end
    end
    local function pre(args)
        if mod.alive and owner and not pcall(count,args) then lost=true end
    end
    local function install()
        local method=mod.try_bind_method("app.HunterCharacter","doBaseActionEnter(ace.ACTION_ID)")
        if not (method and method:get_name()=="doBaseActionEnter" and method:get_num_params()==1
            and sdk.to_int64 and sdk.hook) then return false end
        local args=method:get_param_types()
        if not (args and #args==1 and args[1]:get_full_name()=="ace.ACTION_ID") then return false end
        return sdk.hook(method,pre,function(ret) return ret end)~=false
    end
    local ok,installed=pcall(install)
    native.entry_mode=ok and installed and "hook" or "unavailable"
    if native.entry_mode=="hook" then
        function native.read_entries(address,continuous)
            local n
            if continuous and address and address==owner and not lost then n=calls end
            owner,calls,lost=address,0,false
            return n
        end
    end
end
