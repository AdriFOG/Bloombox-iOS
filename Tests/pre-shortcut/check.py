"""Run python3 Tests/pre-shortcut/check.py /path/to/installer/shortcut/index.html.
Requires Node, Python Playwright and Chromium (or CHROMIUM=/path/to/browser).
No deployment, real apps or network. Run with Swift installed for the encoder round trip.
"""
import base64, json, os, plistlib, re, shutil, struct, subprocess, sys, tempfile, zlib
from pathlib import Path
from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[2]
views = root/'LiveContainerSwiftUI/Views'
swift = (views/'BloomBox/BloomBoxGuestShortcut.swift').read_text()
host = (views/'AppList/LCAppListView.swift').read_text()
adapter = (views/'BloomBoxAdapters/BloomBoxGuestShortcutAdapter.swift').read_text()
html = Path(sys.argv[1]).read_text()
scripts = re.findall(r'<script>(.*?)</script>', html, re.S)
assert len(scripts)==2
page = 'https://adrifog.github.io/Bloombox-iOS-Installer/shortcut/index.html'
uid = '01234567-89AB-4CDE-8012-0123456789AB'
schemes = {s for d in plistlib.loads((root/'LiveContainer/Info.plist').read_bytes())['CFBundleURLTypes']
           for s in d['CFBundleURLSchemes']}
assert schemes == {'livecontainer','bloombox'}
assert page in swift and page in html
assert 'BBShortcutGuide(target: target)' in host and 'target.resolve(sharedModel.apps)' in host
assert 'launchFromLiveBoard(app)' in host and 'if #available(iOS 17.0, *)' in swift
assert 'if let shortcut = app.shortcut' in (views/'BloomBox/BloomBoxMinimalView.swift').read_text()
assert 'if let shortcut, BBGuestShortcut.eligible(app)' in (views/'BloomBox/BloomBoxHomeScreen.swift').read_text()
assert all(t in adapter for t in ['!app.uiIsHidden','profile == BloomBoxProfileStore.active.id',
                                  'matches.count == 1','fileExists(atPath:'])
assert 'shortcuts://create-shortcut' in swift and 'SFSafariViewController(url: url)' in swift
assert 'innerHTML' not in html and 'location.assign(' in html and 'TikTok' not in html

def b64(data):
    return base64.urlsafe_b64encode(data).decode().rstrip('=')

def png(side, rgb):
    def chunk(tag, data):
        return struct.pack('>I',len(data))+tag+data+struct.pack('>I',zlib.crc32(tag+data))
    return (b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',side,side,8,2,0,0,0))+
            chunk(b'IDAT',zlib.compress((b'\0'+rgb*side)*side))+chunk(b'IEND',b''))

red, blue = png(32,b'\xf1\x22\x33'),png(96,b'\x10\x10\xcc')
def url(name='Prueba', icon=red, scheme='livecontainer', lang='es', key=uid):
    return page+'#'+'.'.join(['1',scheme,key,lang,b64(name.encode()),b64(icon)])

if shutil.which('swift'):
    source = 'import Foundation\n'+swift[swift.index('enum BBPreShortcut'):swift.index('// Render only pixels')]+'}\n'
    source += f'let link = URL(string:"livecontainer://bb-guest/{uid}")!\n'
    source += f'let data = Data(base64Encoded:"{base64.b64encode(red).decode()}")!\n'
    source += 'print(BBPreShortcut.url(link:link,name:"Prueba",png:data,language:"es")!.absoluteString)\n'
    source += 'precondition(BBPreShortcut.title("../test") == "BloomBox")\n'
    source += 'precondition(BBPreShortcut.url(link:link,name:"Test",png:Data(count:5601),language:"en") == nil)\n'
    for bad in ['file://bb-guest/', 'bloombox://other/', 'bloombox://bb-guest/x/']:
        source += f'precondition(BBPreShortcut.url(link:URL(string:"{bad}{uid}")!,name:"Test",png:nil,language:"en") == nil)\n'
    with tempfile.TemporaryDirectory() as tmp:
        file=Path(tmp)/'main.swift'
        file.write_text(source)
        assert subprocess.check_output(['swift',str(file)],text=True).strip()==url()
    print('Swift encoder PASS')
else:
    print('SKIP Swift encoder (swift unavailable)')

# Run the actual document scripts in a restricted DOM fixture with a recording location.
mock = r"""
const vm=require("node:vm"),assert=require("node:assert/strict");
const {scripts,url,target}=JSON.parse(require("fs").readFileSync(0,"utf8"));
for(const installed of [true,false]) for(const hidden of [true,false]) for(const valid of [true,false]){
 const log=[],handlers={},buttons={};
 const el={style:{setProperty(){}},dataset:{},classList:{toggle(){}},setAttribute(){},removeAttribute(){},appendChild(){},replaceChildren(){},addEventListener(){}};
 const open={...el,addEventListener:(key,cb)=>buttons[key]=cb};
 function on(key,cb){(handlers[key]??=[]).push(cb)}
 const emit=key=>(handlers[key]||[]).forEach(f=>f({}));
 const doc={head:el,documentElement:el,getElementById:id=>id==="open"?open:el,
   createElement:()=>({...el,getContext:()=>({fillRect(){},fillText(){}}),toDataURL:()=>"data:"}),
   querySelector:()=>el,querySelectorAll:()=>[],addEventListener:on,hidden,visibilityState:hidden?"hidden":"visible"};
 const env={TextDecoder,Uint8Array,DataView,atob,btoa,Image:class{decode(){return {then:ok=>ok()}}},document:doc,window:{addEventListener:on},
   navigator:{standalone:installed,language:"en"},location:{href:valid?url:url+".x",assign:x=>{log.push(x);throw Error()}},
   matchMedia:()=>({matches:false,addEventListener(){}}),clearTimeout(){},setTimeout(){}};
 vm.runInNewContext(scripts.join("\n"),env);
 assert.equal(log.length,Number(installed&&valid&&!hidden));
 doc.hidden=false;doc.visibilityState="visible";
 for(let i=0;i<4;i++){emit("visibilitychange");emit("pageshow")}
 buttons.click({isTrusted:false});
 assert.deepEqual(log,installed&&valid?[target]:[]);
 buttons.click({isTrusted:true});
 assert.deepEqual(log,installed&&valid?[target,target]:[]);
 emit("hashchange");buttons.click({isTrusted:true});
 assert.equal(log.length,installed&&valid?2:0);
}
"""
subprocess.run(['node','-e',mock],input=json.dumps(dict(scripts=scripts,url=url(),target='livecontainer://bb-guest/'+uid)),text=True,check=True)
print('Visibility, denial, explicit fallback and single attempt PASS')

