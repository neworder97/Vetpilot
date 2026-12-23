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
