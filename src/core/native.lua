-- MODULE core/native
do
local initialize=(function()
-- Native binding helpers, identity checks, number guards, and throttled status reporting.
return function(mod)
    local stats=mod.stats

    local function valid(x)
        return type(x)=="number" and x==x and math.abs(x)<math.huge
    end

    local function scalar(x)
        if valid(x) then return x end
        if type(x)=="userdata" or type(x)=="table" then
            local ok,v=pcall(function() return x:get_field("_Value") end)
            if ok and valid(v) then return v end
        end
        return nil
    end

    local function address(obj)
        if not obj then return 0 end
        local ok,a=pcall(function() return obj:get_address() end)
        return (ok and a) or 0
    end

    local function same(a,b)
        if a==nil or b==nil then return false end
        if rawequal(a,b) then return true end
        local aa,ab=address(a),address(b)
        return aa~=0 and aa==ab
    end

    local function typename(obj)
        if not obj then return nil end
        local ok,n=pcall(function() return obj:get_type_definition():get_full_name() end)
        return ok and n or nil
    end

    local function hook_bool(value)
        if type(value)=="boolean" then return value end
        local ok,v=pcall(function() return sdk.to_int64(value) end)
        if ok and type(v)=="number" then return (v % 256)~=0 end
        return value~=nil and value~=0 and value~=false
    end

    local function bind_enum(name,field)
        local td=assert(sdk.find_type_definition(name),name)
        local f=assert(td:get_field(field),name.."."..field)
        return f:get_data(nil)
    end

    local function bind_method(name,method)
        local td=assert(sdk.find_type_definition(name),name)
        return assert(td:get_method(method),name.."."..method)
    end

    local function try_bind_method(name,method)
        local ok,m=pcall(bind_method,name,method)
        return ok and m or nil
    end

    local function try_bind_enum(name,field)
        local ok,v=pcall(bind_enum,name,field)
        return ok and v or nil
    end

    local function fail(where,err)
        stats.errors=(stats.errors or 0)+1
        stats.error=tostring(where)..": "..tostring(err)
        mod.status_dirty=true
        local now=os.clock()
        if now-(mod.last_log or -10)>=10 then
            if log and log.error then log.error("[WB14] "..stats.error)
            elseif log and log.info then log.info("[WB14 ERR] "..stats.error) end
            mod.last_log=now
        end
    end

    local function save_status()
        mod.status_dirty=false
        if json and json.dump_file then
            pcall(json.dump_file,mod.STATUS_FILE,mod.stats)
        end
    end

    mod.valid=valid
    mod.scalar=scalar
    mod.address=address
    mod.same=same
    mod.typename=typename
    mod.hook_bool=hook_bool
    mod.bind_enum=bind_enum
    mod.try_bind_enum=try_bind_enum
    mod.bind_method=bind_method
    mod.try_bind_method=try_bind_method
    mod.fail=fail
    mod.save_status=save_status
end
end)()
initialize(mod)
end
