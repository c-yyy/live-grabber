import SwiftUI
import WebKit
import UIKit

/// 内嵌解析网页（如 dy.kukutool.com）。
/// 解析出结果后，扫描结果页 DOM，把所有 `<img>` 直链与 `<video>` 直链收集成列表，
/// 回调给 App 开一个原生页面分别展示图片与视频，由用户自行选择保存 / 转 Live Photo。
/// 视频 → Live Photo 的核心转换能力完整保留；若站点结构特殊抓不到，用户可用底部「导入视频」手动兜底。
struct ParseWebView: View {
    let initialURL: URL
    let prefillLink: String?
    /// 扫描到结果页的媒体列表时回调（图片直链 + 视频直链 + 页面 referer）
    var onMediaParsed: ([String], [ParsedVideo], String?) -> Void = { _, _, _ in }
    var onImport: () -> Void = {}
    var onClose: () -> Void = {}
    /// 诊断日志回调：把 JS 侧状态（含失败线索）回传 App，供失败页展示 / 复制排查
    var onDiagnostic: (String) -> Void = { _ in }
    /// 隐藏模式：不展示工具栏，仅后台加载网页（供「后台解析、前台等待」流程使用）
    var hidden: Bool = false

    @StateObject private var store = WebViewStore()

    var body: some View {
        Group {
            if hidden {
                // 后台隐藏模式：只保留网页本体，不展示任何工具栏
                WebViewRepresentable(
                    url: initialURL,
                    prefillLink: prefillLink,
                    store: store,
                    onMediaParsed: onMediaParsed,
                    onDiagnostic: onDiagnostic,
                    hidden: hidden
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    // 顶部工具栏
                    HStack(spacing: 14) {
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .black))
                                .foregroundColor(.black)
                                .frame(width: 34, height: 34)
                                .background(.white)
                                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                        Spacer()
                        iconButton(systemName: "chevron.left") { store.webView?.goBack() }
                        iconButton(systemName: "chevron.right") { store.webView?.goForward() }
                        iconButton(systemName: "arrow.clockwise") { store.webView?.reload() }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(BrutalistColors.yellow)

                    // 网页本体
                    WebViewRepresentable(
                        url: initialURL,
                        prefillLink: prefillLink,
                        store: store,
                        onMediaParsed: onMediaParsed,
                        onDiagnostic: onDiagnostic,
                        hidden: hidden
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // 底部工具栏
                    HStack(spacing: 12) {
                        BrutalistButton(title: "导入视频", backgroundColor: BrutalistColors.green) {
                            onImport()
                        }
                        Spacer()
                        Text("解析后自动列出图片与视频，点选即可保存")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.black)
                            .frame(maxWidth: 200, alignment: .trailing)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(BrutalistColors.yellow)
                }
            }
        }
        .onAppear {
            // 兜底：把链接写入系统剪贴板，自动填充失败时用户在网页输入框长按即可一键粘贴
            if let link = prefillLink, !link.isEmpty {
                UIPasteboard.general.string = link
            }
        }
    }

    private func iconButton(systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .black))
                .foregroundColor(.black)
                .frame(width: 34, height: 34)
                .background(.white)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
        }
    }
}

/// 持有 WKWebView 引用，供工具栏按钮控制前进/后退/刷新
final class WebViewStore: ObservableObject {
    @Published var webView: WKWebView?
}

