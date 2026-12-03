"""Original PNG, cache/fallback behavior, and native BeverlyLIB icon bindings."""
from pathlib import Path
import hashlib
import struct
import unittest
from lupa import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'src/09_logo_asset.lua').read_text(encoding='utf-8')
UI=(ROOT/'src/10_ui_builder.lua').read_text(encoding='utf-8')
PNG=(ROOT/'assets/fluffy-logo.png').read_bytes()
SHA='bdfc4474ae1a0367b00fec2e969ae5d9440b6f6babcfd6b89c630bd634b02e44'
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
 assert(isfile(path));return 'rbxasset://custom/'..path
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
        self.assertEqual(hashlib.sha256(PNG).hexdigest(),SHA)
        self.assertEqual(self.brand.sha256,SHA)
        self.assertEqual(len(PNG),self.brand.bytes)
        self.assertEqual(struct.unpack('>II',PNG[16:24]),(1254,1254))

    def test_packaged_asset_loads_without_network(self):
        self.g.world.files[self.brand.asset]=PNG
        self.assertIn('assets/fluffy-logo.png',self.resolve())
        self.assertEqual(self.g.world.downloads,0)
        self.assertEqual(self.brand.state,'READY')

    def test_online_loader_downloads_validates_and_caches_original(self):
        image=self.resolve()
        self.assertIn(self.brand.cache,image)
        self.assertEqual(self.g.world.downloads,1)
        self.assertEqual(self.g.world.writes,1)
        self.assertEqual(self.brand.state,'READY')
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

if __name__=='__main__':unittest.main()
