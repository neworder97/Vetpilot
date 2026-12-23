package org.vetpilotapp.mobile;
import android.app.*;
import android.os.*;
import android.net.Uri;
import android.content.*;
import android.webkit.*;
import android.view.*;
import android.widget.*;
import android.print.*;
import java.io.*;
public class MainActivity extends Activity {
 static final String HOME="https://vetpilotapp.org/";
 PermissionRequest camera;
 boolean allowed(PermissionRequest r){return "https".equals(r.getOrigin().getScheme()) && "vetpilotapp.org".equals(r.getOrigin().getHost()) && (r.getOrigin().getPort()==-1||r.getOrigin().getPort()==443) && local(web.getUrl()) && java.util.Arrays.asList(r.getResources()).contains(PermissionRequest.RESOURCE_VIDEO_CAPTURE);}
 public void onRequestPermissionsResult(int n,String[] permissions,int[] results){
  super.onRequestPermissionsResult(n,permissions,results);
  if(n==10&&camera!=null){PermissionRequest r=camera;camera=null;
   if(results.length>0&&results[0]==0&&allowed(r))r.grant(new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE});else r.deny();}
 }
 WebView web, paper;
 ValueCallback<Uri[]> pick;
 byte[] pending;
 boolean local(String u){return u!=null && u.startsWith(HOME);}
 void outside(String u){try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(u)).addCategory(Intent.CATEGORY_BROWSABLE));}catch(Exception e){notice("No compatible app installed.");}}
 void notice(String s){Toast.makeText(this,s,Toast.LENGTH_LONG).show();}
 public void onCreate(Bundle state){
  super.onCreate(state);
  web=new WebView(this); setContentView(web);
  web.setOnApplyWindowInsetsListener((v,i)->{v.setPadding(i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop(),i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i;});
  WebSettings s=web.getSettings();s.setJavaScriptEnabled(true);s.setDomStorageEnabled(true);s.setAllowFileAccess(false);s.setAllowContentAccess(false);s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
  CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
  web.setWebViewClient(new WebViewClient(){
   public WebResourceResponse shouldInterceptRequest(WebView w,WebResourceRequest r){
    // Use the bundled guide for this release; newer website references remain available.
    if(r.getMethod().equals("GET") && r.getUrl().toString().equals(HOME+"learn/blood.html?v=66")){
     try{return new WebResourceResponse("text/html","UTF-8",getAssets().open("blood.html"));}
     catch(IOException unavailable){return null;}
    }
    return null;
   }
   public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest r){
    String u=r.getUrl().toString();if(local(u))return false;
    if(r.isForMainFrame()&&(u.startsWith("https://")||u.startsWith("mailto:")||u.startsWith("sms:")))outside(u);return true;
   }
   public void onReceivedError(WebView w,WebResourceRequest r,WebResourceError e){
    if(r.isForMainFrame()&&!isFinishing())new AlertDialog.Builder(MainActivity.this).setMessage("VetPilot needs a connection. Check your internet and try again.").setPositiveButton("Retry",(d,b)->web.loadUrl(HOME)).setNegativeButton("Close",(d,b)->finish()).show();
   }
   public void onPageFinished(WebView w,String u){
    if(!local(u))return;
    w.evaluateJavascript("document.addEventListener('load',e=>{let f=e.target;if(f.tagName==='IFRAME'&&f.title==='Print preview'&&f.srcdoc){f.contentWindow.print=()=>prompt('VP_PRINT',f.srcdoc)}},true);const vpClick=HTMLAnchorElement.prototype.click;HTMLAnchorElement.prototype.click=function(){if(!this.href.startsWith('blob:'))return vpClick.call(this);let name=this.download;fetch(this.href).then(r=>r.blob()).then(b=>{let reader=new FileReader();reader.onload=()=>prompt('VP_SAVE',name+'|'+reader.result);reader.readAsDataURL(b)})}",null);
   }
  });
  web.setWebChromeClient(new WebChromeClient(){
   public void onPermissionRequest(PermissionRequest r){
    if(!allowed(r)||camera!=null){r.deny();return;}
    if(checkSelfPermission(android.Manifest.permission.CAMERA)==0)r.grant(new String[]{PermissionRequest.RESOURCE_VIDEO_CAPTURE});
    else{camera=r;requestPermissions(new String[]{android.Manifest.permission.CAMERA},10);}
   }
   public void onPermissionRequestCanceled(PermissionRequest r){if(camera==r)camera=null;}
   public boolean onShowFileChooser(WebView w,ValueCallback<Uri[]> c,FileChooserParams p){
    if(!local(w.getUrl()))return false;if(pick!=null)pick.onReceiveValue(null);pick=c;
    try{startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"),1);}catch(Exception e){pick=null;c.onReceiveValue(null);}return true;
   }
   public boolean onJsPrompt(WebView w,String url,String msg,String data,JsPromptResult out){
    if(!local(url)||!local(w.getUrl()))return false;
    if(msg.equals("VP_PRINT")){
     out.confirm(""); paper=new WebView(MainActivity.this);paper.getSettings().setAllowFileAccess(false);paper.getSettings().setAllowContentAccess(false);paper.getSettings().setBlockNetworkLoads(true);
     paper.setWebViewClient(new WebViewClient(){public void onPageFinished(WebView p,String u){((PrintManager)getSystemService(PRINT_SERVICE)).print("VetPilot",p.createPrintDocumentAdapter("VetPilot"),null);}});
     paper.loadDataWithBaseURL(null,data,"text/html","UTF-8",null);return true;
    }
    if(!msg.equals("VP_SAVE"))return false;out.confirm("");
    try{int sep=data.indexOf('|');String name=data.substring(0,sep).replaceAll("[^a-zA-Z0-9._ -]","_");
     if(pending!=null||data.length()>48000000||!name.matches("(?i).+\\.(vetpilot|json|pdf|png|jpg|jpeg|zip)"))throw new IOException();
     pending=android.util.Base64.decode(data.substring(data.indexOf(",",sep)+1),0);
     startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/octet-stream").putExtra(Intent.EXTRA_TITLE,name),2);
    }catch(Exception e){pending=null;notice("Export unavailable. Try the website in your browser.");}return true;
   }
  });
  web.setDownloadListener((url,a,b,c,d)->{if(local(url))outside(url);});
  web.loadUrl(HOME);
 }
 protected void onActivityResult(int code,int result,Intent data){
  super.onActivityResult(code,result,data);
  Uri uri=result==RESULT_OK&&data!=null?data.getData():null;
  if(code==1&&pick!=null){pick.onReceiveValue(uri==null?null:new Uri[]{uri});pick=null;}
  if(code==2){byte[] bytes=pending;pending=null;if(uri!=null&&bytes!=null)new Thread(()->{try(OutputStream o=getContentResolver().openOutputStream(uri)){o.write(bytes);}catch(Exception e){runOnUiThread(()->notice("Could not save file."));}}).start();}
 }
 public void onBackPressed(){if(web.canGoBack())web.goBack();else super.onBackPressed();}
 protected void onPause(){CookieManager.getInstance().flush();super.onPause();}
}
