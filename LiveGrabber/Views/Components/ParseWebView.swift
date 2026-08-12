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
        || /xhscdn\\.com|sns-video/i.test(p.host);
  }
  function scanDoc(doc, imgs, vids){
    if(!doc) return;
    var im = doc.images || [];
    for(var i=0;i<im.length;i++){
      var el = im[i];
      var s = el.src || el.currentSrc || el.getAttribute('src');
      if(!isImg(s)) continue;
      var w = el.naturalWidth || el.width || el.clientWidth || 0;
      if(w>0 && w<60) continue;            // 排除过小图标/UI
      if(imgs.indexOf(s)<0) imgs.push(s);
    }
    var vs = doc.querySelectorAll ? doc.querySelectorAll('video') : [];
    for(var j=0;j<vs.length;j++){
      var v = vs[j];
      var src = v.src || v.currentSrc
              || (v.querySelector && v.querySelector('source') ? v.querySelector('source').src : '')
              || '';
      if(!isVid(src)) continue;
      if(src.indexOf('blob:')===0) continue;
      if(vids.indexOf(src)<0) vids.push(src);
    }
  }
  function collect(){
    var imgs = [], vids = [];
    scanDoc(document, imgs, vids);
    try{
      var frames = document.querySelectorAll('iframe');
      for(var f=0; f<frames.length; f++){
        var d; try{ d = frames[f].contentDocument; }catch(e){ continue; }
        if(d) scanDoc(d, imgs, vids);
      }
    }catch(e){}
    return {images: imgs, videos: vids};
  }
  var lastSig = '';
  function tick(){
    var m = collect();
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
    /// 是否后台隐藏模式：隐藏模式下拦截一切离开解析主域的跨域导航（ceee6d9 修复）
    let hidden: Bool

    /// 是否抖音链接：抖音走独立脚本（捕获多清晰度直链），其他平台用通用扫描脚本，互不影响
    private var isDouyin: Bool {
        guard let l = prefillLink?.lowercased(), !l.isEmpty else { return false }
        return l.contains("douyin") || l.contains("iesdouyin")
    }

    func makeCoordinator() -> WebViewCoordinator {
        WebViewCoordinator(onMediaParsed: onMediaParsed, prefillLink: prefillLink,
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
         hidden: Bool,
         baseHost: String) {
        self.onMediaParsed = onMediaParsed
        self.prefillLink = prefillLink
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
            print("[ParseWebView][JS] \(message.body)")
            return
        }
        if message.name == "appCapture" {
            guard let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String, type == "media",
                  let images = dict["images"] as? [String] else { return }
            let pageReferer = dict["referer"] as? String

            // 两种 videos 格式：通用脚本回 [String]；抖音脚本回 [{previewURL,qualities,referer}]
            var parsedVideos: [ParsedVideo] = []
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
                    parsedVideos.append(ParsedVideo(previewURL: p, qualities: quals,
                                                    referer: Self.refererForCDN(p, pageReferer: vReferer)))
                }
            } else if let plain = dict["videos"] as? [String] {
                for u in plain where !u.isEmpty {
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
