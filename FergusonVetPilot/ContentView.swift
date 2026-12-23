import SwiftUI
import WebKit

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @EnvironmentObject private var workspace: WorkspaceStore
    @EnvironmentObject private var sync: VetPilotSyncController
    @EnvironmentObject private var account: VetPilotAccount
    private var clinicStore: ClinicStore { sync.clinic }
    private var cytology: ClinicStore { sync.cytology }
    @State private var counting = false
    @State private var settings = false

    var body: some View {
        VStack(spacing: 0) {
            BrandHeader { settings = true }
            WorkspaceQuickBar(clinic: clinicStore, cytology: cytology, medications: sync.medications)
            Button { counting = true } label: {
                Label("Pill Counter", systemImage: "pills.fill").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            }.foregroundStyle(AppTheme.blue).background(Color.blue.opacity(0.06))
            .sheet(isPresented: $counting) {
                NavigationStack {
                    ClinicWebTool(page: "pills").navigationTitle("Pill Counter").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { counting = false } } }
                }
            }
            TabView(selection: $tab) {
                DoseView(customStore: sync.medications).id(account.userID)
                    .tag(0)
                    .tabItem { Label("Dose", systemImage: "cross.case.fill") }

                MyClinicView(store: clinicStore, onSync: { Task { await clinicStore.sync(account: account) } }, onAccount: { settings = true }).id(account.userID)
                    .tag(1)
                    .tabItem { Label("My Clinic", systemImage: "list.clipboard.fill") }

                BreedView()
                    .tag(2)
                    .tabItem { Label("Breeds", systemImage: "pawprint.fill") }

                NutritionView()
                    .tag(3)
                    .tabItem { Label("Nutrition", systemImage: "scalemass.fill") }

                LabworkView()
                    .tag(4)
                    .tabItem { Label("Labwork", systemImage: "testtube.2") }

                CytologyLibraryView(store: cytology, onSync: { Task { await sync.syncCytology() } }, onAccount: { settings = true }).id(account.userID)
                    .tag(5)
                    .tabItem { Label("Cytology", systemImage: "photo.on.rectangle.angled") }

                NavigationStack { RatingsReviewsView(account: account, onAccount: { settings = true }) }.id(account.userID)
                    .tag(6).tabItem { Label("Reviews", systemImage: "star.bubble") }
                NavigationStack { VetPilotAboutView() }
                    .tag(7).tabItem { Label("About", systemImage: "info.circle") }
                NavigationStack { VetPilotSourcesView() }
                    .tag(8).tabItem { Label("Sources", systemImage: "books.vertical") }
                ClinicWebTool(page: "blood")
                    .tag(9).tabItem { Label("Bloodwork Learn", systemImage: "drop.fill") }
            }
        }
        .environmentObject(workspace)
        .onChange(of: workspace.request?.id) { _, _ in
            guard let request = workspace.request else { return }
            tab = ["Medication":0,"My Clinic":1,"Breed":2,"Lab":4,"Cytology":5][request.target.kind] ?? tab
        }
        .background(Color.white)
        .sheet(isPresented: $settings) { AccountSettingsView(account: account, backgroundStatus: sync.backgroundStatus, onSync: { Task { await sync.syncAll() } }) }
        .task(id: account.userID) {
            workspace.switchAccount(account.userID)
            clinicStore.switchAccount(account.userID); cytology.switchAccount(account.userID); sync.medications.switchAccount(account.userID)
            sync.scheduleBackgroundRefresh()
            while !Task.isCancelled {
                if scenePhase == .active { await sync.syncAll() }
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { break }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { sync.scheduleBackgroundRefresh(); Task { await sync.syncAll() } }
            if phase == .background { sync.syncWhenLeavingApp() }
        }
        .onOpenURL { url in
            guard url.isFileURL || url.scheme != "vetpilot" else { return }
            tab = 1
            clinicStore.prepareImport(url)
        }
    }
}

private struct BrandHeader: View {
    let settings: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            ShepherdLogo(size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("VetPilot")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Text("Veterinary clinical support")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
            }
            Spacer()
            Button(action: settings) { Image(systemName: "gearshape.fill").foregroundStyle(.white).padding(8) }
                .accessibilityLabel("Settings").accessibilityIdentifier("app.settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.blue)
    }
}

private struct ClinicWebTool: UIViewRepresentable {
    let page: String
    class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if navigationAction.request.url?.absoluteString == "about:blank" { decisionHandler(.allow); return }
            guard let url = navigationAction.request.url, url.scheme == "https" else { decisionHandler(.cancel); return }
            if url.host == "vetpilotapp.org" && url.path.hasPrefix("/learn/") { decisionHandler(.allow); return }
            if navigationAction.navigationType == .linkActivated { UIApplication.shared.open(url) }
            decisionHandler(.cancel)
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let b = UIButton(type: .system)
            b.setTitle("Check internet connection • Retry", for: .normal)
            b.frame = webView.bounds
            b.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            b.addAction(UIAction { [weak b, weak webView] _ in b?.removeFromSuperview(); webView?.reload() }, for: .touchUpInside)
            webView.addSubview(b)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        if page == "pills" {
            view.loadHTMLString(Self.counterHTML, baseURL: URL(string: "https://vetpilotapp.org/learn/"))
        } else if page == "blood" {
            view.loadHTMLString(Self.bloodReference, baseURL: URL(string: "https://vetpilotapp.org/learn/"))
        } else {
            view.load(URLRequest(url: URL(string: "https://vetpilotapp.org/learn/\(page).html")!))
        }
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { view.pauseAllMediaPlayback(); view.stopLoading() }
}

