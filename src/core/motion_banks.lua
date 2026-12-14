-- MODULE core/motion_banks
do
local initialize=(function()
-- Path-family isolated DynamicMotionBank pool supporting multi-rig weapons (hunter + weapon + sub/shield).
return function(mod)
    local pool={parts={},res_cache={}}
    mod.motion_banks=pool
    mod.stats.motion_banks={attached=0,recovered=0,rebound=0,retained=0,detached=0}
    local st=mod.stats.motion_banks

    local function normalize(path)
        if type(path)~="string" then return nil end
        return path:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.motbank%.4$",".motbank")
    end

    local function count(motion)
        local n=motion:call("getDynamicMotionBankCount")
        assert(type(n)=="number" and n>=0 and n<=64 and n%1==0,"Invalid dynamic bank count: "..tostring(n))
        return n
    end

    local function load_holder(path)
        local key=normalize(path)
        if pool.res_cache[key] then return pool.res_cache[key].holder end
        local res=sdk.create_resource("via.motion.MotionBankResource",key)
        if not res then
            -- Try explicit motbank extension fallback when required by runtime build
            res=assert(sdk.create_resource("via.motion.MotionBankResource",key..".4"),key)
        end
        local holder=assert(res:create_holder("via.motion.MotionBankResourceHolder"),key):add_ref()
        pool.res_cache[key]={resource=res,holder=holder}
        return holder
    end

    function pool.attach(motion,familyKey,bankPath,knownIds,ownerTag)
        local path=assert(normalize(bankPath),"Invalid bank path")
        local n=count(motion)
        local found=nil
        local previous=nil
        for slot=0,n-1 do
            local d=motion:call("getDynamicMotionBank",slot)
            local ok,p=pcall(function()
                local h=d and d:call("get_MotionBank")
                return h and h:call("get_ResourcePath")
            end)
            local np=ok and normalize(p) or nil
            if np and np==path then
                found={motion=motion,slot=slot,dynamic=d:add_ref(),path=path,family=familyKey,owner=ownerTag}
                previous=np
                break
            end
        end
        local holder=load_holder(path)
        if found then
            if previous~=path then
                found.dynamic:call("set_MotionBank",holder)
                st.rebound=st.rebound+1
            end
            motion:call("setupMotionBank")
            st.recovered=st.recovered+1
        else
            if knownIds then
                for _,id in ipairs(knownIds) do
                    local existing=motion:call("findMotionBank",id)
                    if existing then
                        mod.fail("motion_banks","Bank ID collision: "..tostring(id))
                    end
                end
            end
            assert(n<64,"Dynamic motion bank capacity (64) reached")
            local d=assert(sdk.create_instance("via.motion.DynamicMotionBank")):add_ref()
            d:call("set_MotionBank",holder)
            motion:call("setDynamicMotionBankCount",n+1)
            motion:call("setDynamicMotionBank",n,d)
            found={motion=motion,slot=n,dynamic=d,path=path,family=familyKey,owner=ownerTag}
            motion:call("setupMotionBank")
            st.attached=st.attached+1
        end
        local key=(ownerTag or "default")..":"..familyKey
        pool.parts[key]=found
        return found
    end

    function pool.detach(part)
        if not part or not part.motion then return end
        local okC,n=pcall(count,part.motion)
        if not okC then return end
        for slot=n-1,0,-1 do
            local cur=part.motion:call("getDynamicMotionBank",slot)
            if mod.same(cur,part.dynamic) then
                if slot==n-1 then
                    part.motion:call("setDynamicMotionBankCount",slot)
                    part.motion:call("setupMotionBank")
                    st.detached=st.detached+1
                else
                    st.retained=st.retained+1
                end
                break
            end
        end
    end

    function pool.detach_owner(ownerTag)
        for k,part in pairs(pool.parts) do
            if part.owner==ownerTag then
                pool.detach(part)
                pool.parts[k]=nil
            end
        end
    end

    function pool.detach_all()
        for k,part in pairs(pool.parts) do
            pool.detach(part)
            pool.parts[k]=nil
        end
    end
end
end)()
initialize(mod)
end
