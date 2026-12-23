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
article.card{margin:8px 0}
article h2{font-size:17px;margin:0}
.unit{font-size:14px;color:#48617a;font-weight:500;white-space:nowrap}
.band{display:grid;grid-template-columns:1fr 1.25fr 1fr;gap:4px;text-align:center;font-variant-numeric:tabular-nums;margin:9px 0 2px}
.band div{padding:7px 0;border-radius:8px;background:#e6efff;color:#17467e;font-weight:700;font-size:clamp(14px,4vw,18px)}
.band div:nth-child(2){background:#def5ed;color:#115746}
.band div:last-child{background:#fff0dc;color:#834105}
.band span{display:block;font-size:13px;font-weight:550}
summary{font-size:14px;color:#1454a3}
details p{font-size:15px}
</style>
<main><span class="tag">Quick reference</span><h1>Bloodwork Learn</h1>
<p class="muted">Cornell reference intervals. Both endpoints count as normal. Labs and analyzers vary, so use the ranges and units on your patient’s report.</p>
<nav aria-label="Reference filters">
<div class="row" role="group" aria-label="Species"><button id="dog" aria-pressed="true">Dog</button><button id="cat" aria-pressed="false">Cat</button></div>
<div class="row" role="group" aria-label="Panel"><button id="all" aria-pressed="true">All tests</button><button id="cbc" aria-pressed="false">CBC</button><button id="chem" aria-pressed="false">Chemistry</button></div>
</nav>
<div id="list"></div>
<p class="warning">A normal result alone does not rule out disease. Low and high describe the range, not how serious a condition is. Review the full panel and clinical signs with a veterinarian.</p>
<details class="card"><summary>Reference sources</summary>Cornell: <a href="https://www.vet.cornell.edu/animal-health-diagnostic-center/laboratories/clinical-pathology/reference-intervals/hematology-advia-2120" target="_blank" rel="noopener">Hematology (Advia 2120)</a> · <a href="https://www.vet.cornell.edu/animal-health-diagnostic-center/laboratories/clinical-pathology/reference-intervals/chemistry-cobas" target="_blank" rel="noopener">Serum chemistry (Cobas)</a> · <a href="https://eclinpath.com/chemistry/chemistry-quick-guide/" target="_blank" rel="noopener">eClinPath</a></details></main>
<script type="module">
export const tests=[
['HCT','Hematocrit','%',41,58,31,48,'Share of blood volume occupied by red cells.','Anemia or dilution. Check reticulocytes and recent fluids.','Dehydration can concentrate blood. Persistent elevation can reflect excess red cells.'],
['RBC','Red blood cells','million/µL',5.7,8.5,6.9,10.1,'Number of circulating red cells.','Loss, destruction or reduced production of red cells.','Often concentration from fluid loss. Compare with hematocrit and protein.'],
['Hgb','Hemoglobin','g/dL',14.1,20.1,10.9,15.7,'Oxygen-carrying protein in red cells.','May indicate anemia and reduced oxygen-carrying capacity.','May reflect dehydration. Check sample quality if it disagrees with HCT.'],
['WBC','White blood cells','thousand/µL',5.7,14.2,5.1,16.2,'Total immune cell count. Check the differential to see which cells changed.','Severe inflammation or decreased marrow production can reduce the count.','Inflammation, stress or steroid effects can raise it. This alone does not prove infection.'],
['NEU','Neutrophils','thousand/µL',2.7,9.4,2.3,11.6,'White cells that respond quickly to inflammation. Use absolute counts.','Consumption during severe inflammation or reduced production.','Inflammation or stress. Look for bands and toxic changes on a smear.'],
['PLT','Platelets','thousand/µL',186,545,195,624,'Cell fragments that help stop bleeding.','Check the smear for clumps, especially in cats. A true decrease can increase bleeding risk.','Can be a reaction to inflammation or iron deficiency.'],
['GLU','Glucose','mg/dL',68,104,71,182,'Blood sugar at collection.','Insulin excess, severe illness or delayed sample separation. Weakness or seizures need urgent assessment.','Stress, especially in cats, or diabetes. Review persistence, clinical signs and urine glucose.'],
['BUN','Blood urea nitrogen','mg/dL',9,26,17,35,'Nitrogen waste from protein breakdown.','Reduced protein intake, dilution or decreased liver production.','Dehydration, reduced filtration or gastrointestinal bleeding. Compare with creatinine and urine concentration.'],
['CREA','Creatinine','mg/dL',.6,1.4,.8,2.1,'Muscle waste cleared by the kidneys.','Low muscle mass can lower this value and mask reduced filtration.','Reduced filtration, dehydration or urinary obstruction. Check hydration, urine findings and trends.'],
['ALT','Alanine aminotransferase','U/L',17,95,28,109,'An enzyme associated with liver cell injury. It does not measure liver function directly.','Usually of little significance by itself.','Can reflect liver cell injury. Review other enzymes, bilirubin and medications.'],
['ALP','Alkaline phosphatase','U/L',7,115,11,49,'An enzyme associated with bile flow and bone activity.','Usually of little significance alone.','Reduced bile flow, growing bone or steroid effects in dogs. Even modest increases can matter in cats.'],
['TP','Total protein','g/dL',5.5,7.2,6.6,8.4,'Albumin plus globulins in serum.','Protein loss, decreased synthesis or dilution.','Dehydration or increased globulins. Check albumin and globulins separately.'],
['ALB','Albumin','g/dL',3.2,4.1,3.2,4.3,'Liver-made protein that helps keep fluid inside vessels.','Loss through kidneys or gut, inflammation or impaired liver synthesis.','Most often reflects water loss.'],
['Na','Sodium','mEq/L',143,150,149,158,'Reflects water balance relative to sodium.','Excess water relative to sodium or sodium loss. Review fluids and GI losses.','Water deficit or excess sodium. Review water access and losses.'],
['K','Potassium','mEq/L',4.1,5.4,3.8,5.5,'Supports normal muscle and cardiac electrical activity.','Urinary or GI losses can cause weakness.','Reduced urinary excretion or obstruction; check for sample artifacts. Marked changes can affect heart rhythm.'],
['Ca','Total calcium','mg/dL',9.4,11.1,9,11.3,'Includes calcium bound to protein and free calcium.','Low albumin can reduce total calcium even when ionized calcium is normal.','Can occur with malignancy or parathyroid disease. Confirm with ionized calcium.'],
['PHOS','Phosphorus / phosphate','mg/dL',2.7,5.4,2.6,5.5,'A mineral involved in cell energy and bone.','Can follow insulin treatment or refeeding.','Reduced kidney clearance or growth in young animals. Interpret with age and calcium.']
];
export function reference(row,species){
 const i=species==='cat'?5:3;
 const lo=row[i],hi=row[i+1];
 return ['< '+lo,lo+'–'+hi,'> '+hi];
}

const $=id=>document.getElementById(id);
let species='dog',panel='all';
function render(){
 const list=$('list');list.replaceChildren();
 for(const [key,title,rows] of [['cbc','Complete blood count',tests.slice(0,6)],['chem','Serum chemistry',tests.slice(6)]]){
  if(panel!=='all'&&key!==panel)continue;
  const heading=document.createElement('h2');
  heading.className='tag';heading.textContent=(species==='dog'?'Dog':'Cat')+' · '+title;list.append(heading);
  for(const row of rows){
   const [code,name,unit,,,,,purpose,low,high]=row;
   const [a,b,c]=reference(row,species);
   const card=document.createElement('article');card.className='card';
   card.innerHTML=`<h2>${code} · ${name} <span class="unit">(${unit})</span></h2>
    <div class="band"><div><span>Low</span>${a}</div><div><span>Normal</span>${b}</div><div><span>High</span>${c}</div></div>
    <details><summary>What does ${code} mean?</summary><p>${purpose}</p><p><strong>Low:</strong> ${low}</p><p><strong>High:</strong> ${high}</p></details>`;
   list.append(card)
  }
 }
}
for(const group of [['dog','cat'],['all','cbc','chem']])for(const id of group)$(id).onclick=()=>{
 if(group[0]==='dog')species=id;else panel=id;
 for(const key of group)$(key).setAttribute('aria-pressed',String(key===id));
 render();window.scrollTo(0,0)
};
render()
</script></html>
"""#
}
