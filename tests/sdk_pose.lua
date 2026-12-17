-- Run only against the generated SDK template in a temporary checkout.
-- Synthetic layer IDs verify forwarding, not a particular weapon's moves.
do
    local managed,readMotion,readLayer=sdk.is_managed_object,motionObj.call,layerObj.call
    local readController=ctrlObj.call
    local motionAddress,layerAddress=motionObj.get_address,layerObj.get_address
    local count,reads,stale,invalid,late=1,0,0,nil,false
    local function step()
        tick(1,.016)
        return assert(p.observation,mod.stats.error)
    end
    local function absent()
        local s=step()
        assert(not s.weapon_drawn and not s.action_name and not s.motion_continuous)
        assert(not s.motion_id and not s.motion_bank and not s.motion_frame)
        return s
    end
    sdk.is_managed_object=function(o)return type(o)=="table" and o~=invalid end
    function ctrlObj:call(k,...)
        if self==invalid then stale=stale+1;error("stale controller") end
        return readController(self,k,...)
    end
    function motionObj:get_address()return self.addr end
    function layerObj:get_address()return self.addr end
    function motionObj:call(k,i,...)
        if k=="getLayerCount" then return count end
        if k=="getLayer" then
            reads=reads+1
            assert(i==0 and count==1)
        end
        return readMotion(self,k,i,...)
    end
    function layerObj:call(k,...)
        if invalid==self then stale=stale+1;error("stale layer") end
        if late and k=="get_MotionBankID" then invalid=self end
        return readLayer(self,k,...)
    end
    local drawn=weaponDrawn
    weaponDrawn=true
    curActionShort,curActionCat,curActionIdx="cIdle",1,14
    curBankId,curMotId,motionFrame=20,0,4
    assert(not absent().serial and reads==0)
    ability._BoostCondition=0;absent()
    ability._BoostCondition=1
    local first=step()
    assert(first.serial and first.weapon_drawn and first.action_name=="cIdle")
    assert(first.motion_id==0 and first.motion_bank==20 and first.motion_frame==4)
    assert(not first.motion_continuous and step().motion_continuous)
    for _,bad in ipairs({0,-1,1.5,0/0,math.huge,"1",2147483648}) do
        local before=reads
        count=bad;absent();assert(reads==before)
        count=1;assert(not step().motion_continuous and step().motion_continuous)
    end
    for _,obj in ipairs({ctrlObj,motionObj,layerObj}) do
        invalid=obj;absent()
        invalid=nil;assert(not step().motion_continuous and step().motion_continuous)
        obj.addr=obj.addr+100
        assert(not step().motion_continuous and step().motion_continuous)
        obj.addr=obj.addr-100
    end
    sdk.is_managed_object=nil;absent()
    sdk.is_managed_object=function(o)return type(o)=="table" and o~=invalid end
    assert(not step().motion_continuous and step().motion_continuous)
    late=true;absent();assert(stale==0)
    late=false;invalid=nil
    motionFrame=0/0;absent()
    motionFrame=1
    local before=reads
    weaponDrawn=false
    assert(absent().weapon_drawn==false and reads==before)
    weaponDrawn=true
    assert(not step().motion_continuous and step().motion_continuous)
    ability._BoostCondition=0;absent()
    ability._BoostCondition=1
    assert(not step().motion_continuous and step().motion_continuous)
    assert(mod.stats.errors==0 and not mod.boost.state and next(hooks)==nil)
    weaponDrawn=drawn
    sdk.is_managed_object,motionObj.call,layerObj.call=managed,readMotion,readLayer
    ctrlObj.call=readController
    motionObj.get_address,layerObj.get_address=motionAddress,layerAddress
end
