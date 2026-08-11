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
    /// 扫描到结果页的媒体列表时回调（图片直链 + 视频条目 + 页面 referer）
    var onMediaParsed: ([String], [ParsedVideo], String?) -> Void = { _, _, _ in }
    var onImport: () -> Void = {}
    var onClose: () -> Void = {}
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
                    hidden: true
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
                        hidden: false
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

/// 注入到网页的媒体扫描脚本：
/// 抖音等站点只有点击「下载 / 复制」按钮后才会生成真实直链（初始 HTML 不含具体 URL），
/// 因此脚本会拦截 fetch / XHR / 剪贴板 / a.click / window.open，并自动点击各视频卡片的
/// 下载 / 复制按钮来「触发」直链生成，再把抓取到的直链按清晰度标签关联到对应视频卡片，
/// 结构化回传 App（集合变化时才回传），由原生页展示并供用户选择。
private let mediaScanScript = #"""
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
        || /xhscdn\.com|sns-img|sns-video/i.test(p.host);
  }
  function isVid(u){
    if(!u || u.indexOf('blob:')===0 || u.indexOf('data:')===0) return false;
    try{ var p = new URL(u, location.href); }catch(e){ return false; }
    var path = p.pathname.toLowerCase();
    var ext = path.indexOf('.')>=0 ? path.split('.').pop() : '';
    return ['mp4','mov','m4v','webm'].indexOf(ext) >= 0
        || /xhscdn\.com|sns-video/i.test(p.host)
        || /365yg\.com|bytecdn|douyin|tiktok|muscdn|tos-cn|bytedance|ibytedtos/i.test(p.host);
  }
  function extractUrlsFromText(txt){
    var out = [];
    var re = /https?:\/\/[^\\s"'<>\\)]+/g;
    var m;
    while((m = re.exec(txt))){ var u = m[0]; if(isVid(u)) out.push(u); }
    return out;
  }

  // 全局抓取缓冲：点击按钮后生成的真实直链都进这里，再关联到对应卡片
  window.__lgReveal = { cards:{}, active:null, pendingLabel:null, pendingTimer:null };
  function capturedUrl(u){
    u = (u||'').trim();
    if(!u || u.indexOf('blob:')===0) return;
    if(!isVid(u)) return;
    try{
      if(window.__lgReveal.active && window.__lgReveal.pendingLabel){
        var c = window.__lgReveal.cards[window.__lgReveal.active];
        if(c){ c.qualities[window.__lgReveal.pendingLabel] = u; c.sizes[window.__lgReveal.pendingLabel] = window.__lgReveal.pendingSize || null; post('REVEAL '+window.__lgReveal.pendingLabel+' -> '+u.slice(0,50)); }
      } else if(window.__lgReveal.active){
        var cc = window.__lgReveal.cards[window.__lgReveal.active];
        if(cc){ if(!cc.pool) cc.pool = []; if(cc.pool.indexOf(u)<0) cc.pool.push(u); if(!cc.poolSizes) cc.poolSizes=[]; if(cc.poolSizes.indexOf(u)<0) cc.poolSizes.push(window.__lgReveal.pendingSize || null); }
      }
    }catch(e){}
  }
  function clearPending(){
    window.__lgReveal.pendingLabel = null;
    window.__lgReveal.pendingSize = null;
    if(window.__lgReveal.pendingTimer){ clearTimeout(window.__lgReveal.pendingTimer); window.__lgReveal.pendingTimer = null; }
  }
  function setPending(label, size){
    window.__lgReveal.pendingLabel = label;
    window.__lgReveal.pendingSize = size || null;
    if(window.__lgReveal.pendingTimer) clearTimeout(window.__lgReveal.pendingTimer);
    window.__lgReveal.pendingTimer = setTimeout(clearPending, 1200);
  }

  // 拦截 fetch（抖音直链常经由接口返回）
  try{
    var _fetch = window.fetch ? window.fetch.bind(window) : null;
    if(_fetch){
      window.fetch = function(input, init){
        return _fetch(input, init).then(function(resp){
          var u = (typeof input === 'string') ? input : (input && input.url) || '';
          if(isVid(u)) capturedUrl(u);
          try{ if(isVid(resp.url)) capturedUrl(resp.url); }catch(e){}
          try{
            var ct = (resp.headers && resp.headers.get) ? resp.headers.get('content-type') : '';
            if(ct && ct.indexOf('json')>=0){
              resp.clone().text().then(function(t){ extractUrlsFromText(t).forEach(function(x){ capturedUrl(x); }); }).catch(function(){});
            }
          }catch(e){}
          return resp;
        }, function(err){ return Promise.reject(err); });
      };
    }
  }catch(e){}
  // 拦截 XHR
  try{
    var _open = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function(method, url){ this.__lgUrl = url; return _open.apply(this, arguments); };
    var _send = XMLHttpRequest.prototype.send;
    XMLHttpRequest.prototype.send = function(){
      var self = this;
      this.addEventListener('load', function(){
        if(isVid(self.__lgUrl)) capturedUrl(self.__lgUrl);
        try{
          var ct = self.getResponseHeader ? self.getResponseHeader('content-type') : '';
          if(ct && ct.indexOf('json')>=0){ extractUrlsFromText(self.responseText||'').forEach(function(x){ capturedUrl(x); }); }
        }catch(e){}
      });
      return _send.apply(this, arguments);
    };
  }catch(e){}
  // 拦截剪贴板（「复制」按钮会把直链写入剪贴板）
  try{
    var _wt = navigator.clipboard.writeText.bind(navigator.clipboard);
    navigator.clipboard.writeText = function(t){ capturedUrl(String(t)); return _wt(t); };
  }catch(e){}
  // 拦截 a.click 与 window.open：仅后台（隐藏）模式拦截媒体直链并阻止跳转；其余情况正常放行，避免破坏站点导航
  try{
    var _anchorClick = HTMLAnchorElement.prototype.click;
    HTMLAnchorElement.prototype.click = function(){
      var href = this.href || this.getAttribute('href') || '';
      if(window.__lgAllowReveal === true && href && /https?:/.test(href) && isVid(href)){ capturedUrl(href); return; }
      return _anchorClick.apply(this, arguments);
    };
    var _openw = window.open;
    window.open = function(u){
      var s = String(u || '');
      if(window.__lgAllowReveal === true && s && /https?:/.test(s) && isVid(s)){ capturedUrl(s); return null; }
      return _openw.apply(window, arguments);
    };
  }catch(e){}

  // 拦截 location 跳转 / 赋值：部分站点「下载」按钮直接 location.href = 直链（或 assign / replace），
  // 旧逻辑只拦了 a.click / window.open，漏掉这条路径，导致真实直链被导航守卫取消而抓取不到。
  // 同样仅在后台（隐藏）模式拦截，可见模式保持站点原生行为。
  try{
    var _locHref = Object.getOwnPropertyDescriptor(window.Location.prototype, 'href');
    if(_locHref && _locHref.set){
      Object.defineProperty(window.Location.prototype, 'href', {
        configurable: true,
        get: _locHref.get,
        set: function(v){
          var s = String(v);
          if(window.__lgAllowReveal === true && /^https?:\/\//i.test(s) && isVid(s)){ capturedUrl(s); post('LOC ' + s.slice(0,50)); return; }
          return _locHref.set.call(this, v);
        }
      });
    }
  }catch(e){}
  try{
    var _locAssign = window.Location.prototype.assign;
    window.Location.prototype.assign = function(u){ var s = String(u||''); if(window.__lgAllowReveal === true && s && isVid(s)){ capturedUrl(s); return; } return _locAssign.call(this, u); };
    var _locReplace = window.Location.prototype.replace; window.Location.prototype.replace = function(u){ var s = String(u||''); if(window.__lgAllowReveal === true && s && isVid(s)){ capturedUrl(s); return; } return _locReplace.call(this, u); };
  }catch(e){}
  // 监听 copy 事件：部分站点「复制」按钮用 document.execCommand('copy')，异步剪贴板 API 拦截不到
  try{
    document.addEventListener('copy', function(e){
      var t = '';
      try{ t = (window.getSelection() && window.getSelection().toString()) || ''; }catch(_){}
      if(!t && e.clipboardData){ try{ t = e.clipboardData.getData('text') || e.clipboardData.getData('text/plain') || ''; }catch(_){} }
      extractUrlsFromText(t).forEach(function(x){ capturedUrl(x); });
    });
  }catch(e){}
  // 供原生导航守卫回传被拦截的媒体直链（兜底：万一 JS 没拦住 location 跳转）
  window.__lgNavCapture = function(u){ capturedUrl(String(u)); };

  // 供原生调用：在 WebView 自身上下文内发起媒体请求（自动携带 WebView 的 Cookie / 会话态），
  // 以 base64 分块回传字节流，彻底绕开原生 URLSession / AVPlayer 因缺失鉴权上下文（签名 URL、站点会话 Cookie 等）导致的 403。
  function _lgBytesToBase64(bytes){
    var bin = '';
    var chunk = 0x8000;
    for(var i=0;i<bytes.length;i+=chunk){ bin += String.fromCharCode.apply(null, bytes.subarray(i, i+chunk)); }
    return btoa(bin);
  }
  window.__lgFetchMedia = function(urlStr, referer, tag){
    try{
      var headers = {};
      if(referer) headers['Referer'] = referer;
      fetch(urlStr, { method:'GET', headers: headers, credentials:'include' })
        .then(function(resp){
          if(!resp.ok){ window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, error:'HTTP '+resp.status}); return; }
          var total = parseInt((resp.headers && resp.headers.get) ? resp.headers.get('content-length') : '0', 10) || 0;
          window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, total:total});
          var reader = resp.body.getReader();
          var received = 0;
          function pump(){
            return reader.read().then(function(result){
              if(result.done){ window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, done:true, received:received}); return; }
              received += result.value.length;
              var b64 = _lgBytesToBase64(result.value);
              window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, chunk:b64, received:received});
              return pump();
            });
          }
          return pump();
        })
        .catch(function(err){ window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, error:String(err)}); });
    }catch(e){ window.webkit.messageHandlers.lgMedia.postMessage({tag:tag, error:String(e)}); }
  };

  function qualityLabel(txt){
    var m = txt.match(/(\d{3,4})\s*p/); if(m) return m[1]+'p';
    if(/超高清|原画|蓝光/.test(txt)) return '超高清';
    if(/高清/.test(txt)) return '高清';
    if(/标清/.test(txt)) return '标清';
    if(/无水印/.test(txt)) return '无水印';
    return null;
  }
  // 从按钮文本提取文件大小（如 "1080P (12.3MB)" / "下载 5.6M"），用于「超过 10M 不自动播放」判断与 UI 展示
  function fileSizeFromText(txt){
    var m = txt.match(/(\d+(?:\.\d+)?)\s*(KB|MB|GB|TB|K|M|G|T)/i);
    if(m){ return m[1] + m[2].toUpperCase(); }
    return null;
  }
  function findCard(el){
    var c = el;
    for(var i=0;i<6 && c;i++){
      if(c.classList && (c.classList.contains('group')||c.classList.contains('relative')||c.classList.contains('card'))) return c;
      c = c.parentElement;
    }
    return el.parentElement || el;
  }

  // 自动点击各视频卡片的下载 / 复制按钮，触发真实直链生成（用串行队列 + 标签关联，避免错乱）
  window.__lgClickQueue = [];
  window.__lgClicking = false;
  function enqueueReveal(){
    if(window.__lgAllowReveal === false) return;   // 可见模式不自动点击，避免误触发真实下载
    var vs = document.querySelectorAll('video');
    for(var j=0;j<vs.length;j++){
      var v = vs[j];
      var src = v.src || v.currentSrc || '';
      if(!isVid(src)) continue;
      var card = findCard(v);
      if(!card || card.__lgRevealed) continue;
      card.__lgRevealed = true;
      var id = 'c' + (window.__lgCardIdx = (window.__lgCardIdx||0)+1);
      card.__lgId = id;
      window.__lgReveal.cards[id] = { preview: src, poster: (v.poster||''), qualities:{}, sizes:{}, pool:[], poolSizes:[] };
      var nodes = card.querySelectorAll('a,button');
      for(var i=0;i<nodes.length;i++){
        var n = nodes[i];
        var txt = ((n.textContent||'')+' '+(n.getAttribute('aria-label')||'')).replace(/\s+/g,' ').trim();
        if(/音频|提取/.test(txt)) continue;
        if(!/下载|复制|无水印/.test(txt)) continue;
        var label = qualityLabel(txt) || ('画质'+(Object.keys(window.__lgReveal.cards[id].qualities).length+1));
        var fs = fileSizeFromText(txt);
        window.__lgClickQueue.push({cardId:id, btn:n, label:label, size:fs});
      }
    }
    if(!window.__lgClicking) processQueue();
  }
  function processQueue(){
    if(window.__lgClickQueue.length===0){ window.__lgClicking = false; return; }
    window.__lgClicking = true;
    var job = window.__lgClickQueue.shift();
    window.__lgReveal.active = job.cardId;
    setPending(job.label, job.size);
    try{ job.btn.click(); }catch(e){ post('click failed: '+e); }
    setTimeout(processQueue, 350);
  }

  function scanDocImages(doc, imgs){
    if(!doc) return;
    var im = doc.images || [];
    for(var i=0;i<im.length;i++){
      var el = im[i];
      var s = el.src || el.currentSrc || el.getAttribute('src');
      if(!isImg(s)) continue;
      var w = el.naturalWidth || el.width || el.clientWidth || 0;
      if(w>0 && w<60) continue;
      if(imgs.indexOf(s)<0) imgs.push(s);
    }
  }
  // 收集视频：① 页面上 src 就是直链的 <video>；② 自动点击「下载/复制」按钮后揭示出真实直链的卡片
  // （抖音常见：video.src 初始非直链，需点击「复制/复制无水印链接」才生成直链，故单独遍历已揭示卡片）
  function collectVideos(){
    var items = [];
    var seen = {};
    var vs = document.querySelectorAll ? document.querySelectorAll('video') : [];
    for(var j=0;j<vs.length;j++){
      var v = vs[j];
      var src = v.src || v.currentSrc
              || (v.querySelector && v.querySelector('source') ? v.querySelector('source').src : '')
              || '';
      if(!isVid(src) || src.indexOf('blob:')===0) continue;
      items.push({preview: src, qualities:[{label:'默认', url:src, size:null}], cover:(v.poster||''), referer: location.href});
      seen[src] = true;
    }
    for(var cid in window.__lgReveal.cards){
      if(!Object.prototype.hasOwnProperty.call(window.__lgReveal.cards, cid)) continue;
      var c = window.__lgReveal.cards[cid];
      var qs = [];
      for(var k in c.qualities){ if(Object.prototype.hasOwnProperty.call(c.qualities,k)) qs.push({label:k, url:c.qualities[k], size:(c.sizes?c.sizes[k]:null)}); }
      if(qs.length===0 && c.pool && c.pool.length){
        for(var p=0;p<c.pool.length;p++){ qs.push({label:'画质'+(p+1), url:c.pool[p], size:(c.poolSizes&&c.poolSizes[p])||null}); }
      }
      if(qs.length===0) continue;  // 没有真实直链则不展示（避免占位空白）
      var preview = (qs[0] && qs[0].url) || (isVid(c.preview)?c.preview:'');
      if(!preview || seen[preview]) continue;
      var cover = (c.poster && !isVid(c.poster)) ? c.poster : '';
      items.push({preview: preview, qualities: qs, cover: cover, referer: location.href});
    }
    return items;
  }
  function collect(){
    var imgs = [];
    scanDocImages(document, imgs);
    var items = collectVideos();
    try{ enqueueReveal(); }catch(e){}
    return {images: imgs, videoItems: items};
  }
  var lastSig = '';
  function tick(){
    var m = collect();
    var sig = m.images.join('|') + '##' + m.videoItems.map(function(it){ return it.preview + '|' + it.qualities.map(function(q){return q.url;}).join(','); }).join('##');
    if(sig === lastSig) return;
    if(m.images.length === 0 && m.videoItems.length === 0) return;
    lastSig = sig;
    post('MEDIA images=' + m.images.length + ' videos=' + m.videoItems.length);
    try{
      window.webkit.messageHandlers.appCapture.postMessage({
        type: 'media', images: m.images, videoItems: m.videoItems, referer: location.href
      });
    }catch(e){}
  }
  setInterval(tick, 700);
  setTimeout(tick, 400);
})();
"""#

/// 将 JS 回传的单个视频字典转换为 ParsedVideo（含多清晰度变体）。
private func parseVideoItem(_ dict: [String: Any]) -> ParsedVideo? {
    guard let preview = dict["preview"] as? String, !preview.isEmpty else { return nil }
    let referer = dict["referer"] as? String
    let cover = dict["cover"] as? String
    let rawQualities = dict["qualities"] as? [[String: Any]] ?? []
    let qualities: [VideoQuality] = rawQualities.compactMap { q in
        guard let url = q["url"] as? String, !url.isEmpty else { return nil }
        let label = (q["label"] as? String)?.trimmingCharacters(in: .whitespaces) ?? "默认"
        let size = q["size"] as? String
        return VideoQuality(label: label.isEmpty ? "默认" : label, url: url, fileSize: size)
    }
    return ParsedVideo(previewURL: preview, qualities: qualities, referer: referer, coverURL: cover)
}

struct WebViewRepresentable: UIViewRepresentable {
    let url: URL
    let prefillLink: String?
    let store: WebViewStore
    let onMediaParsed: ([String], [ParsedVideo], String?) -> Void
    /// 是否后台隐藏模式：仅隐藏模式下才自动点击下载/复制按钮来揭示真实直链（可见模式下不自动点，避免误触发真实下载）
    let hidden: Bool

    func makeCoordinator() -> WebViewCoordinator {
        WebViewCoordinator(onMediaParsed: onMediaParsed, prefillLink: prefillLink,
                           hidden: hidden, baseHost: url.host ?? "")
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // 注入媒体扫描脚本（documentEnd，页面脚本之后）
        let userScript = WKUserScript(source: mediaScanScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)
        // 标记是否隐藏模式：控制是否自动点击按钮揭示直链
        let flagScript = WKUserScript(source: "window.__lgAllowReveal = \(hidden ? "true" : "false");", injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(flagScript)
        config.userContentController.add(context.coordinator, name: "appDebug")
        config.userContentController.add(context.coordinator, name: "appCapture")
        config.userContentController.add(context.coordinator, name: "lgMedia")
        let wv = WKWebView(frame: .zero, configuration: config)
        // 伪装成移动端 Safari，避免被站点识别成 WebView 而拦截
        wv.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"
        wv.navigationDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = true
        store.webView = wv
        // 记录 WebView 引用，供原生在原生请求失败时通过 WebView 自身上下文取流（携带其会话 Cookie，最贴近浏览器）
        MediaFetchBridge.shared.webView = wv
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
    private var didPrefill = false
    private let prefillLink: String?
    /// 已回传的媒体集合签名，避免重复弹出原生页
    private var lastSig: String?
    /// 是否后台隐藏模式：隐藏模式下拦截一切离开主域的跨域导航，避免自动点击按钮跳到广告/下载中转页后 DOM 变空白
    private let hidden: Bool
    /// 解析主域（如 "dy.kukutool.com"）：隐藏模式下仅允许该域（含子域）内的导航
    private let baseHost: String

    init(onMediaParsed: @escaping ([String], [ParsedVideo], String?) -> Void,
         prefillLink: String?,
         hidden: Bool,
         baseHost: String) {
        self.onMediaParsed = onMediaParsed
        self.prefillLink = prefillLink
        self.hidden = hidden
        self.baseHost = baseHost
    }

    // MARK: - WKScriptMessageHandler（接收诊断 / 媒体列表）

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "appDebug" {
            print("[ParseWebView][JS] \(message.body)")
            return
        }
        if message.name == "lgMedia" {
            if let dict = message.body as? [String: Any] {
                MediaFetchBridge.shared.handle(message: dict)
            }
            return
        }
        if message.name == "appCapture" {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String, type == "media",
                  let images = dict["images"] as? [String] else { return }
            let rawItems = dict["videoItems"] as? [[String: Any]] ?? []
            let referer = dict["referer"] as? String
            let videos = rawItems.compactMap { parseVideoItem($0) }
            let sig = images.joined(separator: "|") + "##" + videos.map { v in
                v.previewURL + "|" + v.qualities.map(\.url).joined(separator: ",")
            }.joined(separator: "##")
            guard sig != lastSig else { return }
            lastSig = sig
            print("[ParseWebView][Media] images=\(images.count) videos=\(videos.count) referer=\(referer ?? "")")
            // 抓取 WebView 的站点 Cookie（与解析同域），供原生下载 / 播放携带，消除「网页端 OK / App 端 403」
            if let wv = message.webView {
                wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                    MediaCookieJar.shared.store(cookies)
                    DispatchQueue.main.async { [weak self] in
                        self?.onMediaParsed(images, videos, referer)
                    }
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.onMediaParsed(images, videos, referer)
                }
            }
        }
    }

    // MARK: - 自动填入并触发解析（best-effort + 诊断回传）

    /// 拦截导航到裸媒体文件 / 视频 CDN：自动点击下载/复制按钮可能触发 `location.href=直链` 或 a 默认跳转，
    /// 这里直接取消，避免隐藏 WebView 离开解析页（直链已由 JS 拦截抓取）。
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
        if Self.isMediaNavigation(url) {
            // 直链被导航守卫拦截，但需把 URL 回传给 JS 收集（自动点击可能经由 location 跳转触发真实直链）
            if let data = try? JSONSerialization.data(withJSONObject: [url.absoluteString]),
               let arrStr = String(data: data, encoding: .utf8), arrStr.count >= 2 {
                let jsLiteral = String(arrStr.dropFirst().dropLast())
                let js = "try{window.__lgNavCapture(\(jsLiteral));}catch(e){}"
                webView.evaluateJavaScript(js, completionHandler: nil)
            }
            decisionHandler(.cancel)
            return
        }
        if hidden {
            // 后台解析模式：除已知媒体直链外，再拦截一切离开解析主域的跨域导航
            // （自动点击「下载」按钮可能跳到下载中转页 / 广告页，跳走后 DOM 变空白会回传空结果覆盖真实结果）。
            // 子资源（图片 / 脚本）加载走资源加载代理而非导航代理，不受影响。
            if let host = url.host, !baseHost.isEmpty, host.hasSuffix(baseHost) {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
            return
        }
        decisionHandler(.allow)
    }

    private static func isMediaNavigation(_ url: URL) -> Bool {
        let path = url.path.lowercased()
        let ext = path.contains(".") ? (path.split(separator: ".").last.map(String.init) ?? "") : ""
        if ["mp4", "mov", "m4v", "webm"].contains(ext) { return true }
        let host = url.host?.lowercased() ?? ""
        return ["365yg.com", "bytecdn", "douyin", "tiktok", "muscdn", "tos-cn",
                "bytedance", "ibytedtos", "alicdn", "xhscdn", "sns-video"].contains(where: { host.contains($0) })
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
            if(/链接|link|url|http|粘贴|视频|video|分享/.test(blob)) s += 5;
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
          function trigger(el){
            var form = el.form || (el.closest ? el.closest('form') : null);
            if(form){ try{ if(form.requestSubmit){ form.requestSubmit(); } else { form.submit(); } }catch(e){} post('triggered: form submit'); return; }
            var btns = document.querySelectorAll('button');
            for(var k=0;k<btns.length;k++){
              var t = ((btns[k].textContent||'') + ' ' + (btns[k].getAttribute('aria-label')||'')).trim();
              if(/解析|parse|下载|download|开始|获取|提取|去水印|go|search|submit/i.test(t)){ try{btns[k].click();}catch(e){} post('triggered: button "'+t+'"'); return; }
            }
            try{ el.dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',code:'Enter',keyCode:13,bubbles:true})); post('triggered: Enter key'); }catch(e){}
          }
          var tries = 0;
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
            trigger(el);
            setTimeout(function(){
              if((el.value||'') !== LINK && (el.textContent||'') !== LINK){
                setNativeValue(el, LINK);
                post('RESET valueSet='+(el.value||el.textContent||''));
                trigger(el);
              }
            }, 300);
          }
          attempt();
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }
}
