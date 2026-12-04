"""Execute the real gather positioning code against trunk/branch geometry."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / 'src/06_quests_activities.lua').read_text(encoding='utf-8')
START = SOURCE.find('    local function getTreeGatherParts(')
if START < 0:
    START = SOURCE.index('    local function computeGatherStandCF(')
CHUNK = SOURCE[START:SOURCE.index('    spawnLoop("AutoGather"', START)]

MOCKS = r'''
math.clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local mt={}
function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},mt)end
mt.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
mt.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,b)if type(a)=='number'then a,b=b,a end;return vec(a.X*b,a.Y*b,a.Z*b)end
mt.__index=function(a,k)local m=math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z);if k=='Magnitude'then return m elseif k=='Unit'then return vec(a.X/m,a.Y/m,a.Z/m)end end
Vector3={new=vec}
function makeCF(x,y,z,angle)
 local cf={Position=vec(x,y,z),angle=angle or 0}
 function cf:VectorToObjectSpace(v)
  local c,s=math.cos(self.angle),math.sin(self.angle)
  return vec(c*v.X+s*v.Z,v.Y,-s*v.X+c*v.Z)
 end
 function cf:PointToObjectSpace(v)return self:VectorToObjectSpace(v-self.Position)end
 return cf
end
CFrame={new=function(x,y,z)if type(x)=='table'then return makeCF(x.X,x.Y,x.Z)end;return makeCF(x,y,z)end,
 lookAt=function(a,b)return makeCF(a.X,a.Y,a.Z)end}
hrp={Position=vec(100,3,0),Size=vec(2,2,1)}
S={gather={stealthUnder=false}}
EldforgeHub={getHum=function()return {HipHeight=0}end}
function getHRP()return hrp end
function getChar()return {}end
function findGroundY()return 3 end
function getPromptWorldPos(pp,inst)return pp.pos end
Workspace={Raycast=function(_,o,d,rp)lastRayParams=rp;return {Position=vec(o.X,0,o.Z),Normal=vec(0,1,0)}end}
RaycastParams={new=function()return {}end}
Enum={RaycastFilterType={Exclude=1}}
function part(x,y,z,sx,sy,sz,angle,collide)
 return {CFrame=makeCF(x,y,z,angle),Size=vec(sx,sy,sz),CanCollide=collide~=false,Parent=true,
  IsA=function(_,k)return k=='BasePart'end}
end
function tree(parts,range)
 local inst={parts=parts,Parent=true,IsA=function()return false end}
 function inst:GetDescendants()return self.parts end
 return {kind='Tree',inst=inst,pos=vec(0,3,0),prompt={pos=vec(0,3,0),MaxActivationDistance=range or 18}}
end
'''


class TreeGatherStandoffTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(MOCKS + CHUNK + '\nTEST={compute=computeGatherStandCF,clear=isTreeGatherPositionClear}')

    def check(self, code):
        self.lua.execute(code)

    def test_large_trunk_uses_outer_surface_not_prompt_radius_cap(self):
        self.check("t=tree({part(0,25,0,16,50,16)},18);cf=TEST.compute(t);assert(cf);assert(cf.Position.X>10);assert((cf.Position-t.pos).Magnitude<17.2)")

    def test_canopy_does_not_inflate_ground_standoff(self):
        self.check("t=tree({part(0,8,0,8,16,8),part(0,70,0,120,30,120)},18);cf=TEST.compute(t);assert(cf);assert(cf.Position.X>6);assert(cf.Position.X<10)")

    def test_rotated_trunk_still_has_body_clearance(self):
        self.check("p=part(0,15,0,16,30,10,math.pi/4);t=tree({p},20);cf=TEST.compute(t);assert(cf);q=p.CFrame:PointToObjectSpace(cf.Position);assert(math.abs(q.X)>p.Size.X/2+2 or math.abs(q.Z)>p.Size.Z/2+2)")

    def test_roots_are_included_in_body_clearance(self):
        self.check("t=tree({part(0,12,0,8,24,8),part(5,2,0,12,4,5)},20);cf=TEST.compute(t);assert(cf);assert(TEST.clear(t,cf.Position));assert(not TEST.clear(t,vec(5,3,0)))")

    def test_impossible_prompt_range_returns_no_unsafe_position(self):
        self.check("t=tree({part(0,25,0,60,50,60)},8);assert(TEST.compute(t)==nil)")

    def test_player_inside_trunk_gets_an_outside_recovery_position(self):
        self.check("hrp.Position=vec(0,3,0);t=tree({part(0,20,0,16,40,16)},18);cf=TEST.compute(t);assert(cf);assert(TEST.clear(t,cf.Position));assert(not TEST.clear(t,hrp.Position))")

    def test_nearby_stand_is_cached_instead_of_flipping_on_small_drift(self):
        self.check("t=tree({part(0,12,0,8,24,8)},18);a=TEST.compute(t);hrp.Position=vec(100,3,8);b=TEST.compute(t);assert(a.Position.X==b.Position.X and a.Position.Z==b.Position.Z)")

    def test_far_branch_does_not_push_safe_spot_beyond_reachable_gap(self):
        self.check("t=tree({part(0,8,0,2,16,2),part(25,3,0,4,4,4)},12);cf=TEST.compute(t);assert(cf);assert((cf.Position-t.pos).Magnitude<10)")

    def test_non_tree_and_explicit_underground_behavior_are_unchanged(self):
        self.check("t=tree({},8);t.kind='Ore';cf=TEST.compute(t);assert(math.abs(cf.Position.X-4.4)<1e-6);S.gather.stealthUnder=true;cf=TEST.compute(t);assert(math.abs(cf.Position.Y+1.2)<1e-6)")

    def test_ground_probe_excludes_the_tree(self):
        self.check("t=tree({part(0,12,0,8,24,8)},18);assert(TEST.compute(t));assert(lastRayParams.FilterDescendantsInstances[2]==t.inst)")


if __name__ == '__main__':
    unittest.main()
