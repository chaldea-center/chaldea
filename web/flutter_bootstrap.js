(function(){
var self=this||{};try{self.WeakRef=WeakRef,self.FinalizationGroup=FinalizationGroup}catch(e){!function(e,t){var i=new e;function n(e){i.set(this,e)}t(n.prototype,{deref:{value:function(){return i.get(this)}}});var a=new e;function r(e){a.set(this,[])}t(r.prototype,{register:{value:function(e,t){var i=a.get(this);i.indexOf(t)<0&&i.push(t)}},unregister:{value:function(e,t){var i=a.get(this),n=i.indexOf(t);return-1<n&&i.splice(n,1),-1<n}},cleanupSome:{value:function(e){e(a.get(this))}}}),self.WeakRef=n,self.FinalizationGroup=r}(WeakMap,Object.defineProperties)}
})();

{{flutter_js}}
{{flutter_build_config}}

_flutter.buildConfig.builds[0].mainJsPath = "/main.dart.js?v=MAIN_DART_JS_VERSION";

const _host = window.location.hostname.toLowerCase();
window.isCNHost =
  "true" === window.localStorage.getItem("useProxy") ||
  _host.startsWith("cn.") ||
  -1 !== "narumi.cc".indexOf(_host) ||
  -1 !== ["localhost"].indexOf(_host);

(async function () {
  const officialFontBaseUrl = "https://fonts.gstatic.com/s/";
  const proxyFontBaseUrl =
      "https://worker.chaldea.center/proxy/raw/https/fonts.gstatic.com/s/";

  let fontFallbackBaseUrl = proxyFontBaseUrl;
  
  if(window.isCNHost) {
    fontFallbackBaseUrl = proxyFontBaseUrl
  } else {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 500);
   
    try {
      await fetch(officialFontBaseUrl, {
        method: "HEAD",
        mode: "no-cors",
        signal: controller.signal,
      });
      fontFallbackBaseUrl = officialFontBaseUrl;
      console.log("Use official Google Font url");
    } catch (_) {
      // Use the proxy when the primary host is unavailable or times out.
      console.log("Use fallback Google Font url");
    } finally {
      clearTimeout(timeout);
    }
  }

  // console.log("Google font base url: "+ fontFallbackBaseUrl)

  const userConfig = {
    // scripts/patch_web_build.dart moves the SDK's canvaskit directory here.
    canvasKitBaseUrl: "/canvas/",
    renderer: "canvaskit",
    fontFallbackBaseUrl,
  };

  _flutter.loader.load({
    config: userConfig,
  });
})();