/// 注入到网页的媒体扫描脚本：扫描结果页里的所有 <img> 与 <video> 直链，
/// 去重后回传 App（仅在集合变化时回传一次），由原生页展示并供用户选择。
private let mediaScanScript = """
(function(){
  if(window.__lgMediaInstalled) return;
  window.__lgMediaInstalled = true;
  function post(m){ try{ window.webkit.messageHandlers.appDebug.postMessage(m); }catch(e){} }
  function isImg(u){
    if(!u || u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    try{ var p = new URL(u, location.href); }catch(e){ return false; }
    var path = p.pathname.toLowerCase();
    var ext = path.indexOf('.')>=0 ? path.split('.').pop() : '';
    return ['jpg','jpeg','png','webp','gif','heic','avif','bmp'].indexOf(ext) >= 0
        || /xhscdn\\.com|sns-img|sns-video/i.test(p.host);
  }
  function isVid(u){
    if(!u || u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    try{ var p = new URL(u, location.href); }catch(e){ return false; }
    var path = p.pathname.toLowerCase();
    var ext = path.indexOf('.')>=0 ? path.split('.').pop() : '';
    return ['mp4','mov','m4v','webm'].indexOf(ext) >= 0
        || /xhscdn\\.com|sns-video|finder\\.video\\.qq\\.com|mpvideo|vweixinf|wxvcdn|\\.tc\\.qq\\.com/i.test(p.host);
  }
  // 元素上下文可信：<video>/<source> 上的 http(s) 直链一律当视频，不再要求后缀或域名白名单。
  // 视频号等平台的直链既没有 .mp4 后缀，也不在已知 CDN 白名单里（旧逻辑会整条漏掉）。
  function isVideoSrc(u){
    if(!u || typeof u !== 'string') return false;
    if(u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    return /^https?:\\/\\//i.test(u);
  }
  // 宽松「像视频直链」：用于复制按钮 / data-* / 内联 JSON 里捞出来的链接（没有元素上下文可信任）
  function looksVideo(u){
    if(!u || typeof u !== 'string') return false;
    if(!/^https?:\\/\\//i.test(u)) return false;
    if(u.indexOf('/_next/') >= 0) return false;
    if(/\\.(js|css|svg|woff2?|ttf|ico|json|map)(\\?|$)/i.test(u)) return false;
    if(isVid(u)) return true;
    return /\\.(mp4|mov|m4v|webm|m3u8)(\\?|$)/i.test(u)
        || /[?&](url|file|video|playurl|play_addr|src|vd)=/i.test(u)
        || /\\/(video|media|mp4|play|download|tos|stream)\\//i.test(u)
        || /(finder|mpvideo|vweixinf|wxvcdn|douyinvod|365yg|bytecdn|byteicdn|aweme|muscdn|ixigua|tiktokcdn)/i.test(u);
  }
  // ===== URL 规范化与去重 =====
  // innerHTML 序列化会把 & 写成 &amp;，内联 JSON 里是反斜杠 + u0026；
  // 不规范化的话，同一条直链会因字符串不同被判成多条（视频号实测：1 个视频被抓成 3 个）。
  function normUrl(u){
    if(!u || typeof u !== 'string') return '';
    var s = u.trim();
    s = s.replace(/&amp;/gi,'&').replace(/&#38;/g,'&').replace(/&quot;/gi,'"')
         .replace(/&#39;/g,"'").replace(/&lt;/gi,'<').replace(/&gt;/gi,'>');
    var BS = String.fromCharCode(92);
    s = s.split(BS + 'u0026').join('&');
    if(!s) return '';
    try{ return new URL(s, location.href).href; }catch(e){ return s; }
  }
  // 图片特征：视频号的图片直链与视频直链同域同路径（都是 .../stodownload?encfilekey=...），
  // 只能靠参数区分；命中即绝不当成视频。
  // 注意：这里**不能**直接复用 isImg()——它的域名白名单含 sns-video / xhscdn（小红书视频 CDN），
  // 复用会把小红书视频直链误判成图片。故：先排除明确的视频 CDN / 视频后缀，再认图片特征。
  function looksImage(u){
    if(!u || typeof u !== 'string') return false;
    try{ var p = new URL(u, location.href); }catch(e){ return false; }
    var host = p.host.toLowerCase();
    var path = p.pathname.toLowerCase();
    var ext = path.indexOf('.')>=0 ? path.split('.').pop() : '';
    if(/sns-video|videocdn|douyinvod|365yg|bytecdn|byteicdn|aweme|muscdn|ixigua|tiktokcdn|bilivideo|hdslb|mpvideo|vweixinf|wxvcdn|finder\\.video\\.qq\\.com/i.test(host)) return false;
    if(['mp4','mov','m4v','webm','m3u8'].indexOf(ext) >= 0) return false;
    if(['jpg','jpeg','png','webp','gif','heic','avif','bmp'].indexOf(ext) >= 0) return true;
    if(/[?&](wxampicformat|picformat|imageformat|imgformat)=/i.test(u)) return true;
    if(/[?&]format=(jpe?g|png|webp|gif|avif|heic|bmp)/i.test(u)) return true;
    if(/(mmbiz\\.qpic\\.cn|qlogo\\.cn|mmbiz_)/i.test(u)) return true;
    if(/sns-img|sns-webpic|xhsimg|qpic\\.cn|imageview/i.test(host + path + p.search)) return true;
    return false;
  }
  // <img> 元素上下文可信：非解析站自身域名的 http(s) 图片一律收下
  //（视频号封面既没有图片后缀，也不在已知 CDN 白名单里，旧逻辑整条漏掉 → 结果页没有封面）
  function isImgEl(u){
    if(!u || typeof u !== 'string') return false;
    if(u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    if(!/^https?:\\/\\//i.test(u)) return false;
    if(isImg(u)) return true;
    try{ var p = new URL(u, location.href); }catch(e){ return false; }
    if(/kukutool/i.test(p.host)) return false;                       // 解析站自身 UI 图标
    if(/logo|icon|avatar|sprite|emoji|flag|badge|favicon|placeholder/i.test(p.pathname + p.search)) return false;
    return true;
  }
  function makeSet(){ return {list: [], keys: {}}; }
  function addTo(set, u){
    var n = normUrl(u);
    if(!n) return false;
    if(set.keys[n]) return false;
    set.keys[n] = true;
    set.list.push(n);
    return true;
  }
  function scanDoc(doc, imgs, vids){
    if(!doc) return;
    var im = doc.images || [];
    for(var i=0;i<im.length;i++){
      var el = im[i];
      var s = el.src || el.currentSrc || el.getAttribute('src');
      if(!isImgEl(s)) continue;
      var w = el.naturalWidth || el.width || el.clientWidth || 0;
      if(w>0 && w<60) continue;            // 排除过小图标/UI
      addTo(imgs, s);
    }
    // <video> + 内嵌 <source>：元素上下文可信，http(s) 即视为视频直链（blob: 原生无法下载，跳过）
    var vs = doc.querySelectorAll ? doc.querySelectorAll('video') : [];
    for(var j=0;j<vs.length;j++){
      var v = vs[j];
      var srcs = [];
      var s0 = v.src || v.currentSrc || (v.getAttribute ? v.getAttribute('src') : '') || '';
      if(s0) srcs.push(s0);
      try{
        var ss = v.querySelectorAll('source');
        for(var k=0;k<ss.length;k++){
          var s1 = ss[k].src || (ss[k].getAttribute ? ss[k].getAttribute('src') : '') || '';
          if(s1) srcs.push(s1);
        }
      }catch(e){}
      for(var q=0;q<srcs.length;q++){
        var u = srcs[q];
        if(!isVideoSrc(u)) continue;
        if(looksImage(u)){ addTo(imgs, u); continue; }   // 明显是图片直链，不算视频
        addTo(vids, u);
      }
      var po = v.poster || (v.getAttribute ? v.getAttribute('poster') : '') || '';
      if(po && isImgEl(po)) addTo(imgs, po);
    }
    // <a href>：下载链接 / 媒体直链
    try{
      var as = doc.querySelectorAll('a[href]');
      for(var a=0;a<as.length;a++){
        var h = as[a].href || as[a].getAttribute('href') || '';
        if(!h) continue;
        if(looksImage(h)){ addTo(imgs, h); }
        else if(isVid(h) || (as[a].hasAttribute('download') && looksVideo(h))){ addTo(vids, h); }
      }
    }catch(e){}
    // data-* 属性里藏的直链
    try{
      var keys = ['data-src','data-url','data-video','data-mp4','data-file','data-playurl'];
      var ds = doc.querySelectorAll('[data-src],[data-url],[data-video],[data-mp4],[data-file],[data-playurl]');
      for(var d=0;d<ds.length;d++){
        for(var kk=0;kk<keys.length;kk++){
          var val = ds[d].getAttribute(keys[kk]);
          if(val && !looksImage(val) && looksVideo(val)) addTo(vids, val);
        }
      }
    }catch(e){}
  }
  var vidsExtra = [];
  var vidsExtraKeys = {};
  function addExtra(u){
    try{
      var n = normUrl(u);
      if(!n) return;
      if(looksImage(n)){ post('SKIP_IMG ' + n.substring(0,100)); return; }   // 图片直链不进视频列表
      if(!looksVideo(n)) return;
      if(vidsExtraKeys[n]) return;
      vidsExtraKeys[n] = true;
      vidsExtra.push(n);
      post('EXTRA ' + n.substring(0,120));
    }catch(e){}
  }
  function collect(){
    var imgs = makeSet(), vids = makeSet();
    scanDoc(document, imgs, vids);
    try{
      var frames = document.querySelectorAll('iframe');
      for(var f=0; f<frames.length; f++){
        var d; try{ d = frames[f].contentDocument; }catch(e){ continue; }
        if(d) scanDoc(d, imgs, vids);
      }
    }catch(e){}
    // 额外来源（复制按钮 / 内联 JSON / 网络请求）只补元素扫描没拿到的；
    // 已经在图片集合里的直链绝不重复算成视频
    for(var x=0;x<vidsExtra.length;x++){
      var u = vidsExtra[x];
      if(imgs.keys[u]) continue;
      addTo(vids, u);
    }
    return {images: imgs.list, videos: vids.list};
  }

  // ===== 复制按钮：站点「复制链接」把直链写进剪贴板，钩住即可拿到（只点复制，不点下载，避免跳走） =====
  try{
    if(navigator.clipboard && navigator.clipboard.writeText){
      var ow = navigator.clipboard.writeText.bind(navigator.clipboard);
      navigator.clipboard.writeText = function(t){ try{ if(typeof t === 'string') addExtra(t); }catch(e){} return ow(t); };
    }
  }catch(e){}
  try{
    var oe = document.execCommand;
    document.execCommand = function(){
      try{
        if(arguments[0] && (''+arguments[0]).toLowerCase() === 'copy'){
          var act = document.activeElement;
          var val = (act && act.value) ? act.value : '';
          if(!val){ try{ val = (window.getSelection && window.getSelection().toString()) || ''; }catch(e){} }
          if(val) addExtra(val);
        }
      }catch(e){}
      return oe.apply(document, arguments);
    };
  }catch(e){}
  var copyIdx = 0;
  function clickCopyButtons(){
    var cps;
    try{
      // 站点「Copy Link」按钮：结果页上是 button[data-result-copy]（无 title/aria-label），
      // 只点复制、不点下载（下载会跳走），钩到剪贴板写入即可拿到直链
      cps = document.querySelectorAll('button[title*="复制"], button[title*="Copy"], button[title*="copy"], button[aria-label*="复制"], button[aria-label*="Copy"], button[data-result-copy]');
    }catch(e){ return 0; }
    if(!cps || cps.length === 0) return 0;
    if(copyIdx < cps.length){
      try{ cps[copyIdx].click(); post('CLICK_COPY idx=' + copyIdx + ' total=' + cps.length); }catch(e){}
      copyIdx++;
    }
    return cps.length;
  }
  // 结果页有时把直链放在内联 JSON / 脚本里（加密响应解密后写进页面状态），兜底扫一遍。
  // 只收「像视频」的链接，不收图片，避免把站点 UI 图标当成结果。
  function scanInline(){
    try{
      var html = document.documentElement.innerHTML || '';
      var re = /https?:\\/\\/[^"'\\\\\\s<>)]+/g;
      var mm, n = 0;
      while((mm = re.exec(html)) !== null && n < 600){
        n++;
        var u = mm[0];
        if(u.indexOf('kukutool') >= 0) continue;
        addExtra(u);
      }
    }catch(e){}
  }

  // ===== 诊断：仅被动观察，不改变抓取逻辑；解析失败时能看出卡在哪一步 =====
  var netLog = [];
  function pushNet(s){ try{ netLog.push(s); if(netLog.length > 40) netLog.shift(); }catch(e){} }
  // 只认真正的解析接口：/api/parse（排除 /api/parse-entitlement-status、/api/parse-stat 等同前缀接口）
  function isParseApi(u){ return /\\/api\\/parse(\\?|$)/.test(String(u || '')); }
  // 站点播放/取流时请求的直链也收进来（加密响应解密后往往只走 JS 请求，不挂在 <video src> 上）。
  // 排除 MSE 分片（.m4s/.ts/seg-/chunk），那类不是可直接下载的完整文件。
  function addNetMedia(u){
    try{
      if(!u) return;
      if(/\\.(m4s|ts|aac|mp3|m4a)(\\?|$)/i.test(u)) return;
      if(/(seg-|chunk|fragment|\\binit\\.mp4)/i.test(u)) return;
      addExtra(u);
    }catch(e){}
  }
  try{
    var of = window.fetch;
    if(of){
      window.fetch = function(){
        var a = arguments[0];
        var u = (typeof a === 'string') ? a : ((a && a.url) || '');
        try{ addNetMedia(u); }catch(e){}
        var p = of.apply(this, arguments);
        try{
          p.then(function(r){
            pushNet((r && r.status) + ' ' + String(u).substring(0,140));
            // 关键诊断：解析接口的响应体（失败原因基本都在这里，如 538/验证码/超限）
            try{
              if(isParseApi(u) && r && r.clone){
                r.clone().text().then(function(t){
                  post('PARSE_RESP status=' + r.status + ' body=' + String(t).substring(0,700));
                }).catch(function(){ post('PARSE_RESP status=' + r.status + ' body=<unreadable>'); });
              }
            }catch(e){}
          })
           .catch(function(){ pushNet('FETCHERR ' + String(u).substring(0,140)); });
        }catch(e){}
        return p;
      };
    }
  }catch(e){}
  try{
    var oo = XMLHttpRequest.prototype.open;
    var os = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.open = function(m, u){ try{ this.__lgU = u; addNetMedia(u); }catch(e){} return oo.apply(this, arguments); };
    XMLHttpRequest.prototype.send = function(){
      try{
        var self = this;
        this.addEventListener('load', function(){
          pushNet((self.status || '?') + ' ' + String(self.__lgU || '').substring(0,140));
          try{
            if(isParseApi(self.__lgU)){
              post('PARSE_RESP status=' + self.status + ' body=' + String(self.responseText || '').substring(0,700));
            }
          }catch(e){}
        });
        this.addEventListener('error', function(){ pushNet('XHRERR ' + String(self.__lgU || '').substring(0,140)); });
      }catch(e){}
      return os.apply(this, arguments);
    };
  }catch(e){}

  function txt(el){ try{ return (el.innerText || el.textContent || '').trim(); }catch(e){ return ''; } }
  // 只认「明确失败」的强信号词；不再整页扫「验证码/登录/captcha」——
  // 首页 FAQ 里本来就有 "Why do I need to enter a captcha? / Logged-in users don't need to enter captcha"，
  // 整页扫会把静态文案误报成错误（此前 errs=[验证码|登录] 即为此类误报）。
  var STRONG = ['解析失败','解析超限','请提供有效的视频链接','未识别到','链接无效','服务器繁忙','请求过于频繁',
                'parse failed','failed to parse','invalid link','please provide a valid','rate limit',
                'too many requests','quota exceeded','unsupported link','no video found','try again later'];
  function detectError(){
    var hits = [];
    var body = '';
    try{ body = (document.body && (document.body.innerText || '')) || ''; }catch(e){}
    for(var i=0;i<STRONG.length;i++){ if(body.indexOf(STRONG[i]) >= 0) hits.push(STRONG[i]); }
    try{
      var al = document.querySelectorAll('[role="alert"], .error, .ant-message, .toast, [class*="error"], [class*="Error"]');
      for(var j=0;j<al.length && j<6;j++){ var t = txt(al[j]); if(t && t.length < 200) hits.push('ALERT:' + t.substring(0,80)); }
    }catch(e){}
    // 真实验证码组件（iframe 或含输入/画布的 captcha 容器），与 FAQ 文案区分开
    try{
      var ifr = document.querySelectorAll('iframe[src*="captcha"], iframe[src*="recaptcha"], iframe[src*="hcaptcha"], iframe[src*="turnstile"], iframe[src*="geetest"]');
      if(ifr.length) hits.push('CAPTCHA_IFRAME x' + ifr.length);
      var ce = document.querySelectorAll('[class*="captcha"], [id*="captcha"]');
      var real = 0;
      for(var c=0;c<ce.length;c++){ try{ if(ce[c].querySelector('input, canvas, img, iframe')) real++; }catch(e){} }
      if(real) hits.push('CAPTCHA_WIDGET x' + real);
    }catch(e){}
    return hits;
  }
  function buildDiag(m){
    var rawImg = 0, rawVid = 0, small = 0, blob = 0, btns = 0, inputVal = '';
    var vHttp = 0, dlA = 0, copyBtns = 0;
    try{
      var im = document.images || []; rawImg = im.length;
      for(var i=0;i<im.length;i++){ var w = im[i].naturalWidth || im[i].width || im[i].clientWidth || 0; if(w>0 && w<60) small++; }
      var vs = document.querySelectorAll('video'); rawVid = vs.length;
      for(var j=0;j<vs.length;j++){
        var s = vs[j].src || vs[j].currentSrc || '';
        if(s && s.indexOf('blob:')===0) blob++;
        else if(s && s.indexOf('http')===0) vHttp++;
      }
      btns = document.querySelectorAll('button').length;
      dlA = document.querySelectorAll('a[download]').length;
      copyBtns = document.querySelectorAll('button[title*="复制"], button[title*="Copy"], button[title*="copy"]').length;
      var inp = document.querySelector('input,textarea'); if(inp) inputVal = (inp.value || '').substring(0,80);
    }catch(e){}
    return {
      url: location.href, title: document.title,
      rawImg: rawImg, rawVid: rawVid, small: small, blob: blob, btns: btns,
      vHttp: vHttp, dlA: dlA, copyBtns: copyBtns, extra: vidsExtra.length,
      accImg: m.images.length, accVid: m.videos.length,
      input: inputVal, errs: detectError(), net: netLog.slice(-8)
    };
  }

  var tickN = 0;
  var lastSig = '';
  function tick(){
    tickN++;
    // 逐个点「复制链接」按钮（一次一个，给异步剪贴板写留时间）；每 5 tick 兜底扫一遍内联直链
    try{ clickCopyButtons(); }catch(e){}
    if(tickN % 5 === 0){ try{ scanInline(); }catch(e){} }
    var m = collect();
    if(tickN % 5 === 0){
      var d = buildDiag(m);
      post('DIAG t=' + tickN
        + ' url=' + String(d.url).substring(0,80)
        + ' title=' + String(d.title).substring(0,30)
        + ' rawImg=' + d.rawImg + ' rawVid=' + d.rawVid
        + ' accImg=' + d.accImg + ' accVid=' + d.accVid
        + ' small=' + d.small + ' blob=' + d.blob + ' btns=' + d.btns
        + ' vHttp=' + d.vHttp + ' dlA=' + d.dlA + ' copyBtns=' + d.copyBtns + ' extra=' + d.extra
        + ' input=' + d.input
        + ' errs=[' + d.errs.join('|') + ']'
        + ' net=[' + d.net.join(' ;; ') + ']');
    }
    var sig = m.images.join('|') + '##' + m.videos.join('|');
    if(sig === lastSig) return;
    if(m.images.length === 0 && m.videos.length === 0) return;
    lastSig = sig;
    post('MEDIA images=' + m.images.length + ' videos=' + m.videos.length);
    try{
      window.webkit.messageHandlers.appCapture.postMessage({
        type: 'media', images: m.images, videos: m.videos, referer: location.href
      });
    }catch(e){}
  }
  setInterval(tick, 700);
  setTimeout(tick, 400);
})();
"""

