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
                    onMediaParsed: onMediaParsed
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
                        onMediaParsed: onMediaParsed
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

/// 注入到网页的媒体扫描脚本：扫描结果页里的所有 <img> 直链与 <video> 直链，
/// 并对每个 video 卡片额外抓取「多清晰度下载」按钮（href / data-url / data-src / onclick 中的直链 + 清晰度标签），
/// 结构化回传 App（仅在集合变化时回传一次），由原生页展示并供用户选择。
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
        || /xhscdn\\.com|sns-video/i.test(p.host)
        || /365yg\\.com|bytecdn|douyin|tiktok|muscdn|tos-cn/i.test(p.host);
  }
  function nodeUrl(n){
    if(!n || !n.getAttribute) return '';
    var u = n.getAttribute('href') || n.getAttribute('data-url') || n.getAttribute('data-src') || n.getAttribute('data-link') || '';
    if(!u){
      var oc = n.getAttribute('onclick') || '';
      var m = oc.match(/https?:\\/\\/[^\\s'"\\)]+/);
      if(m) u = m[0];
    }
    if(!u){
      var inner = n.querySelector && n.querySelector('[href],[data-url],[data-src]');
      if(inner){ u = inner.getAttribute('href') || inner.getAttribute('data-url') || inner.getAttribute('data-src') || ''; }
    }
    return (u||'').replace(/['"\\)\\s]+$/,'');
  }
  function qualityLabel(txt){
    var m = txt.match(/(\\d{3,4})\\s*p/); if(m) return m[1]+'p';
    if(/超高清|原画|蓝光/.test(txt)) return '超高清';
    if(/高清/.test(txt)) return '高清';
    if(/标清/.test(txt)) return '标清';
    if(/无水印/.test(txt)) return '无水印';
    return null;
  }
  function fileSize(txt){
    var m = txt.match(/\\(([\\d.]+\\s*MB)\\)/); return m ? m[1].trim() : null;
  }
  function findCard(el){
    var c = el;
    for(var i=0;i<6 && c;i++){
      if(c.classList && (c.classList.contains('group')||c.classList.contains('relative')||c.classList.contains('card'))) return c;
      c = c.parentElement;
    }
    return el.parentElement || el;
  }
  function extractQualities(card){
    var out = []; var seen = {};
    var nodes = card.querySelectorAll ? card.querySelectorAll('a,button') : [];
    for(var i=0;i<nodes.length;i++){
      var n = nodes[i];
      var txt = ((n.textContent||'').replace(/\\s+/g,' ')).trim();
      if(/复制|音频|提取音频|提取/.test(txt)) continue;   // 跳过「复制链接」「提取音频」等按钮
      var url = nodeUrl(n);
      if(!isVid(url)) continue;
      if(seen[url]) continue; seen[url]=1;
      out.push({label: qualityLabel(txt) || ('画质'+(out.length+1)), url:url, size: fileSize(txt)});
    }
    return out;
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
  function pushVideo(items, v){
    if(!v) return;
    var src = v.src || v.currentSrc
            || (v.querySelector && v.querySelector('source') ? v.querySelector('source').src : '')
            || '';
    if(!isVid(src) || src.indexOf('blob:')===0) return;
    var qs = extractQualities(findCard(v));
    if(qs.length===0) qs = [{label:'默认', url:src, size:null}];
    items.push({preview: src, qualities: qs, referer: location.href});
  }
  function collect(){
    var imgs = [];
    scanDocImages(document, imgs);
    var items = [];
    var vs = document.querySelectorAll ? document.querySelectorAll('video') : [];
    for(var j=0;j<vs.length;j++){
      pushVideo(items, vs[j]);
    }
    try{
      var frames = document.querySelectorAll('iframe');
      for(var f=0; f<frames.length; f++){
        var d; try{ d = frames[f].contentDocument; }catch(e){ continue; }
        if(d){
          scanDocImages(d, imgs);
          var ivs = d.querySelectorAll ? d.querySelectorAll('video') : [];
          for(var k=0;k<ivs.length;k++){
            pushVideo(items, ivs[k]);
          }
        }
      }
    }catch(e){}
    return {images: imgs, videoItems: items};
  }
  var lastSig = '';
  function tick(){
    var m = collect();
    var sig = m.images.join('|') + '##' + m.videoItems.map(function(it){return it.preview;}).join('|');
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
"""

/// 将 JS 回传的单个视频字典转换为 ParsedVideo（含多清晰度变体）。
private func parseVideoItem(_ dict: [String: Any]) -> ParsedVideo? {
    guard let preview = dict["preview"] as? String, !preview.isEmpty else { return nil }
    let referer = dict["referer"] as? String
    let rawQualities = dict["qualities"] as? [[String: Any]] ?? []
    let qualities: [VideoQuality] = rawQualities.compactMap { q in
        guard let url = q["url"] as? String, !url.isEmpty else { return nil }
        let label = (q["label"] as? String)?.trimmingCharacters(in: .whitespaces) ?? "默认"
        let size = q["size"] as? String
        return VideoQuality(label: label.isEmpty ? "默认" : label, url: url, fileSize: size)
    }
    return ParsedVideo(previewURL: preview, qualities: qualities, referer: referer)
}

struct WebViewRepresentable: UIViewRepresentable {
    let url: URL
    let prefillLink: String?
    let store: WebViewStore
    let onMediaParsed: ([String], [ParsedVideo], String?) -> Void

    func makeCoordinator() -> WebViewCoordinator {
        WebViewCoordinator(onMediaParsed: onMediaParsed, prefillLink: prefillLink)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // 注入媒体扫描脚本（documentEnd，页面脚本之后）
        let userScript = WKUserScript(source: mediaScanScript, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)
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

    init(onMediaParsed: @escaping ([String], [ParsedVideo], String?) -> Void,
         prefillLink: String?) {
        self.onMediaParsed = onMediaParsed
        self.prefillLink = prefillLink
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
            let rawItems = dict["videoItems"] as? [[String: Any]] ?? []
            let referer = dict["referer"] as? String
            let videos = rawItems.compactMap { parseVideoItem($0) }
            let sig = images.joined(separator: "|") + "##" + videos.map(\.previewURL).joined(separator: "|")
            guard sig != lastSig else { return }
            lastSig = sig
            print("[ParseWebView][Media] images=\(images.count) videos=\(videos.count) referer=\(referer ?? "")")
            DispatchQueue.main.async { [weak self] in
                self?.onMediaParsed(images, videos, referer)
            }
        }
    }

    // MARK: - 自动填入并触发解析（best-effort + 诊断回传）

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
