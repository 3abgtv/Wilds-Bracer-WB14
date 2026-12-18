-- REFramework #1863: some builds restore a package.path without autorun
-- after the entry script returns. Resolve the Lua chunk while that directory
-- is visible. Only the deferred weapon host may execute it with WB14_HOST set.
local load_player_engine=(function()
    local key="wb14.wp09_engine"
    local expected="reframework/autorun/wb14/wp09_engine.lua"
    local pkg=package or {}
    local function registered()
        return (pkg.loaded and pkg.loaded[key]) or (pkg.preload and pkg.preload[key])
    end
    if registered() then return require end
    local searchers=pkg.searchers or pkg.loaders
    local find=searchers and searchers[2] -- Lua file searcher, never the DLL searcher
    local ok,chunk,origin=pcall(find,key)
    local problem
    if not ok then
        problem="Lua search failed: "..tostring(chunk)
    elseif type(chunk)~="function" then
        problem="Lua file not found"
    elseif type(origin)=="string" then
        local path="/"..origin:gsub("\\","/"):lower()
        if path:sub(-#expected-1)~="/"..expected then
            problem="another file shadows the engine: "..origin
        end
    end
    return function(name)
        if name~=key then return require(name) end
        if registered() then return require(name) end
        if problem then
            error(problem..". Check "..expected.." and REFramework (autorun fix #1863).",0)
        end
        -- Match require's cache behaviour without changing the shared lookup
        -- path, searcher order or preload table. Do not retry a failed chunk.
        local init=chunk
        chunk=nil
        local result=init(name,origin)
        if type(result)=="table" and pkg.loaded and not pkg.loaded[name] then pkg.loaded[name]=result end
        return result
    end
end)()