/// 抖音专用捕获脚本（仅抖音链接注入，documentStart 尽早装钩子）。
/// 抖音直链是字节系 CDN（365yg/douyinvod/bytecdn 等），路径含 /video/tos/ 或查询含 mime_type=video，
/// 无 .mp4 后缀，通用 isVid 识别不到 → 必须专属识别。
/// 直链来源三条路并抓：① 结果页 <video> 预览元素；② 站点为算各清晰度大小而发起的 fetch/XHR 请求；
/// ③ 逐行点击「复制」按钮（精确选择器 button[title="复制链接"]），经剪贴板钩子拿到带清晰度标签的直链。
/// 小红书/B站不注入此脚本，行为完全不变。
private let douyinScanScript = """
(function(){
  if(window.__lgMediaInstalled) return;
  window.__lgMediaInstalled = true;
  function post(m){ try{ window.webkit.messageHandlers.appDebug.postMessage(m); }catch(e){} }
  window.addEventListener('error', function(e){ try{ post('JS_ERR '+(e.message||e)); }catch(_){} });
  post('DOUYIN_SCRIPT_OK');

  // ===== 抖音 URL 识别 =====
  function isVid(u){
    if(!u || typeof u!=='string') return false;
    if(u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    var s = u.toLowerCase();
    if(s.indexOf('/video/tos/')>=0) return true;
    if(s.indexOf('mime_type=video')>=0) return true;
    if(/(365yg|douyinvod|bytecdn|byteicdn|aweme|muscdn|ixigua|tiktokcdn|douyin)/.test(s) && s.indexOf('video')>=0) return true;
    try{ var p=new URL(u, location.href); var path=p.pathname.toLowerCase(); var ext=path.indexOf('.')>=0?path.split('.').pop():''; if(['mp4','mov','m4v','webm','m3u8'].indexOf(ext)>=0) return true; }catch(e){}
    return false;
  }
  function isImg(u){
    if(!u || typeof u!=='string') return false;
    if(u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    try{ var p=new URL(u, location.href); var path=p.pathname.toLowerCase(); var ext=path.indexOf('.')>=0?path.split('.').pop():''; if(['jpg','jpeg','png','webp','gif','heic','avif','bmp'].indexOf(ext)>=0) return true; if(p.host.toLowerCase().indexOf('douyinpic')>=0) return true; }catch(e){}
    return false;
  }

  // ===== 清晰度捕获存储（url -> {label,size,url}，带标签更新）=====
  var Q = [];
  var qSet = {};
  function addQ(label, size, url){
    if(!isVid(url)) return;
    var ex = qSet[url];
    if(ex){ if((label||size) && !ex.label){ ex.label = label||ex.label; ex.size = size||ex.size; } return; }
    var e = {label:label||'', size:size||'', url:url};
    qSet[url] = e; Q.push(e);
    post('Q '+(label||'?')+' '+(size||'')+' '+url.substring(0,90));
  }

  // ===== 待打标签：点击某行「复制」前挂上该行清晰度，剪贴板钩子捕获时带上 =====
  var pendLabel='', pendSize='';

  // ===== 剪贴板钩子：复制按钮把直链写入剪贴板（即便非用户手势写失败，参数也已捕获）=====
  try{
    if(navigator.clipboard && navigator.clipboard.writeText){
      var ow = navigator.clipboard.writeText.bind(navigator.clipboard);
      navigator.clipboard.writeText = function(t){
        try{ if(typeof t==='string' && isVid(t)) addQ(pendLabel, pendSize, t); }catch(e){}
        return ow(t);
      };
    }
  }catch(e){}
  try{
    var oe = document.execCommand;
    document.execCommand = function(){
      try{
        if(arguments[0] && (''+arguments[0]).toLowerCase()==='copy'){
          var act = document.activeElement;
          var v = (act && act.value) ? act.value : '';
          if(!v){ try{ v = (window.getSelection && window.getSelection().toString())||''; }catch(e){} }
          if(v && isVid(v)) addQ(pendLabel, pendSize, v);
        }
      }catch(e){}
      return oe.apply(document, arguments);
    };
  }catch(e){}

  // ===== 网络钩子：站点为算各清晰度大小而请求直链（fetch/XHR），无标签兜底 =====
  try{
    var of = window.fetch;
    window.fetch = function(){
      try{ var a=arguments[0]; var u=(typeof a==='string')?a:(a&&a.url); if(u && isVid(u)) addQ('','',u); }catch(e){}
      return of.apply(this, arguments);
    };
  }catch(e){}
  try{
    var oo = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(){
      try{ var u=arguments[1]; if(u && isVid(u)) addQ('','',u); }catch(e){}
      return oo.apply(this, arguments);
    };
  }catch(e){}

  // ===== 逐行点击清晰度「复制」按钮（一次一行，给异步剪贴板写留时间），拿到带标签直链 =====
  var clickIdx = 0;
  function clickOneQuality(){
    var cps = document.querySelectorAll('button[title="复制链接"]');
    if(!cps || cps.length===0) return false;   // 清晰度区还没渲染
    if(clickIdx >= cps.length) return true;     // 全部点过
    var cp = cps[clickIdx];
    var node = cp, rowText='';
    for(var up=0; up<5 && node; up++){
      node = node.parentElement;
      if(!node) break;
      var t = node.textContent||'';
      if(/(\\d+\\s?p|超高清|原画|高清|标清)/.test(t)){ rowText=t; break; }
    }
    var qm = rowText.match(/(\\d+\\s?p|超高清|原画|高清|标清)/i);
    pendLabel = qm ? qm[1].replace(/\\s+/g,'') : '';
    var sm = rowText.match(/([\\d.]+)\\s?MB/i);
    pendSize = sm ? sm[1]+'MB' : '';
    try{ cp.click(); post('CLICK_Q idx='+clickIdx+' label='+pendLabel+' size='+pendSize); }catch(e){}
    clickIdx++;
    return true;
  }

  // ===== DOM 扫描：封面图 + 默认 <video> 预览 =====
  function scan(){
    var imgs=[], vids=[];
    var im=document.images||[];
    for(var i=0;i<im.length;i++){ var s=im[i].src||im[i].currentSrc||''; if(!isImg(s)) continue; var w=im[i].naturalWidth||im[i].width||0; if(w>0&&w<60) continue; if(imgs.indexOf(s)<0) imgs.push(s); }
    var vs=document.querySelectorAll('video');
    for(var j=0;j<vs.length;j++){ var v=vs[j]; var src=v.src||v.currentSrc||(v.querySelector&&v.querySelector('source')?v.querySelector('source').src:'')||''; if(!isVid(src)) continue; if(vids.indexOf(src)<0) vids.push(src); }
    return {images:imgs, videos:vids};
  }

  var lastSig='';
  var tickCount=0;
  function tick(){
    tickCount++;
    try{ clickOneQuality(); }catch(e){ post('CLICK_ERR '+e); }
    var m;
    try{ m = scan(); }catch(e){ post('SCAN_ERR '+e); return; }
    // 清晰度列表：有带标签的捕获时只用它们（避免 DOM 预览 <video> 混入一条无标签项）；
    // 仅在没有任何捕获时才回退用 DOM <video> 直链。
    var quals = Q.slice();
    if(quals.length===0){
      for(var k=0;k<m.videos.length;k++){ var u=m.videos[k]; if(!qSet[u]) quals.push({label:'',size:'',url:u}); }
    }
    if(tickCount % 5 === 0){
      var btnCount=0; try{ btnCount=document.querySelectorAll('button[title="复制链接"]').length; }catch(e){}
      post('TICK t='+tickCount+' imgs='+m.images.length+' vids='+m.videos.length+' Q='+Q.length+' copyBtns='+btnCount+' url='+location.href.substring(0,50));
    }
    var preview = Q.length? Q[0].url : (m.videos.length? m.videos[0] : '');
    var has = m.images.length>0 || preview || quals.length>0;
    if(!has) return;
    var sig = m.images.join('|')+'##'+preview+'##'+quals.map(function(x){return x.url;}).join('|');
    if(sig===lastSig) return;
    lastSig=sig;
    post('MEDIA images='+m.images.length+' preview='+(preview?1:0)+' quals='+quals.length);
    try{
      window.webkit.messageHandlers.appCapture.postMessage({
        type:'media', images:m.images,
        videos: (preview||quals.length)? [{previewURL:preview, qualities:quals, referer:location.href}] : [],
        referer: location.href
      });
    }catch(e){}
  }
  setInterval(tick, 900);
  setTimeout(tick, 600);
})();
"""

