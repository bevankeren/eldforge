"""Original PNG, cache/fallback behavior, and native BeverlyLIB icon bindings."""
from pathlib import Path
import hashlib
import struct
import unittest
from lupa import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'src/09_logo_asset.lua').read_text(encoding='utf-8')
UI=(ROOT/'src/10_ui_builder.lua').read_text(encoding='utf-8')
PNG=(ROOT/'assets/fluffy-logo-ui.png').read_bytes()
ORIGINAL=(ROOT/'assets/fluffy-logo.png').read_bytes()
SHA='a15c144f340eba24df14393d3f1140db87ff19bd993e118a5974f3134a3d6e6d'
MOCK=r'''
EldforgeHub={}
world={files={},folders={},downloads=0,writes=0,registrations=0}
function isfile(path)return world.files[path]~=nil end
function readfile(path)return world.files[path]end
function writefile(path,data)world.files[path]=data;world.writes=world.writes+1 end
function isfolder(path)return world.folders[path]==true end
function makefolder(path)world.folders[path]=true end
function getcustomasset(path)
 world.registrations=world.registrations+1
 if world.failRegister then error('no asset support')end
 assert(world.files[path]~=nil);return 'rbxasset://custom/'..path
end
game={HttpGet=function(_,url)
 world.downloads=world.downloads+1;world.url=url
 if world.failHTTP then error('offline')end
 return world.badResponse or PNG_DATA
end}
Color3={new=function(r,g,b)return {r=r,g=g,b=b}end}
Enum={ScaleType={Fit='Fit'}}
'''

class BrandingTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.globals().PNG_DATA=PNG
        self.lua.execute(MOCK+SOURCE)
        self.g=self.lua.globals()
        self.brand=self.g.EldforgeHub.Branding
        self.resolve=self.g.EldforgeHub.resolveBrandLogo

    def test_original_png_not_replaced_or_edited(self):
        self.assertEqual(hashlib.sha256(ORIGINAL).hexdigest(),'bdfc4474ae1a0367b00fec2e969ae5d9440b6f6babcfd6b89c630bd634b02e44')
        self.assertEqual(hashlib.sha256(PNG).hexdigest(),SHA)
        self.assertEqual(self.brand.sha256,SHA)
        self.assertEqual(len(PNG),self.brand.bytes)
        self.assertEqual(struct.unpack('>II',PNG[16:24]),(256,256))

    def test_packaged_asset_loads_without_network(self):
        self.g.world.files[self.brand.asset]=PNG
        self.assertIn('FluffyHubLogo-',self.resolve())
        self.assertEqual(self.g.world.downloads,0)
        self.assertEqual(self.brand.state,'REGISTERED')

    def test_online_loader_downloads_validates_and_caches_original(self):
        image=self.resolve()
        self.assertIn(self.brand.cache,image)
        self.assertEqual(self.g.world.downloads,1)
        self.assertEqual(self.g.world.writes,1)
        self.assertEqual(self.brand.state,'REGISTERED')
        self.assertEqual(self.resolve(),image)
        self.assertEqual(self.g.world.downloads,1)

    def test_existing_cache_does_not_redownload(self):
        self.g.world.files[self.brand.cache]=PNG
        self.resolve()
        self.assertEqual(self.g.world.downloads,0)

    def test_corrupt_cache_is_replaced(self):
        self.g.world.files[self.brand.cache]='not an image'
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.downloads,1)
        self.assertEqual(self.g.world.writes,1)

    def test_http_error_page_is_never_registered_as_png(self):
        self.g.world.badResponse='<html>404</html>'
        self.assertIsNone(self.resolve())
        self.assertEqual(self.g.world.writes,0)
        self.assertEqual(self.g.world.registrations,0)
        self.assertEqual(self.brand.state,'UNAVAILABLE')

    def test_missing_customasset_keeps_default_icon(self):
        self.g.getcustomasset=None
        self.assertIsNone(self.resolve())
        self.assertEqual(self.brand.state,'UNSUPPORTED_CUSTOM_ASSETS')
        self.assertEqual(self.g.world.downloads,0)

    def test_legacy_customasset_alias(self):
        self.lua.execute('getsynasset=getcustomasset;getcustomasset=nil')
        self.assertIsNotNone(self.resolve())

    def test_offline_failure_does_not_throw_or_write(self):
        self.g.world.failHTTP=True
        self.assertIsNone(self.resolve())
        self.assertEqual(self.g.world.writes,0)

    def test_pink_logo_not_recolored_by_theme_registry(self):
        self.lua.execute('''
logo={Image='rbxasset://logo',ImageColor3='theme'}
other={Image='rbxasset://different',ImageColor3='theme'}
for _,o in ipairs({logo,other})do
 function o:IsA(c)return c=='ImageLabel'end
 function o:SetAttribute(k,v)self[k]=v end
end
EldforgeHub.Library={ScreenGui={GetDescendants=function()return {logo,other}end},Registry={}}
EldforgeHub.Library.Registry[logo]={ImageColor3='FontColor',BackgroundColor3='MainColor'}
EldforgeHub.styleBrandLogoImages('rbxasset://logo')
assert(logo.ImageColor3.r==1 and logo.ImageColor3.g==1 and logo.ImageColor3.b==1)
assert(logo.ScaleType=='Fit' and logo.FluffyBrandLogo)
assert(EldforgeHub.Library.Registry[logo].ImageColor3==nil)
assert(EldforgeHub.Library.Registry[logo].BackgroundColor3=='MainColor')
assert(other.ImageColor3=='theme')
''')

    def test_ui_wires_header_and_existing_menu_button(self):
        self.assertIn('Icon                   = brandLogo',UI)
        self.assertIn('ToggleButtonIcon       = brandLogo or "layout-grid"',UI)
        self.assertIn('EldforgeHub.styleBrandLogoImages(brandLogo)',UI)
        self.assertNotIn('C:\\Users\\bevan\\Downloads',SOURCE)

    def test_request_transport_is_used_before_limited_httpget(self):
        self.lua.execute("request=function(o)world.requestURL=o.Url;return {StatusCode=200,Body=PNG_DATA}end")
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.downloads,0)
        self.assertEqual(self.brand.transport,'request')
        self.assertIn('?v=a15c144f340e',self.g.world.requestURL)

    def test_bad_request_response_falls_back_to_httpget(self):
        self.lua.execute("request=function()return {StatusCode=200,Body='error page'}end")
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.downloads,1)

    def test_packaged_readfile_works_without_isfile(self):
        self.g.world.files[self.brand.asset]=PNG
        self.g.isfile=None
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.downloads,0)

    def test_existing_folder_error_without_isfolder_does_not_abort(self):
        self.lua.execute("isfolder=nil;makefolder=function()error('already exists')end")
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.writes,1)

    def setup_legacy_header(self):
        self.lua.execute('''
world.nodes={}
function node(class,props)
 local n=props or {};n.ClassName=class;n.Visible=true
 function n:IsA(c)return self.ClassName==c end
 function n:GetChildren()local out={};for _,o in ipairs(world.nodes)do if o.Parent==self then out[#out+1]=o end end;return out end
 function n:FindFirstChild(name)for _,o in ipairs(self:GetChildren())do if o.Name==name then return o end end end
 function n:FindFirstChildOfClass(c)for _,o in ipairs(self:GetChildren())do if o:IsA(c)then return o end end end
 function n:SetAttribute(k,v)self[k]=v end
 function n:GetAttribute(k)return self[k]end
 function n:GetPropertyChangedSignal(k)return {Connect=function(_,fn)self.changed=fn;return {Disconnect=function()end}end}end
 world.nodes[#world.nodes+1]=n;return n
end
Enum.FillDirection={Horizontal='H',Vertical='V'}
UDim2={fromOffset=function(x,y)return {x=x,y=y}end}
UDim2.new=function(xs,xo,ys,yo)return {X={Scale=xs,Offset=xo},Y={Scale=ys,Offset=yo}}end
Vector2={new=function(x,y)return {X=x,Y=y}end}
Instance={new=function(c)return node(c)end}
gui=node('ScreenGui')
holder=node('Frame',{Parent=gui})
node('UIListLayout',{Parent=holder,FillDirection='H'})
stack=node('Frame',{Parent=holder})
node('UIListLayout',{Parent=stack,FillDirection='V'})
node('TextLabel',{Parent=stack,Text='Fluffy Hub'})
placeholder=node('TextLabel',{Parent=holder,Text='F'})
function gui:GetDescendants()local out={};for _,o in ipairs(world.nodes)do if o~=self then out[#out+1]=o end end;return out end
EldforgeHub.Library={ScreenGui=gui,Registry={}}
EldforgeHub.regConn=function(c)world.connections=(world.connections or 0)+1;return c end
''')

    def test_legacy_library_ignoring_icon_still_gets_native_logo(self):
        self.setup_legacy_header()
        self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.assertEqual(self.brand.mountState,'MOUNTED')
        self.assertEqual(self.brand.headerImage.Image,'content://logo')
        self.assertFalse(self.g.placeholder.Visible)
        self.assertEqual(self.brand.state,'LOADING')

    def test_ready_requires_native_isloaded_event_not_registration(self):
        self.setup_legacy_header()
        self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.lua.execute('EldforgeHub.Branding.headerImage.IsLoaded=true;EldforgeHub.Branding.headerImage.changed()')
        self.assertEqual(self.brand.state,'READY')

    def test_repeated_mount_has_one_image_and_one_listener(self):
        self.setup_legacy_header()
        for _ in range(3):self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.assertEqual(self.g.world.connections,1)
        self.lua.execute("local count=0;for _,o in ipairs(holder:GetChildren())do if o.Name=='FluffyBrandLogo'then count=count+1 end end;assert(count==1)")

    def test_failed_decode_is_reported_instead_of_claiming_ready(self):
        self.setup_legacy_header()
        self.lua.execute("task={delay=function(_,fn)world.timeout=fn;return {}end};EldforgeHub.notify=function()world.notified=true end")
        self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.g.world.timeout()
        self.assertEqual(self.brand.state,'LOAD_FAILED')
        self.assertTrue(self.g.world.notified)

    def test_delayed_check_catches_isloaded_without_property_event(self):
        self.setup_legacy_header()
        self.lua.execute("task={delay=function(_,fn)world.timeout=fn;return {}end}")
        self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.brand.headerImage.IsLoaded=True
        self.g.world.timeout()
        self.assertEqual(self.brand.state,'READY')

    def test_packaged_nested_path_publishes_from_flat_cache(self):
        self.g.world.files[self.brand.asset]=PNG
        self.lua.execute("local original=getcustomasset;getcustomasset=function(path)assert(not path:find('/',1,true),'nested publisher rejected');return original(path)end")
        self.assertIsNotNone(self.resolve())
        self.assertEqual(self.g.world.downloads,0)
        self.assertNotIn('/',self.brand.cache)

    def test_desktop_status_pill_gets_logo_without_losing_title(self):
        self.setup_legacy_header()
        self.lua.execute("pill=node('TextButton',{Parent=gui});pillTitle=node('TextLabel',{Parent=pill,Text='Fluffy Hub · Running',Position=UDim2.new(.5,0,.5,0)})")
        for _ in range(2):self.g.EldforgeHub.styleBrandLogoImages('content://logo')
        self.assertEqual(self.brand.menuImage.Name,'FluffyBrandMenuLogo')
        self.assertEqual(self.g.pillTitle.Text,'Fluffy Hub · Running')
        self.assertTrue(self.g.pillTitle.Visible)
        self.assertEqual(self.g.pillTitle.Position.X.Offset,15)

    def test_loader_requests_fresh_bundle_every_run(self):
        source=(ROOT/'loader.lua').read_text(encoding='utf-8')
        self.lua.execute("loadstring=load;urls={};game.HttpGet=function(_,url)urls[#urls+1]=url;return 'return true'end")
        self.lua.execute(source)
        self.lua.execute(source)
        self.assertIn('/refs/heads/main/main.lua?cache=',self.g.urls[1])
        self.assertNotEqual(self.g.urls[1],self.g.urls[2])

if __name__=='__main__':unittest.main()
