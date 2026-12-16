import zipfile,sys,pathlib
sys.path.insert(0,str(pathlib.Path.cwd()))
from test_wb14 import MOCK_HEADER,TESTS,LuaRuntime
p=pathlib.Path(sys.argv[1] if len(sys.argv)>1 else 'dist/WB14-AllWeapons-Fluffy.zip')
z=zipfile.ZipFile(p);assert not z.testzip()
for pat in ['ls_boost/','cb_boost/','wb_boost/wp10/']: print(pat,sum(pat in n for n in z.namelist()))
main=z.read('reframework/autorun/wb14_all_weapons_boost.lua').decode()
for mode in ('cold9','cold3'):
 rt=LuaRuntime()
 for k in ['wp03_engine','wp09_engine']:
  if (mode=='no_cb' and k.startswith('wp09')) or (mode=='no_ls' and k.startswith('wp03')):continue
  rt.execute("package.preload['wb14."+k+"']=function(...)\n"+z.read('reframework/autorun/wb14/'+k+'.lua').decode()+"\nend")
 rt.execute("package.path='';package.cpath=''")
 header=(MOCK_HEADER.replace('local wpType=10','local wpType='+{'cold3':'3','cold9':'9'}.get(mode,'10')))
 header=header.replace('Font={new=function() return {}','Font={new=function() return {measure=function() return 22,16 end}').replace("register=function(i,p) d2dInitCb=i;", "register=function(i,p) callbacks[#callbacks+1]={i,p};d2dInitCb=i;")
 rt.globals().callbacks=rt.table()
 header=header.replace('local savedFiles={["wb14_all_config.json"]={boost_audio=false}}','local savedFiles={["wb14_all_config.json"]={boost_audio=true}}')
 chunk='mod=(function()\n'+main+'\nend)()\n'+TESTS.split('-- 1. Bootstrap')[0]+"""
 mod.cfg.native_hud=false;nativeMockEnabled=true;tick(30,.1)
 local engine=mod.weapons[wpType].engine
 engine.boost.paused=false
 mod.boost.paused=false;mod.boost.hosted_view.paused=false
 local snap=mod.presentation.active_state()
 snap.paused=false
 for i=1,45 do now=now+.06;mod.boost_audio.sync(now,snap) end
 assert(mod.boost_audio.is_ready("gauntlet") and mod.boost_audio.is_ready("hud"))
 assert(mod.weapon_host.route_gauntlet_audio("on_arm",71,1))
 assert(mod.weapon_host.route_gauntlet_audio("on_flash",71,2))
 mod.boost_audio.sync(now+.016,snap)
 assert(mod.boost_audio.stats.verified>=2)
 local ls=mod.weapons[3].engine
 if wpType==3 then
    assert(mod.action_guide==nil)
    local ba=mod.boost_audio
    assert(ba.is_ready("pursuit"))
    local s={phase="followup",stage="follow_finish",hunter=hunterObj}
    local prev=ls.radiance.logic.session
    ls.radiance.logic.session=s
    ba.sync(now,snap);assert(not ba.active.ex026)
    s.follow_hit_at=1;s.stage="follow_second"
    ba.sync(now,snap);ba.sync(now+.01,snap)
    assert(ba.stats.ex026==1 and ba.active.ex026 and soundMock.plays[#soundMock.plays].event==0x09ce264a)
    local id=ba.active.ex026.id
    ba.sync(now+.35,snap)
    assert(not ba.active.ex026 and not soundMock.activeReqs[id] and ba.stats.ex026==1)
    ls.radiance.logic.session={phase="followup",stage="follow_finish",follow_hit_at=2,hunter=hunterObj}
    ba.sync(now+.4,snap);assert(ba.stats.ex026==2)
    ls.radiance.logic.session=prev
    ba.sync(now+.42,snap);assert(not ba.active.ex026)
    print("PASS EX026 bank, whiff, contact, dedup, hard stop, interrupt")
    local ag=mod.input
    assert(ag.flash_press({primary=true},{}) and ag.flash_press({spirit=true},{}))
    assert(not ag.flash_press({primary=true},{primary=true}))
    assert(not ag.flash_press({spirit=true,dodge=true},{}))
    assert(not ag.flash_press({spirit=true,primary=true},{}))
 end
 local cam=ls.radiance_camera
 ls.musou.position=function() return {x=0,y=0,z=0} end
 ls.radiance.owns=function() return nil end
 ls.boost.paused=false
 for _,dy in ipairs({-1,0,1,2}) do
    local eye,focus=mod.presentation.keep_height({x=1,y=dy+.5,z=4},{x=0,y=.5,z=0},1.6+dy)
    assert(eye.y==1.6+dy and math.abs(eye.y-focus.y-dy)<1e-6)
 end
 local time=0
 for _,dist in ipairs({3.6,4.34,4.36,5.2}) do
    for _,key in ipairs({"cuts","launch","cross","settle","insert","contact","snap","exit"}) do
       ls.stats.radiance_camera.musou_stage=key~="exit" and key or nil
       for n=1,130 do
         time=time+1/60
         local eye,look,fov=cam.ex_view({x=0,y=1.2,z=dist},{x=0,y=1.2,z=0},50,time)
         assert(eye.z<=dist+1.2501 and eye.z>=dist-1.101)
         if key=="contact" then assert(eye.z<=dist+.0001) end
         if key=="exit" and n==130 then assert(not cam.ex and math.abs(eye.z-dist)<.001 and fov==50) end
       end
    end
 end
 local cb=mod.weapons[9].engine
 print('boot',wpType,#callbacks,cb.hud.registered)
 for _,pair in ipairs(callbacks) do pair[1]() end
 for _,i in ipairs({wpType,9,3,9}) do
   wpType=i;tick(5,.05)
   cb.cache.hunter=mod.cache.hunter
   cb.boost.initialized=true;cb.boost.ready=true;cb.boost.current_state={};cb.boost.visible=i==9
   cb.alive=true
   ls.alive=true;ls.cache.hunter=mod.cache.hunter
   ls.boost.initialized=true;ls.boost.ready=true;ls.boost.current_state={};ls.boost.visible=i==3
   assert(not mod.native_hud.reserves_main())
   for j=1,500 do
     now=now+.016
     ls.boost.draw_hud();cb.boost.draw_hud()
     for _,pair in ipairs(callbacks) do pair[2]() end
   end
   assert(not cb.hud.error and not ls.hud.error,ls.hud.error or cb.hud.error)
   if i==3 then assert(ls.stats.hud.images_loaded==652 and ls.stats.hud.draw_calls>0)
   else assert((ls.stats.hud.draw_calls or 0)==0) end
   if i==9 then assert(cb.stats.hud.images_loaded==795 and cb.stats.hud.draw_calls>0)
   else assert((cb.stats.hud.draw_calls or 0)==0) end
   print(i,mod.hud.surface_ready(),cb.hud.visible(),cb.stats.hud.images_loaded,cb.stats.hud.draw_calls,cb.hud.error)
 end
 """
 rt.execute(header+'\n'+chunk)