with sync_playwright() as pw:
    b=pw.chromium.launch(executable_path=os.getenv('CHROMIUM'))
    p=b.new_page(is_mobile=True,has_touch=True,reduced_motion='reduce')
    errors=[]
    p.on('pageerror',lambda e:errors.append(str(e)))
    p.on('console',lambda m:errors.append(m.text) if m.type=='error' else None)
    def serve(route):
        if route.request.url.split('#')[0]!=page or route.request.resource_type!='document':
            errors.append(route.request.url)
            route.abort()
        else:
            route.fulfill(status=200,content_type='text/html; charset=utf-8',body=html)
    p.route('**/*',serve)
    p.clock.install()
    for name,icon,lang,scheme,key in [('Prueba',red,'es','livecontainer',uid),('Uma ação',blue,'pt-BR','bloombox','A'+uid[1:]),('W'*24,b'','en','livecontainer',uid)]:
        p.goto('about:blank')
        p.goto(url(name,icon,scheme,lang,key))
        p.locator(".card").wait_for(state="visible",timeout=2500)
        assert not errors,errors
        assert p.title()==name and p.locator('h1').inner_text()==name and p.locator('#open').is_hidden()
        assert p.locator('html').get_attribute('lang')==lang
        assert p.locator('#appTitle').get_attribute('content')==name
        assert p.evaluate('shortcut.target')==scheme+'://bb-guest/'+key
        src=p.locator('link[rel=apple-touch-icon]').get_attribute('href')
        assert src.startswith('data:image/png;base64,') and (not icon or base64.b64decode(src.split(',')[1])==icon)
        assert p.evaluate("document.querySelector('.app-icon img').naturalWidth")>0
        p.clock.fast_forward(10000)
        assert p.evaluate('current===0 && document.getAnimations().length===0')
        p.keyboard.press('Tab')
        assert p.evaluate("document.activeElement.matches('button:focus-visible')")
        for w,h in [(393,852),(393,659),(320,568),(375,667)]:
            p.set_viewport_size(dict(width=w,height=h))
            heights=[]
            for i in range(4):
                p.tap(f'[data-step="{i}"]')
                assert p.evaluate('current')==i
                heights.append(p.evaluate("""()=>{
                let d=document.querySelector('.demo').getBoundingClientRect(),root=document.documentElement;
                if(root.scrollWidth>innerWidth||root.scrollHeight>innerHeight)throw Error('overflow');
                for(let el of document.querySelectorAll('.panel:not([hidden]) :is(.ios-focus,.cue,.pointer)')){
                  let r=el.getBoundingClientRect();if(r.left<d.left||r.right>d.right||r.top<d.top||r.bottom>d.bottom)throw Error('clip')}
                return d.height}"""))
            assert len(set(heights))==1,(w,h,lang,heights)
    bad=[url(key=uid.lower()),url(key=uid+'?x'),url(scheme='https'),url(scheme='bloombox://evil/'),
         url(lang='fr'),url(name='<svg onload=alert(1)>'),url(name='a\u202Eb'),url(name='a'*97),
         url(name='name@example.org'),url(icon=red[:-1]),url(icon=blue+b'x'),url(icon=png(120,b'abc')),
         url(icon=b'a'*5601),url(icon=b'not png'),url().replace('#1.','#2.'),url()+'.extra',
         url().replace('#','?x#'),url().replace('github.io','github.io.evil'),url()+'=' ,page]
    assert p.evaluate('xs=>xs.every(x=>parseShortcut(x)===null)',bad)
    broken = png(32,b'abc')
    off = broken.index(b'IDAT')
    end = off+4+int.from_bytes(broken[off-4:off],'big')
    stream = broken[off:off+4]+bytes(end-off-4)
    broken = broken[:off]+stream+struct.pack('>I',zlib.crc32(stream))+broken[end+4:]
    p.goto('about:blank')
    p.goto(url(icon=broken))
    p.wait_for_function('checked',timeout=2500)
    assert p.locator('.card').is_hidden() and p.locator('#open').is_hidden()
    p.goto('about:blank')
    p.goto(url())
    p.emulate_media(reduced_motion='no-preference')
    p.reload()
    p.locator(".card").wait_for(state="visible",timeout=2500)
    for i in [1,2,3,3]:
        p.clock.fast_forward(3050)
        assert p.evaluate('current')==i
    p.tap('#prev')
    p.clock.fast_forward(6000)
    assert p.evaluate('current')==2
    p.evaluate('location.hash="invalid"')
    p.locator('.card').wait_for(state='hidden')
    assert p.locator('#open').is_hidden() and p.title()=='BloomBox'
    assert not errors,errors
    b.close()
print('Browser guide, mobile geometry, dynamic icons, privacy and invalid inputs PASS')