private extension ClinicWebTool {
    static let counterHTML = #"""
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Pill Counter</title><style>*{box-sizing:border-box}body{margin:0;background:#f2f6fb;font:16px/1.5 system-ui,sans-serif;color:#142f50}main{max-width:940px;margin:auto;padding:16px}h1,h2,p{margin:0 0 10px}h1{font-size:26px;letter-spacing:-.7px}h2{font-size:19px}button,input,select,.btn{font:inherit;min-height:44px;border:1px solid #bdcede;border-radius:10px;background:white;color:#154e92;padding:9px 14px;max-width:100%;min-width:0}button,.btn{font-weight:650;cursor:pointer}button[aria-pressed=true],.primary{color:white;background:#1454a3;border-color:#1454a3}button:disabled{opacity:.5;cursor:default}a{color:#1454a3}small,.muted{color:#4a647c;font-size:14px}.row{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin:10px 0}.card{background:white;border:1px solid #dae5f0;border-radius:14px;padding:16px;margin:12px 0}.warning{border-left:4px solid #bd7411;background:#fff5df;color:#704109;padding:10px 12px;border-radius:6px;font-size:14px}.tag{font-size:12px;font-weight:750;letter-spacing:1px;color:#126663;text-transform:uppercase}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,245px),1fr));gap:10px}label{font-size:14px;font-weight:600}input,select{display:block;font-size:16px;width:100%;margin-top:4px;color:#142f50}summary{cursor:pointer;font-weight:650;padding:8px 0}[hidden]{display:none!important}button:focus-visible,.btn:focus-within{outline:3px solid #198577}strong{font-weight:700}@media(max-width:500px){main{padding:10px}.card{padding:12px}button,.btn{font-size:14px;padding:9px 10px}}
</style>
<style>canvas{width:100%;display:block;border-radius:10px;background:#102c46;touch-action:manipulation;cursor:crosshair}#tray{position:relative;max-width:700px;margin:auto}#empty{padding:38px 14px;text-align:center;background:#102d4d;color:#fff;border-radius:12px}#count{font-size:34px;font-variant-numeric:tabular-nums}#target{width:105px}.row label{flex:none}#compare{font-weight:650;color:#1454a3}#history img{width:100%;max-width:440px}.btn input{position:absolute;width:1px;height:1px;opacity:0}#status{font-size:15px}</style>
<main><span class="tag">On-device · Beta</span><h1>Pill Counter</h1>
<p>Spread one type of pill in a single layer on a plain, contrasting tray. Leave gaps and a clear border. Hold the camera straight above it in even light.</p>
<div class="warning">Estimate only. Check every dot and independently count by hand before dispensing. This tool cannot identify drugs or see hidden pills.</div>
<div class="card">
<div class="row"><button class="primary" id="start">Live camera</button><label class="btn">Choose photo<input type="file" accept="image/*" id="photo"></label><button id="clear" hidden>Clear</button></div>
<div class="row" style="justify-content:space-between"><div><small id="mode">Estimated pills</small><div id="count">—</div></div><label>Target (optional)<input id="target" type="number" min="1" step="1" placeholder="e.g. 30"></label><span id="compare"></span></div>
<video muted playsinline hidden></video><div id="tray"><div id="empty">Start the camera or choose a tray photo.<br>Each detected pill gets a numbered dot.</div><canvas hidden aria-label="Marked tray. Freeze to add or remove dots."></canvas></div>
<div class="row"><button id="freeze" class="primary" hidden>Freeze &amp; review</button></div>
<p id="status" role="status"></p>
<div id="controls" hidden><label>Detection threshold<input type="range" id="threshold" min="15" max="130" value="45"></label><small>Lower for faint edges, raise for shadows. Changing this resets manual edits.</small></div>
<div id="edit" hidden><p>Tap a missed pill to add a dot. Tap a dot to remove it. Pinch to zoom.</p><div class="row"><button id="undo">Undo</button><button id="reset">Detect again</button><button id="save">Save marked photo</button></div></div></div>
<details class="card"><summary>Recent marked photos</summary><small>Only photos you save appear here. Stored in this open session only; leaving the counter clears them. Keep patient labels out of view.</small><div id="history"></div></details></main>
<script type="module">
// Estimate the tray colour from a border strip. Compare two thresholds to flag unstable scenes.
export function detect({width:w,height:h,data:d},sensitivity=45){
 const n=w*h, border=[[],[],[]], edge=Math.max(2,Math.floor(Math.min(w,h)*.04));
 for(let y=0;y<h;y+=3)for(let x=0;x<w;x+=3)if(x<edge||x>=w-edge||y<edge||y>=h-edge)
  for(let c=0;c<3;c++)border[c].push(d[(y*w+x)*4+c]);
 const median=a=>a.sort((a,b)=>a-b)[a.length>>1], bg=border.map(median);
 const diff=new Uint8Array(n);
 for(let i=0;i<n;i++){
  let j=i*4,r=d[j]-bg[0],g=d[j+1]-bg[1],b=d[j+2]-bg[2];
  diff[i]=Math.min(255,Math.sqrt((r*r+g*g+b*b)/3));
 }
 const min=Math.max(20,n*.00014), q=new Int32Array(n);
 function pass(t){
  const map=new Uint8Array(n);let dirty=0;
  for(let i=0;i<n;i++)if(diff[i]>=t)map[i]=1;
  // Reject isolated bright pixels, fill narrow scoring lines.
  const mask=new Uint8Array(n);
  for(let i=w+1;i<n-w-1;i++)if(i%w>0&&i%w<w-1)
    mask[i]=+(map[i]+map[i-1]+map[i+1]+map[i-w]+map[i+w]+map[i-w-1]+map[i-w+1]+map[i+w-1]+map[i+w+1]>=5);
  let marks=[];
  for(let i=0;i<n;i++)if(mask[i]){
   let a=0,b=1,sx=0,sy=0,left=w,right=0,top=h,bottom=0,perimeter=0;
   mask[i]=2;q[0]=i;
   while(a<b){
    let p=q[a++],x=p%w,y=Math.floor(p/w);sx+=x;sy+=y;
    left=Math.min(left,x);right=Math.max(right,x);top=Math.min(top,y);bottom=Math.max(bottom,y);
    for(let j of [p-1,p+1,p-w,p+w]){if(!mask[j])perimeter++;else if(mask[j]===1){mask[j]=2;q[b++]=j}}
   }
   if(b<min){if(b>=min*.3)dirty++;continue}
   let dx=right-left+1,dy=bottom-top+1;
   if(left<=1||right>=w-2||top<=1||bottom>=h-2||b>n*.22){dirty++;continue}
   // A pair of touching tablets may have a narrow waist, even if all areas match.
   let xx=0,xy=0,yy=0;
   const cx=sx/b,cy=sy/b;
   for(let k=0;k<b;k++){
    const x=q[k]%w-cx,y=Math.floor(q[k]/w)-cy;
    xx+=x*x;xy+=x*y;yy+=y*y;
   }
   const angle=.5*Math.atan2(2*xy,xx-yy),u=Math.cos(angle),v=Math.sin(angle);
   const scale=Math.sqrt((xx*u*u+2*xy*u*v+yy*v*v)/b);
   let middle=0,first=0,last=0;
   for(let k=0;k<b;k++){
    const z=((q[k]%w-cx)*u+(Math.floor(q[k]/w)-cy)*v)/scale;
    if(Math.abs(z)<.32)middle++;
    if(Math.abs(z-.85)<.32)first++;
    if(Math.abs(z+.85)<.32)last++;
   }
   const suspect=4*Math.PI*Math.sqrt(xx*yy-xy*xy)>1.018*b*b||middle<.85*Math.min(first,last)||b/(dx*dy)<.43||Math.max(dx/dy,dy/dx)>3.7||perimeter*perimeter/b>37;
   marks.push({x:sx/b,y:sy/b,area:b,suspect});
   if(marks.length>500)return {marks:[],dirty:1};
  }
  if(marks.length>1){
   const typical=median(marks.map(m=>m.area));
   for(let m of marks)if(m.area<typical*.59||m.area>typical*1.55)m.suspect=true;
  }
  return {marks,dirty};
 }
 const {marks,dirty}=pass(sensitivity),alt=pass(sensitivity+13);
 return {marks,uncertain:!!dirty||!marks.length||marks.some(m=>m.suspect)||alt.marks.length!==marks.length};
}

export function corrected(marks,x,y,radius){
 let best=radius*1.25,idx=-1;
 marks.forEach((p,i)=>{const dist=Math.hypot(p.x-x,p.y-y);if(dist<best){idx=i;best=dist}});
 return idx<0?[...marks,{x,y}]:marks.filter((_,i)=>i!==idx);
}

const $=id=>document.getElementById(id),video=document.querySelector('video'),out=document.querySelector('canvas'),ctx=out.getContext('2d'),raw=document.createElement('canvas'),c=raw.getContext('2d',{willReadFrequently:true});
let marks=[],stream=null,timer,epoch=0,has=false,uncertain=false,undo=[],recent=[],manual=false;
function stop(){epoch++;clearTimeout(timer);stream?.getTracks().forEach(t=>t.stop());stream=null;video.srcObject=null;$('freeze').hidden=true}
function reset(){stop();has=false;marks=[];manual=false;undo=[];out.hidden=true;$('empty').hidden=false;$('count').textContent='—';$('mode').textContent='Estimated pills';$('status').textContent='';$('compare').textContent='';for(const id of ['edit','clear','controls'])$(id).hidden=true;raw.width=out.width=1}
function compare(){const target=$('target').valueAsNumber,delta=marks.length-target;$('compare').textContent=!has||(!marks.length&&!manual)||!Number.isSafeInteger(target)||target<1?'':uncertain&&!manual?'Review image first':delta===0?'At target · verify':Math.abs(delta)+(delta>0?' over target':' short of target')}
function radius(){return Math.max(5,Math.min(out.width,out.height)*.018)}
function draw(){
 ctx.drawImage(raw,0,0);const r=radius();
 marks.forEach(({x,y,suspect},i)=>{ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);ctx.fillStyle=suspect?'#ad4500':'#004d83';ctx.fill();ctx.strokeStyle='white';ctx.lineWidth=1.5;ctx.stroke();ctx.fillStyle='white';ctx.font='bold '+r+'px system-ui';ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText(String(i+1),x,y,r*1.7)});
 $('count').textContent=marks.length||manual?marks.length:'—';$('mode').textContent=stream?'Live estimate':manual?'Edited count':'Photo estimate';compare();
 $('status').className=uncertain?'warning':'muted';$('status').textContent=uncertain?'Uncertain image. Check for touching pills, shadows, clipped edges or amber dots. Separate and recount.':stream?'Freeze the image to check each marker.':'Verify one dot per pill, then compare with a hand count.';
 $('edit').hidden=!!stream;$('undo').disabled=!undo.length;$('save').disabled=!marks.length;
}
function analyze(){if(!has)return;undo=[];manual=false;({marks,uncertain}=detect(c.getImageData(0,0,raw.width,raw.height),Number($('threshold').value)));draw()}
function frame(img,w,h){
 const ratio=Math.min(1,960/Math.max(w,h));if(!(w>0&&h>0))throw Error();
 raw.width=out.width=Math.round(w*ratio);raw.height=out.height=Math.round(h*ratio);
 c.fillStyle='white';c.fillRect(0,0,raw.width,raw.height);c.drawImage(img,0,0,raw.width,raw.height);
 has=true;out.hidden=false;$('empty').hidden=true;$('clear').hidden=$('controls').hidden=false;analyze()
}
$('start').onclick=async()=>{reset();let key=epoch;$('status').textContent='Waiting for camera access…';$('clear').hidden=false;
 try{const s=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'},width:{ideal:1280}},audio:false});if(key!==epoch){s.getTracks().forEach(t=>t.stop());return}
 stream=s;video.srcObject=s;await video.play();if(key!==epoch)return;
 function tick(){if(key!==epoch)return;if(!s.active){reset();$('status').textContent='Camera stopped. Try again.';return}if(video.readyState>=2){frame(video,video.videoWidth,video.videoHeight);$('freeze').hidden=false}timer=setTimeout(tick,300)}tick()
 }catch{if(key===epoch){reset();$('status').textContent='Camera unavailable. Allow camera access or choose a saved photo.'}}};
$('photo').onchange=async e=>{let file=e.target.files[0];if(!file)return;reset();const key=epoch,url=URL.createObjectURL(file);e.target.value='';
 try{const img=new Image();img.src=url;await img.decode();if(key===epoch)frame(img,img.naturalWidth,img.naturalHeight)}catch{if(key===epoch)$('status').textContent='Cannot read this photo. Try a JPEG or PNG.'}finally{URL.revokeObjectURL(url)}};
$('clear').onclick=reset;$('freeze').onclick=()=>{stop();draw()};$('threshold').onchange=analyze;$('target').oninput=compare;$('reset').onclick=analyze;
out.onclick=e=>{if(stream||!has)return;const box=out.getBoundingClientRect(),x=(e.clientX-box.left)*out.width/box.width,y=(e.clientY-box.top)*out.height/box.height;
 undo.push(marks);if(undo.length>100)undo.shift();marks=corrected(marks,x,y,radius());manual=true;draw()};
$('undo').onclick=()=>{if(undo.length){marks=undo.pop();manual=undo.length>0;draw()}};
$('save').onclick=()=>{let p=document.createElement('div'),img=new Image(),a=document.createElement('a');img.src=out.toDataURL('image/jpeg',.92);img.alt=marks.length+' marked pills';a.href=img.src;a.download='VetPilot-count-'+marks.length+'.jpg';a.textContent='Download · '+marks.length+' dots · '+new Date().toLocaleTimeString();p.append(a,document.createElement('br'),img);$('history').prepend(p);$('history').parentElement.open=true;$('status').textContent='Saved in Recent marked photos for this session. Download there to keep a copy.';};
window.addEventListener('pagehide',stop);document.addEventListener('visibilitychange',()=>{if(document.hidden){stop();if(has)draw()}});
</script></html>

"""#
}

private extension ClinicWebTool {
    static let bloodReference = #"""
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Bloodwork Learn</title><style>*{box-sizing:border-box}body{margin:0;background:#f2f6fb;font:16px/1.5 system-ui,sans-serif;color:#142f50}main{max-width:940px;margin:auto;padding:16px}h1,h2,p{margin:0 0 10px}h1{font-size:26px;letter-spacing:-.7px}h2{font-size:19px}button,input,select,.btn{font:inherit;min-height:44px;border:1px solid #bdcede;border-radius:10px;background:white;color:#154e92;padding:9px 14px;max-width:100%;min-width:0}button,.btn{font-weight:650;cursor:pointer}button[aria-pressed=true],.primary{color:white;background:#1454a3;border-color:#1454a3}button:disabled{opacity:.5;cursor:default}a{color:#1454a3}small,.muted{color:#4a647c;font-size:14px}.row{display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin:10px 0}.card{background:white;border:1px solid #dae5f0;border-radius:14px;padding:16px;margin:12px 0}.warning{border-left:4px solid #bd7411;background:#fff5df;color:#704109;padding:10px 12px;border-radius:6px;font-size:14px}.tag{font-size:12px;font-weight:750;letter-spacing:1px;color:#126663;text-transform:uppercase}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,245px),1fr));gap:10px}label{font-size:14px;font-weight:600}input,select{display:block;font-size:16px;width:100%;margin-top:4px;color:#142f50}summary{cursor:pointer;font-weight:650;padding:8px 0}[hidden]{display:none!important}button:focus-visible,.btn:focus-within{outline:3px solid #198577}strong{font-weight:700}@media(max-width:500px){main{padding:10px}.card{padding:12px}button,.btn{font-size:14px;padding:9px 10px}}
</style>
<style>
nav{position:sticky;top:0;background:#f2f6fb;padding:6px 0;z-index:1}
nav .row{margin:4px 0;gap:5px}
nav button{flex:1;padding:7px 4px;font-size:14px}
article.card{margin:7px 0;padding:6px 12px}
article summary{color:#142f50;font-size:16px}
article small{display:block;font-weight:400;font-size:12px}
article .band{font-size:14px;display:grid;letter-spacing:normal}
article .band strong{font-size:clamp(12px,3.4vw,16px);padding:6px 0}
article p{margin:6px 0 10px}
.marker{color:#116459;display:block;margin-top:5px}
@media(min-width:700px){article summary{display:grid;grid-template-columns:1fr 1fr;align-items:center;gap:16px}article summary:before{content:"";display:none}article summary .band{margin:0}}
nav .row button{min-width:0;flex:auto} @media(max-width:470px){nav .row:last-child{display:grid;grid-template-columns:1fr 1fr}}

article h2{font-size:17px;margin:0}
.unit{font-size:14px;color:#48617a;font-weight:500;white-space:nowrap}
.band{display:grid;grid-template-columns:1fr 1.25fr 1fr;gap:4px;text-align:center;font-variant-numeric:tabular-nums;margin:9px 0 2px}
.band strong{padding:7px 0;border-radius:8px;background:#e6efff;color:#17467e;font-weight:700;font-size:clamp(14px,4vw,18px)}
.band strong:nth-child(2){background:#def5ed;color:#115746}
.band strong:last-child{background:#fff0dc;color:#834105}
.band span{display:block;font-size:13px;font-weight:550}
summary{font-size:14px;color:#1454a3}
details p{font-size:15px}
</style>
<main><span class="tag">Quick reference</span><h1>Bloodwork Learn</h1>
<p class="muted">Adult reference examples. Match the lab, method and units on your report. A dash means there is no separate low range. Tap any row to learn more.</p>
<nav aria-label="Reference filters">
<div class="row" role="group" aria-label="Species"><button id="dog" aria-pressed="true">Dog</button><button id="cat" aria-pressed="false">Cat</button></div>
<div class="row" role="group" aria-label="Panel"><button id="all" aria-pressed="true">All tests</button><button id="cbc" aria-pressed="false">CBC</button><button id="chem" aria-pressed="false">Chemistry</button><button id="extra" aria-pressed="false">Indices &amp; heart</button></div>
</nav>
<details class="card"><summary>Which ranges are shown?</summary><p>Dog: IDEXX lab report example. Cat: IDEXX feline examples. Cornell supplies the white cell percentages, reticulocyte percentage, feline RDW and feline CK. Percentages use the automated differential. Check absolute counts first.</p><label><input type="checkbox" id="original" style="display:inline-block;width:auto;min-height:0"> Use the original Cornell intervals for the 17 original tests</label><p class="muted">Each row identifies its source. Ranges can differ across analyzers and age groups.</p></details>
<div id="list"></div>
<p class="warning">A normal result alone does not rule out disease. Low and high describe the range, not how serious a condition is. Review the full panel and clinical signs with a veterinarian.</p>
<details class="card"><summary>Reference sources</summary><p>Canine intervals: example IDEXX reference laboratory report, July 2026. <a href="https://www.idexx.com/files/wvc-gut-feeling-feline-chronic-enteropathy.pdf" target="_blank" rel="noopener">IDEXX feline examples</a> · <a href="https://www.idexx.com/media/filer_public/c4/69/c4697de6-a0e7-45c7-9870-ee26964b34b2/cardiopet-interpretive-criteria-feline.pdf" target="_blank" rel="noopener">Feline proBNP</a> · <a href="https://www.idexx.com/media/filer_public/26/89/26893bee-e598-479f-ba85-b0084b2ff542/cardiopet-interpretive-criteria-canine.pdf" target="_blank" rel="noopener">Canine proBNP</a></p>Cornell: <a href="https://www.vet.cornell.edu/animal-health-diagnostic-center/laboratories/clinical-pathology/reference-intervals/hematology-advia-2120" target="_blank" rel="noopener">Hematology (Advia 2120)</a> · <a href="https://www.vet.cornell.edu/animal-health-diagnostic-center/laboratories/clinical-pathology/reference-intervals/chemistry-cobas" target="_blank" rel="noopener">Serum chemistry (Cobas)</a> · <a href="https://eclinpath.com/chemistry/chemistry-quick-guide/" target="_blank" rel="noopener">eClinPath</a></details></main>
<script type="module">
export const tests=[
["RBC","Red blood cells","M/µL",5.84,8.95,7.12,11.46,"Number of circulating red cells.","Loss, destruction or reduced production of red cells.","Often concentration from fluid loss. Compare with hematocrit and protein."],
["HCT","Hematocrit","%",41,60,28.2,52.7,"Share of blood volume occupied by red cells.","Anemia or dilution. Check reticulocytes and recent fluids.","Dehydration can concentrate blood. Persistent elevation can reflect excess red cells."],
["Hgb","Hemoglobin","g/dL",14.6,21.7,10.3,16.2,"Oxygen-carrying protein in red cells.","May indicate anemia and reduced oxygen-carrying capacity.","May reflect dehydration. Check sample quality if it disagrees with HCT."],
["MCV","Mean cell volume","fL",62,76,39,56,"Average red cell size.","Small cells can occur with iron deficiency or a liver shunt.","Large immature cells can raise MCV during regeneration."],
["MCH","Mean cell hemoglobin","pg",22.1,26.7,12.6,16.5,"Amount of hemoglobin per red cell.","Small cells or reduced hemoglobin production. Compare MCV and MCHC.","Larger cells can carry more hemoglobin. Check MCV and sample quality."],
["MCHC","Mean cell hemoglobin concentration","g/dL",32.3,38,28.5,37.8,"Concentration of hemoglobin inside red cells.","Can fall with iron restriction or a rise in immature cells.","Often a measurement issue. Look for hemolysis or lipemia."],
["RDW","Red cell distribution width","%",10,19,13.2,17.5,"Variation in red cell size.","Uniform cell sizes. Usually unimportant by itself.","Mixed cell sizes can reflect regeneration or iron restriction. Check a smear."],
["RETIC %","Reticulocytes","%",0.2,1.5,0.1,0.7,"Fraction of red cells that are immature. The absolute count is more useful in anemia.","A weak response is possible if anemia has persisted long enough for marrow to respond.","Can reflect regeneration, but fewer mature red cells also raise this fraction."],
["RETIC","Reticulocytes","K/µL",21,140,3,50,"New red cells released by marrow. In cats, aggregate reticulocytes reflect recent production.","May be expected without anemia. With anemia, consider timing and marrow response.","Can indicate replacement of cells lost through bleeding or destruction."],
["RETIC-HGB","Reticulocyte hemoglobin","pg",23.8,28.3,15.3,22.9,"Hemoglobin in newly produced red cells.","Limited iron availability, including during inflammation.","Interpret with cell size and the full red cell profile. It does not establish iron excess."],
["WBC","White blood cells","K/µL",5.8,16.2,3.9,19,"Total immune cell count. Check the differential to see which cells changed.","Severe inflammation or decreased marrow production can reduce the count.","Inflammation, stress or steroid effects can raise it. This alone does not prove infection."],
["NEU %","Neutrophils","%",43,80,25,77,"Share of white cells that are neutrophils. Compare the absolute NEU count and total WBC.","Other cell types may have increased. A smaller share does not prove a low count.","Other cell types may have decreased. A larger share does not prove an increased count."],
["LYM %","Lymphocytes","%",14,45,14,61,"Share of white cells that are lymphocytes. Compare the absolute LYM count and total WBC.","Other cell types may have increased. A smaller share does not prove a low count.","Other cell types may have decreased. A larger share does not prove an increased count."],
["MONO %","Monocytes","%",2,9,1,5,"Share of white cells that are monocytes. Compare the absolute MONO count and total WBC.","Other cell types may have increased. A smaller share does not prove a low count.","Other cell types may have decreased. A larger share does not prove an increased count."],
["EOS %","Eosinophils","%",1,18,2,23,"Share of white cells that are eosinophils. Compare the absolute EOS count and total WBC.","Other cell types may have increased. A smaller share does not prove a low count.","Other cell types may have decreased. A larger share does not prove an increased count."],
["BASO %","Basophils","%",0.1,1.1,0,0.8,"Share of white cells that are basophils. Compare the absolute BASO count and total WBC.","Other cell types may have increased. A smaller share does not prove a low count.","Other cell types may have decreased. A larger share does not prove an increased count."],
["NEU","Neutrophils","K/µL",3.004,9.741,2.62,15.17,"White cells that respond quickly to inflammation. Use absolute counts.","Consumption during severe inflammation or reduced production.","Inflammation or stress. Look for bands and toxic changes on a smear."],
["LYM","Lymphocytes","K/µL",0.98,4.2,0.85,5.85,"Cells involved in immune memory and antibody responses.","Stress, corticosteroids or lymph loss.","Excitement, immune stimulation or a persistent lymphoid disorder."],
["MONO","Monocytes","K/µL",0.145,0.736,0.04,0.53,"Cells that enter tissues to clear debris.","Often not meaningful in isolation.","Inflammation, tissue injury or steroid effects, particularly in dogs."],
["EOS","Eosinophils","K/µL",0.141,1.927,0.09,2.18,"Cells involved in allergic responses and defense against some parasites.","Often seen with stress or corticosteroids.","Consider parasites, allergies or eosinophilic inflammation."],
["BASO","Basophils","K/µL",0,0.1,0,0.1,"Rare cells that release inflammatory mediators.","Zero can be normal.","Can accompany eosinophilia, allergy or parasitic disease. Confirm on a smear."],
["PLT","Platelets","K/µL",120,412,155,641,"Cell fragments that help stop bleeding.","Check the smear for clumps, especially in cats. A true decrease can increase bleeding risk.","Can be a reaction to inflammation or iron deficiency."],
["GLU","Glucose","mg/dL",63,114,72,175,"Blood sugar at collection.","Insulin excess, severe illness or delayed sample separation. Weakness or seizures need urgent assessment.","Stress, especially in cats, or diabetes. Review persistence, clinical signs and urine glucose."],
["SDMA","IDEXX SDMA","µg/dL",0,14,0,14,"A marker of kidney filtration. Adult reference shown.","Usually not significant alone.","Can indicate reduced filtration even with normal creatinine. Review hydration, urinalysis and trends."],
["CREA","Creatinine","mg/dL",0.5,1.5,0.9,2.3,"Muscle waste cleared by the kidneys.","Low muscle mass can lower this value and mask reduced filtration.","Reduced filtration, dehydration or urinary obstruction. Check hydration, urine findings and trends."],
["BUN","Blood urea nitrogen","mg/dL",9,31,16,37,"Nitrogen waste from protein breakdown.","Reduced protein intake, dilution or decreased liver production.","Dehydration, reduced filtration or gastrointestinal bleeding. Compare with creatinine and urine concentration."],
["BUN:CREA","BUN : creatinine ratio","ratio",null,null,null,null,"Compares two waste products. These example reports do not assign a numeric interval. Compare BUN and creatinine separately, using matching units.","Relatively less urea or more creatinine. Check diet and muscle mass.","Relatively more urea or less creatinine. Consider hydration, GI bleeding and muscle mass."],
["PHOS","Phosphorus / phosphate","mg/dL",2.5,6.1,2.9,6.3,"A mineral involved in cell energy and bone.","Can follow insulin treatment or refeeding.","Reduced kidney clearance or growth in young animals. Interpret with age and calcium."],
["Ca","Total calcium","mg/dL",8.4,11.8,8.2,11.2,"Includes calcium bound to protein and free calcium.","Low albumin can reduce total calcium even when ionized calcium is normal.","Can occur with malignancy or parathyroid disease. Confirm with ionized calcium."],
["Na","Sodium","mmol/L",142,152,147,157,"Reflects water balance relative to sodium.","Excess water relative to sodium or sodium loss. Review fluids and GI losses.","Water deficit or excess sodium. Review water access and losses."],
["K","Potassium","mmol/L",4,5.4,3.7,5.2,"Supports normal muscle and cardiac electrical activity.","Urinary or GI losses can cause weakness.","Reduced urinary excretion or obstruction; check for sample artifacts. Marked changes can affect heart rhythm."],
["Na:K","Sodium : potassium ratio","ratio",28,37,29,42,"Compares sodium with potassium. Review both values individually.","Low sodium or high potassium. This can occur in hypoadrenocorticism but is not diagnostic.","High sodium or low potassium. Review water balance and losses."],
["Cl","Chloride","mmol/L",108,119,114,126,"An electrolyte involved in fluid and acid–base balance. Compare with sodium.","Can follow vomiting or loss of stomach fluid.","May accompany water loss, saline administration or bicarbonate loss."],
["TCO₂","Total CO₂ (bicarbonate)","mmol/L",13,27,12,22,"Mainly reflects bicarbonate. Interpret alongside chloride, anion gap and a blood gas.","Metabolic acidosis, compensation or sample exposure to air.","Metabolic alkalosis or compensation for retained carbon dioxide."],
["AG","Anion gap","mmol/L",11,26,12,25,"Calculated estimate of unmeasured ions. Formula varies by lab.","Low albumin or measurement variation.","Accumulation of acids such as lactate, ketones or retained kidney waste."],
["TP","Total protein","g/dL",5.5,7.5,6.3,8.8,"Albumin plus globulins in serum.","Protein loss, decreased synthesis or dilution.","Dehydration or increased globulins. Check albumin and globulins separately."],
["ALB","Albumin","g/dL",2.7,3.9,2.6,3.9,"Liver-made protein that helps keep fluid inside vessels.","Loss through kidneys or gut, inflammation or impaired liver synthesis.","Most often reflects water loss."],
["GLOB","Globulin","g/dL",2.4,4,3,5.9,"Group of proteins including antibodies. Usually calculated from total protein minus albumin.","Protein loss or reduced antibody levels.","Inflammation, immune stimulation, dehydration or some cancers."],
["A:G","Albumin : globulin ratio","ratio",0.7,1.5,0.5,1.2,"Shows how albumin compares with globulins.","Low albumin or increased globulins. Not specific to one disease.","Relatively low globulins or increased albumin. Check both components."],
["ALT","Alanine aminotransferase","U/L",18,121,27,158,"An enzyme associated with liver cell injury. It does not measure liver function directly.","Usually of little significance by itself.","Can reflect liver cell injury. Review other enzymes, bilirubin and medications."],
["AST","Aspartate aminotransferase","U/L",16,55,16,67,"An enzyme in liver and muscle. Compare with ALT and CK.","Usually not clinically important alone.","Liver or muscle injury. Hemolysis may also interfere."],
["ALP","Alkaline phosphatase","U/L",5,160,12,59,"An enzyme associated with bile flow and bone activity.","Usually of little significance alone.","Reduced bile flow, growing bone or steroid effects in dogs. Even modest increases can matter in cats."],
["GGT","Gamma-glutamyl transferase","U/L",0,13,0,6,"Enzyme associated with the biliary tract.","Zero can be within range.","May reflect impaired bile flow or biliary injury. Compare ALP and bilirubin."],
["TBIL","Total bilirubin","mg/dL",0,0.3,0,0.3,"Combined bilirubin from heme breakdown.","Low levels are expected.","Red cell destruction, impaired liver processing or reduced bile flow."],
["IBIL","Unconjugated bilirubin","mg/dL",0,0.2,0,0.2,"Indirect fraction before liver conjugation.","Low levels are expected.","Increased red cell breakdown or impaired liver uptake or conjugation."],
["DBIL","Conjugated bilirubin","mg/dL",0,0.1,0,0.2,"Direct fraction processed by the liver for excretion in bile.","Low levels are expected.","Impaired bile excretion or liver dysfunction. Fractions alone cannot locate a blockage."],
["CHOL","Cholesterol","mg/dL",131,345,91,305,"Blood lipid influenced by food, liver function and hormones.","Reduced absorption, protein-losing intestinal disease or reduced liver synthesis.","Can accompany endocrine disorders, bile retention or kidney protein loss."],
["AMYL","Amylase","U/L",337,1469,623,2239,"Enzyme that breaks down starch. Limited value alone for pancreatic disease.","Often nonspecific.","May increase with reduced kidney clearance or pancreatic disease. Not diagnostic of pancreatitis."],
["LIPA","Lipase","U/L",0,250,0,45,"Routine lipase activity, distinct from pancreatic lipase immunoreactivity (cPL or fPL). Use the same assay to compare results.","Usually not meaningful by itself.","Pancreatic or other disease. Interpret with clinical signs and appropriate pancreatic testing."],
["CK","Creatine kinase","U/L",10,200,74,386,"An enzyme released by injured muscle.","Usually not meaningful alone.","Muscle injury, strenuous exercise or an intramuscular injection. Compare with AST."],
["H-index","Hemolysis index","sample",null,null,null,null,"Estimates free hemoglobin from ruptured red cells in the sample. N means no significant hemolysis flagged.","N is a sample quality indicator, not a red cell count.","Higher grades may affect results. Check lab comments and whether a fresh sample is needed."],
["L-index","Lipemia index","sample",null,null,null,null,"Estimates turbidity from lipids. N means no significant lipemia flagged.","N does not measure cholesterol or triglycerides.","Turbidity can follow a meal or reflect lipid abnormalities. Consult the lab’s interference notes."],
["NT-proBNP","IDEXX proBNP","pmol/L",0,900,0,100,"Marker of heart muscle stretch. Screening thresholds are not a diagnosis of heart failure. Breathing difficulty warrants urgent assessment regardless of this value.","A low result does not exclude early heart disease.","Can indicate increased cardiac stress. Review kidney function and discuss cardiac imaging."]
];
const original={"HCT":[41,58,31,48],"RBC":[5.7,8.5,6.9,10.1],"Hgb":[14.1,20.1,10.9,15.7],"WBC":[5.7,14.2,5.1,16.2],"NEU":[2.7,9.4,2.3,11.6],"PLT":[186,545,195,624],"GLU":[68,104,71,182],"BUN":[9,26,17,35],"CREA":[0.6,1.4,0.8,2.1],"ALT":[17,95,28,109],"ALP":[7,115,11,49],"TP":[5.5,7.2,6.6,8.4],"ALB":[3.2,4.1,3.2,4.3],"Na":[143,150,149,158],"K":[4.1,5.4,3.8,5.5],"Ca":[9.4,11.1,9,11.3],"PHOS":[2.7,5.4,2.6,5.5]};
export function interval(row,species,cornell=false){
 const id=row[0],cat=species==='cat';
 const fallback=id.endsWith(' %')||(cat&&['RDW','CK'].includes(id));
 const useOriginal=cornell&&Object.hasOwn(original,id);
 const [lo,hi]=useOriginal?original[id].slice(cat?2:0):row.slice(cat?5:3);
 const source=useOriginal||fallback?'Cornell':cat?'IDEXX · feline example':'IDEXX · canine example';
 if(id==='NT-proBNP'&&cat)return {source:'IDEXX · feline screening',bands:['—','< 100','≥ 100']};
 if(lo===null)return {source,bands:null};
 return {source,bands:[lo===0?'—':'< '+lo,lo+'–'+hi,'> '+hi]};
}

const $=id=>document.getElementById(id);
let species='dog',panel='all';
function render(){
 const list=$('list');list.replaceChildren();
 for(const [key,title,rows] of [['cbc','Complete blood count',tests.slice(0,22)],['chem','Serum chemistry',tests.slice(22,50)],['extra','Sample quality & cardiac marker',tests.slice(50)]]){
  if(panel!=='all'&&key!==panel)continue;
  const heading=document.createElement('h2');
  heading.className='tag';heading.textContent=(species==='dog'?'Dog':'Cat')+' · '+title;list.append(heading);
  for(const row of rows){
   const [code,name,unit,,,,,purpose,low,high]=row;
   const {bands,source}=interval(row,species,$('original').checked);
   const sample=unit==='sample';
   const title=code==='NT-proBNP'?name+' ('+(species==='dog'?'Canine':'Feline')+')':name;
   const range=bands?'<span class="band">'+bands.map((v,i)=>'<strong><span>'+['Low','Normal','High'][i]+'</span>'+v+'</strong>').join('')+'</span>':'<span class="marker">'+(sample?'N · No significant sample issue flagged<br>+ grades · See lab comment':'No interval listed · Compare BUN and creatinine')+'</span>';
   const card=document.createElement('article');card.className='card';
   card.innerHTML=`<details><summary><span>${code} · ${title} <span class="unit">${['ratio','sample'].includes(unit)?'':'('+unit+')'}</span><small>${source} · Learn more</small></span>${range}</summary>
    <p>${purpose}</p><p><strong>${sample?'N':bands?'Low':'Lower ratio'}:</strong> ${low}</p><p><strong>${sample?'Flagged':bands?'High':'Higher ratio'}:</strong> ${high}</p></details>`;
   list.append(card)
  }
 }
}
for(const group of [['dog','cat'],['all','cbc','chem','extra']])for(const id of group)$(id).onclick=()=>{
 if(group[0]==='dog')species=id;else panel=id;
 for(const key of group)$(key).setAttribute('aria-pressed',String(key===id));
 render();window.scrollTo(0,0)
};
$('original').onchange=render;
render()
</script></html>
"""#
}