struct WebViewRepresentable: UIViewRepresentable {
    let url: URL
    let prefillLink: String?
    let store: WebViewStore
    let onMediaParsed: ([String], [ParsedVideo], String?) -> Void
    /// 诊断日志回调（JS 侧状态 / 失败线索）
    let onDiagnostic: (String) -> Void
    /// 是否后台隐藏模式：隐藏模式下拦截一切离开解析主域的跨域导航（ceee6d9 修复）
    let hidden: Bool

    /// 是否抖音链接：抖音走独立脚本（捕获多清晰度直链），其他平台用通用扫描脚本，互不影响
    private var isDouyin: Bool {
        guard let l = prefillLink?.lowercased(), !l.isEmpty else { return false }
        return l.contains("douyin") || l.contains("iesdouyin")
    }

    func makeCoordinator() -> WebViewCoordinator {
        WebViewCoordinator(onMediaParsed: onMediaParsed, prefillLink: prefillLink,
                           onDiagnostic: onDiagnostic,
                           hidden: hidden, baseHost: url.host ?? "")
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // 抖音走独立捕获脚本（documentStart，尽早装钩子捕获多清晰度直链）；
        // 其他平台（小红书/B站等）用通用扫描脚本（documentEnd），保持不变、互不影响。
        if isDouyin {
            let douyinScript = WKUserScript(source: douyinScanScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            config.userContentController.addUserScript(douyinScript)
        } else {
            let userScript = WKUserScript(source: mediaScanScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
            config.userContentController.addUserScript(userScript)
        }
        config.userContentController.add(context.coordinator, name: "appDebug")
        config.userContentController.add(context.coordinator, name: "appCapture")
        let wv = WKWebView(frame: .zero, configuration: config)
        // 伪装成移动端 Safari，避免被站点识别成 WebView 而拦截
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        store.webView = wv
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        if wv.url == nil {
            wv.load(URLRequest(url: url))
        }
    }
}

final class WebViewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let onMediaParsed: ([String], [ParsedVideo], String?) -> Void
    /// 诊断日志回调：把 JS 侧状态（含失败线索）回传 App
    let onDiagnostic: (String) -> Void
    private var didPrefill = false
    private let prefillLink: String?
    /// 已回传的媒体集合签名，避免重复弹出原生页
    private var lastSig: String?
    /// 是否后台隐藏模式：隐藏模式下拦截一切离开主域的跨域导航，避免自动点击按钮跳到广告/下载中转页后 DOM 变空白（ceee6d9 修复）
    private let hidden: Bool
    /// 解析主域（如 "dy.kukutool.com"）：隐藏模式下仅允许该域（含子域）内的导航
    private let baseHost: String

    init(onMediaParsed: @escaping ([String], [ParsedVideo], String?) -> Void,
         prefillLink: String?,
         onDiagnostic: @escaping (String) -> Void,
         hidden: Bool,
         baseHost: String) {
        self.onMediaParsed = onMediaParsed
        self.prefillLink = prefillLink
        self.onDiagnostic = onDiagnostic
        self.hidden = hidden
        self.baseHost = baseHost
    }

    /// 抖音系 CDN 主机下载需带 Referer: https://www.douyin.com 规避 403
    private static func isDouyinCDN(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return false }
        return host.contains("365yg") || host.contains("douyinvod") || host.contains("bytecdn")
            || host.contains("byteicdn") || host.contains("aweme") || host.contains("muscdn")
            || host.contains("ixigua") || host.contains("douyin") || host.contains("tiktokcdn")
    }

