local mode=player_case
if mode=="list" or mode=="array" or mode=="bindings" then
    local kind=({list="get_Count",array="get_Length",bindings="get_size"})[mode]
    local size,reads=1,0
    local function item(_,index)
        assert(index==0 and size==1)
        reads=reads+1;return 14
    end
    local l={get_element=item,get_size=function()return size end,call=function(t,k,i)
        if k==kind then return size end
        assert(k=="get_Item");return item(t,i)
    end}
    assert(mod.checked_item(l,0,kind)==14)
    for _,v in ipairs({-1,1,2,.5,0/0,math.huge,"0"}) do assert(not mod.checked_item(l,v,kind)) end
    for _,v in ipairs({0,-1,.5,0/0,math.huge,"1"}) do size=v;assert(not mod.checked_item(l,0,kind)) end
    size=1;l.dead=true
    assert(not mod.checked_item(l,0,kind) and reads==1)
elseif mode=="audio_bank" or mode=="audio_template" or mode=="audio_row" then
    switch(9)
    nativeMockEnabled=true;mod.cfg.boost_audio=true
    local access,invalid=0,0
    local function count()
        access=access+1
        if access%2==1 then return 1 end
        return 0
    end
    local function forbidden()invalid=invalid+1;error("read after shrink")end
    local values={call=function(_,k)if k=="get_Count" then return count() end;return forbidden() end}
    if mode=="audio_bank" then
        assert(values:call("get_Count")==1)
        assert(not mod.vfx_sfx.matches_bank(values,0,forbidden,"audio"))
    else
        local original=soundContainerObj.call
        function soundContainerObj:call(k,...)
            if k~="get_AllTriggerInfoListData" then return original(self,k,...) end
            if mode=="audio_row" then return values end
            local array={call=function(_,key)assert(key=="get_Length");return count()end,get_element=forbidden}
            local data={call=function()return array end}
            return {call=function(_,key)if key=="get_Count" then return 1 end;return data end}
        end
        tick(58,.06)
        assert(not mod.boost_audio.template and not mod.boost_audio.ready)
    end
    assert(access>=2 and invalid==0)
elseif mode=="audio_live" or mode=="audio_dead" or mode=="audio_foreign" then
    switch(9)
    nativeMockEnabled=true;mod.cfg.boost_audio=true
    tick(60,.055)
    local ba=mod.boost_audio
    assert(ba.is_ready("gauntlet") and ba.trigger("on_flash"))
    local n=#soundMock.plays
    if mode=="audio_dead" then
        soundContainerObj.dead=true
        local count=0
        function soundContainerObj:call() count=count+1;error("dead container")end
        assert(not ba.trigger("on_flash"));ba.release()
        assert(count==0)
    elseif mode=="audio_foreign" then
        wpType=3
        assert(not ba.trigger("on_flash"))
    else
        assert(ba.trigger("on_flash"));n=n+1
        switch(3);assert(not ba.is_ready() and not ba.container and not next(ba.active))
    end
    assert(#soundMock.plays==n)
else error(mode) end
assert(mod.stats.errors==0,mod.stats.error)
