    -- A provider changed after load. A failed stop or restore blocks takeover.
    function api.rebind(id,own)
        if registry[id]==nil or not (type(own)=="boolean" or provider(own)) then return false end
        if st.weapon==id and not api.release() then return false end
        registry[id]=own
        return true
    end