    /// 各平台 CDN 分平台下发正确 Referer（缺一不可，否则 403）。保持各平台独立分支，互不干扰。
    private static func refererForCDN(_ urlString: String, pageReferer: String?) -> String? {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return pageReferer }
        // 抖音系 CDN
        if isDouyinCDN(urlString) { return "https://www.douyin.com" }
        // 小红书 CDN
        if host.contains("xhscdn") || host.contains("xiaohongshu") { return "https://www.xiaohongshu.com" }
        // B站 CDN
        if host.contains("hdslb") || host.contains("bilibili") { return "https://www.bilibili.com" }
        return pageReferer
    }

    // MARK: - WKScriptMessageHandler（接收诊断 / 媒体列表）

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "appDebug" {
            let line = "\(message.body)"
            print("[ParseWebView][JS] \(line)")
            DispatchQueue.main.async { [weak self] in self?.onDiagnostic(line) }
            return
        }
        if message.name == "appCapture" {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String, type == "media",
                  let rawImages = dict["images"] as? [String] else { return }
            let pageReferer = dict["referer"] as? String

            // 原生侧兜底去重：同一条直链只保留一条（JS 侧已做规范化去重，这里防漏）
            var images: [String] = []
            var seenImages = Set<String>()
            for u in rawImages where !u.isEmpty {
                if seenImages.insert(u).inserted { images.append(u) }
            }

            // 两种 videos 格式：通用脚本回 [String]；抖音脚本回 [{previewURL,qualities,referer}]
            var parsedVideos: [ParsedVideo] = []
            var seenVideos = Set<String>()
            if let rich = dict["videos"] as? [[String: Any]] {
                for rv in rich {
                    let preview = rv["previewURL"] as? String ?? ""
                    let vReferer = rv["referer"] as? String ?? pageReferer
                    var quals: [VideoQuality] = []
                    if let qa = rv["qualities"] as? [[String: Any]] {
                        for q in qa {
                            guard let u = q["url"] as? String, !u.isEmpty else { continue }
                            let label = q["label"] as? String ?? ""
                            let size = q["size"] as? String
                            quals.append(VideoQuality(label: label, size: size, url: u,
                                                      referer: Self.refererForCDN(u, pageReferer: vReferer)))
                        }
                    }
                    let p = preview.isEmpty ? (quals.first?.url ?? "") : preview
                    guard !p.isEmpty || !quals.isEmpty else { continue }
                    if !p.isEmpty, !seenVideos.insert(p).inserted { continue }
                    parsedVideos.append(ParsedVideo(previewURL: p, qualities: quals,
                                                    referer: Self.refererForCDN(p, pageReferer: vReferer)))
                }
            } else if let plain = dict["videos"] as? [String] {
                for u in plain where !u.isEmpty {
                    guard seenVideos.insert(u).inserted else { continue }
                    parsedVideos.append(ParsedVideo(previewURL: u, qualities: [],
                                                    referer: Self.refererForCDN(u, pageReferer: pageReferer)))
                }
            }

            // 签名需包含全部清晰度（label+url），否则后续更全的清晰度回传会因首档 URL 不变而被去重丢弃
            let sig = images.joined(separator: "|") + "##" + parsedVideos.map { v in
                v.previewURL + ";" + v.qualities.map { $0.label + $0.url }.joined(separator: ",")
            }.joined(separator: "|")
            guard sig != lastSig else { return }
            lastSig = sig
            print("[ParseWebView][Media] images=\(images.count) videos=\(parsedVideos.count) quals=\(parsedVideos.first?.qualities.count ?? 0) referer=\(pageReferer ?? "")")
            DispatchQueue.main.async { [weak self] in
                self?.onMediaParsed(images, parsedVideos, pageReferer)
            }
        }
    }

    // MARK: - 自动填入并触发解析（best-effort + 诊断回传）

    // MARK: - WKNavigationDelegate（导航拦截）

    /// 拦截导航：后台隐藏模式下，除解析主域（含子域）内的导航一律取消，
    /// 避免自动点击「下载」按钮跳到下载中转页 / 广告页后 DOM 变空白（约 1 秒后空白页被扫描到，
    /// 仅一张占位图、无视频，回传空结果覆盖真实结果）。子资源（图片 / 脚本）走资源加载代理而非导航代理，不受影响。
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if hidden {
            if let host = url.host, !baseHost.isEmpty, host.hasSuffix(baseHost) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        guard let link = prefillLink, !link.isEmpty, !didPrefill else { return }
        didPrefill = true
        // JSON 顶层只能是数组/字典，故把字符串包成数组再取内容，安全得到 JS 字符串字面量
        guard let arrData = try? JSONSerialization.data(withJSONObject: [link]),
              let arrStr = String(data: arrData, encoding: .utf8),
              arrStr.count >= 2 else { return }
        let jsonString = String(arrStr.dropFirst().dropLast()) // 形如 "https://..."

        let js = """
        (function(){
          var LINK = \(jsonString);
          function post(m){ try{ window.webkit.messageHandlers.appDebug.postMessage(m); }catch(e){} }
          post('LINK_LEN='+(LINK?LINK.length:0));
          function setNativeValue(element, value){
            try{
              var proto = Object.getPrototypeOf(element);
              var desc = Object.getOwnPropertyDescriptor(proto,'value')
                     || Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype,'value')
                     || Object.getOwnPropertyDescriptor(window.HTMLTextAreaElement.prototype,'value');
              var setter = desc && desc.set;
              if(setter){ setter.call(element, value); }
              else { element.value = value; }
              element.dispatchEvent(new Event('input',{bubbles:true}));
              element.dispatchEvent(new Event('change',{bubbles:true}));
              element.dispatchEvent(new KeyboardEvent('keyup',{bubbles:true}));
            }catch(e){ try{ element.value = value; element.dispatchEvent(new Event('input',{bubbles:true})); }catch(e2){} }
          }
          function docs(){
            var list = [document];
            var iframes = document.querySelectorAll('iframe');
            var cross = 0;
            for(var f=0; f<iframes.length; f++){
              try { var d = iframes[f].contentDocument; if(d){ list.push(d); } else { cross++; } }
              catch(e){ cross++; }
            }
            return {list:list, cross:cross, n:iframes.length};
          }
          function scoreInput(el){
            var s = 0;
            var ph = (el.placeholder||'').toLowerCase();
            var nm = (el.name||'').toLowerCase();
            var id = (el.id||'').toLowerCase();
            var cls = ((el.className&&el.className.baseVal)||el.className||'').toString().toLowerCase();
            var blob = ph+' '+nm+' '+id+' '+cls;
            if(/链接|link|url|http|粘贴|paste|视频|video|分享/.test(blob)) s += 5;
            var type = (el.getAttribute('type')||'text').toLowerCase();
            if(type==='url'||type==='text'||type==='search') s += 1;
            if(el.tagName==='TEXTAREA') s += 1;
            return s;
          }
          function candidates(){
            var d = docs(); var out = [];
            var sels = ['input[type="text"]','input[type="url"]','input[type="search"]','input:not([type])','textarea','[contenteditable="true"]','[contenteditable=""]'];
            for(var di=0; di<d.list.length; di++){
              for(var si=0; si<sels.length; si++){
                var els = d.list[di].querySelectorAll(sels[si]);
                for(var i=0;i<els.length;i++){ out.push(els[i]); }
              }
            }
            return out;
          }
          function btnText(b){
            return (((b.textContent||'') + ' ' + (b.getAttribute('aria-label')||'')).replace(/\\s+/g,' ').trim());
          }
          function clickBtn(b, tag){
            var t = btnText(b);
            try{ b.click(); }catch(e){}
            post('triggered: ' + tag + ' "' + t + '"');
          }
          function trigger(el){
            var btns = document.querySelectorAll('button');
            // 第一轮：只认明确的「解析」按钮（英文区 Parse Video / 中文区 开始解析）。
            // 旧逻辑用宽松正则（含 go/search/submit）取第一个命中按钮，英文区容易误点
            // 登录 / Google 等按钮导致跳出解析流程，故改为严格优先。
            var strict = /^\\s*(parse(\\s+video)?|start\\s+pars(e|ing)|开始解析|解析|去水印)\\s*$/i;
            for(var k=0;k<btns.length;k++){
              if(strict.test(btnText(btns[k]))){ clickBtn(btns[k], 'button'); return; }
            }
            var form = el.form || (el.closest ? el.closest('form') : null);
            if(form){ try{ if(form.requestSubmit){ form.requestSubmit(); } else { form.submit(); } }catch(e){} post('triggered: form submit'); return; }
            // 第二轮：宽松匹配兜底，但排除登录/注册类按钮
            var loose = /解析|parse|下载|download|开始|获取|提取|去水印|search|submit/i;
            var skip = /log\\s?in|sign\\s?in|login|register|google|facebook|apple|微信|登录|注册/i;
            for(var m=0;m<btns.length;m++){
              var t = btnText(btns[m]);
              if(loose.test(t) && !skip.test(t)){ clickBtn(btns[m], 'button(loose)'); return; }
            }
            try{ el.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,bubbles:true})); post('triggered: Enter key'); }catch(e){}
          }
          // ===== 省解析点数：观察站点是否已发出解析请求；已发出就绝不重复点「解析」 =====
          var parseAt = 0;
          function isParseApi(u){ return /\\/api\\/parse(\\?|$)/.test(String(u || '')); }
          try{
            var of2 = window.fetch;
            if(of2){
              window.fetch = function(){
                try{
                  var a2 = arguments[0];
                  var u2 = (typeof a2 === 'string') ? a2 : ((a2 && a2.url) || '');
                  if(isParseApi(u2)){ parseAt = Date.now(); post('PARSE_REQ'); }
                }catch(e){}
                return of2.apply(this, arguments);
              };
            }
          }catch(e){}
          try{
            var oo2 = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(m, u){
              try{ if(isParseApi(u)){ parseAt = Date.now(); post('PARSE_REQ'); } }catch(e){}
              return oo2.apply(this, arguments);
            };
          }catch(e){}
          function parseFired(){ return parseAt > 0; }

          var tries = 0;
          var retriggered = false;
          function attempt(){
            tries++;
            var cands = candidates();
            if(cands.length === 0){
              if(tries < 25){ setTimeout(attempt, 400); return; }
              var d = docs();
              post('NO_INPUT_FOUND iframeCount='+d.n+' crossOrigin='+d.cross);
              return;
            }
            cands.sort(function(a,b){ return scoreInput(b)-scoreInput(a); });
            var el = cands[0];
            setNativeValue(el, LINK);
            post('INPUT_FOUND tag='+el.tagName+' ph='+(el.placeholder||'')+' name='+(el.name||'')+' valueSet='+(el.value||el.textContent||'')+' candCount='+cands.length);
            if(parseFired()){ post('SKIP_TRIGGER parse-already-in-flight'); return; }
            trigger(el);
            // 300ms：站点若把输入框改写/清空，只补值，不再点第二次「解析」
            //（旧逻辑这里会再点一次，一次解析可能消耗两份点数）
            setTimeout(function(){
              var cur = (el.value||'') || (el.textContent||'');
              if(cur !== LINK){ setNativeValue(el, LINK); post('RESET valueSet='+cur); }
            }, 300);
            // 1500ms：确实一直没发出解析请求时，才补点一次（最多一次）
            setTimeout(function(){
              if(parseFired()){ post('SKIP_RETRIGGER parse-in-flight'); return; }
              if(retriggered) return;
              retriggered = true;
              trigger(el);
              post('RETRIGGER once');
            }, 1500);
          }
          attempt();
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}
