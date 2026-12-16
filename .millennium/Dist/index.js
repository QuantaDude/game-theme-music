const MILLENNIUM_IS_CLIENT_MODULE=!0,pluginName="game-theme-music";(window.PLUGIN_LIST||={})[pluginName]||={},window.MILLENNIUM_SIDEBAR_NAVIGATION_PANELS||={};let PluginEntryPointMain=function(){return function(e,t,n,a){"use strict";function o(...e){console.log("[GameThemeMusic]",...e)}function i(...e){console.error("[GameThemeMusic]",...e)}const r=a.callable(pluginName,"GetSettings"),l=a.callable(pluginName,"SaveSettings"),s=a.callable(pluginName,"ListTracks"),c=a.callable(pluginName,"GetTrackInfo"),u=a.callable(pluginName,"ReadTrackChunk"),d=a.callable(pluginName,"OpenMusicFolder"),p=a.callable(pluginName,"AutoFetchTrack"),h=a.callable(pluginName,"GetFetchStatus"),__toolStatus=a.callable(pluginName,"GetToolStatus"),__toolUpdate=a.callable(pluginName,"UpdateTools"),__gamesList=a.callable(pluginName,"ListGames"),__trackSource=a.callable(pluginName,"SetTrackSource"),__trackWrite=a.callable(pluginName,"WriteTrackChunk"),__trackRemove=a.callable(pluginName,"RemoveTrack"),__gameEnabled=a.callable(pluginName,"SetGameEnabled"),__gameFetchStatus=a.callable(pluginName,"GetFetchStatus");function m(e,t){return new Promise((n,a)=>{const o=setTimeout(()=>a(new Error(`no answer within ${t}ms`)),t);e.then(e=>{clearTimeout(o),n(e)},e=>{clearTimeout(o),a(e)})})}async function f(e,t,n={}){const a=n.timeoutMs??3e4,o=n.retries??1;let r="backend returned nothing";for(let n=0;n<=o;n+=1)try{const n=await m(e(),a);if(null==n){r="backend returned nothing";continue}const o=JSON.parse(n);return o.success?o.data??null:(i(t,o.error??"unknown backend error"),null)}catch(e){r=e}return i(t,r),null}function y(e){return f(()=>c({app_id:e}),"GetTrackInfo",{timeoutMs:15e3,retries:2})}function g(e,t){return f(()=>u({app_id:e,offset:t}),"ReadTrackChunk")}function w(e){return f(()=>h({app_id:e}),"GetFetchStatus",{timeoutMs:15e3,retries:0})}const b={volume:.3,loop:!0,fades:!0,fadeInMs:900,fadeOutMs:1200,autoPauseOnLaunch:!0,resumeAfterGame:!1,hotkey:"Ctrl+Alt+M",debug:!1,autoFetch:!0,fetchWithYtdlp:!0,ytdlpCommand:"yt-dlp",manageTools:!0,ytdlpAutoUpdate:!0,bundleFfmpeg:!0};let x={...b};const v=new Set;function k(){return x}function S(e){x={...e};for(const e of v)try{e(x)}catch(e){o("settings listener failed",e)}var t;t=x,f(()=>l({settings_json:JSON.stringify(t)}),"SaveSettings")}async function M(){const e=await f(()=>r(),"GetSettings");e&&(x={...b,...e}),o("settings loaded:",x)}function _(e){return v.add(e),()=>v.delete(e)}const I=/\/assets\/(\d+)/;let N=null;function F(e){try{return window.appStore?.GetAppOverviewByAppID?.(e)?.display_name||void 0}catch{return}}function A(e,t){const n=e.querySelector(t);if(!n)return null;const a=(n.src||"").match(I);return a?parseInt(a[1],10):null}function j(){const e=window.__ROUTER_HOOK_INSTANCE;if(!e||"function"!=typeof e.addPatch)return null;const t=e=>{const t=e?.children?.props?.renderFunc;if(t){const n=t;e.children.props.renderFunc=(...e)=>{const t=n(...e),a=t?.props?.children?.props?.overview;var o;return a?.appid&&(o=a.appid,a.display_name,N=o),t}}return e};try{e.addPatch("/library/app/:appid",t,4)}catch{return null}return()=>{try{e.removePatch?.("/library/app/:appid",t,4)}catch{}}}const C={info:"rgba(102, 192, 244, 0.9)",success:"rgba(140, 213, 124, 0.9)",error:"rgba(232, 110, 111, 0.95)"};let T=null,L=null,O=null;function P(e){e!==T&&($(),T=e)}function $(){if(O&&(clearTimeout(O),O=null),L){try{L.remove()}catch{}L=null}}function D(e,t="info",n=6e3){const a=function(){if(!T?.body)return null;if(L&&L.isConnected&&L.ownerDocument===T)return L;$();const e=T.createElement("div");e.setAttribute("data-gtm-status","");const t=e.style;return t.position="fixed",t.left="16px",t.bottom="16px",t.maxWidth="440px",t.background="rgba(21, 28, 36, 0.94)",t.color="#cfd8de",t.border="1px solid rgba(255, 255, 255, 0.09)",t.borderLeft=`3px solid ${C.info}`,t.borderRadius="4px",t.padding="8px 14px",t.fontSize="12px",t.fontFamily='"Motiva Sans", Arial, sans-serif',t.lineHeight="1.45",t.boxShadow="0 2px 12px rgba(0, 0, 0, 0.55)",t.zIndex="2147483000",t.pointerEvents="none",t.opacity="0",t.transition="opacity 0.25s ease",T.body.appendChild(e),L=e,e}();a&&(a.textContent=`Game Theme Music — ${e}`,a.style.borderLeftColor=C[t]??C.info,O&&(clearTimeout(O),O=null),a.style.opacity="1",null!==n&&(O=setTimeout(()=>{O=null,L&&(L.style.opacity="0")},n)))}const E=new Map,G=new Set,B=new Set;function R(e){return new Promise(t=>setTimeout(t,e))}let U=null,K=null,W=null,z=null,V=null,q=null,H="idle",Y=null,J=0,Z=0,X=null,Q=0,ee=null,te=null;const ne=new Set;function ae(...e){k().debug&&o(...e)}function oe(){return U??window}function ie(e){const t=F(e);return t?`"${t}"`:`app ${e}`}async function re(e,t){if(G.has(e)||B.has(e))return!1;if(!k().autoFetch)return!1;G.add(e);try{const n=ie(e);o(`no local track for ${e} - searching for a theme automatically`),D(`searching a theme for ${n}…`,"info",null);const a=await function(e,t){return f(()=>p({app_id:e,game_name:t??""}),"AutoFetchTrack",{timeoutMs:2e4,retries:0})}(e,F(e)??"");if(!a||!a.ok){const t=a?.reason??"theme fetch failed";return o(`could not fetch a theme for ${e}: ${t}`),B.add(e),D(`no theme found for ${n} — ${t}`,"error",12e3),!1}if(a.cached)return E.delete(e),!0;const i=await async function(e,t){const n=Date.now()+39e4;let a=!1,o=0;for(;Date.now()<n;){if(t())return null;if(await R(2500),t())return null;const n=await w(e);if(n){if("done"===n.state)return n;if("failed"===n.state)return n;if("fetching"===n.state&&(a=!0,o=0),"none"===n.state){if(a)return{state:"failed",reason:"the download was interrupted (backend reloaded?)"};if(o+=1,o>=12)return{state:"failed",reason:"the download never started"}}}}return{state:"failed",reason:"the download took too long"}}(e,t);if(t())return!1;if(i&&"done"===i.state){E.delete(e);const t=i.title?`"${i.title}"`:i.file??"";return D(`theme ready (${i.source??"download"}): ${t}`,"success",5e3),o(`theme fetched via ${i.source??"download"}: `+(i.title?`"${i.title}" `:"")+`(${i.file??"?"})`),!0}const r=i?.reason??"the download was cancelled";return o(`could not fetch a theme for ${e}: ${r}`),B.add(e),D(`no theme found for ${n} — ${r}`,"error",12e3),!1}finally{G.delete(e)}}async function le(e,t){const n=E.get(e);if(n)return{appId:e,mime:n.mime,bytes:n.bytes};let a=await y(e);if(a&&a.enabled===!1)return ne.has(e)||(ne.add(e),o("theme music is off for app "+e),D("theme music is off for "+ie(e),"info",6e3)),null;if(a&&a.found||t()||await re(e,t)&&(a=await y(e)),!(a&&a.found&&a.mime&&a.size&&a.enabled!==!1))return ne.has(e)||(ne.add(e),o(`no theme track for app ${e} - add music/${e}.mp3 to the plugin's music folder`),k().autoFetch||D(`no local theme for ${ie(e)} (auto-fetch is off)`,"info",8e3)),null;const r=[];let l=0,s=a.mime,c=0;for(;c<200;){c+=1;const t=await g(e,l);if(!t||"string"!=typeof t.data||0===t.data.length)return i("failed to read track chunk at offset",l),null;if(r.push(t.data),s=t.mime||s,l+=t.length,t.eof)break}const u=function(e){const t=oe().atob(e),n=new Uint8Array(t.length);for(let e=0;e<t.length;e+=1)n[e]=t.charCodeAt(e);return n}(r.join(""));if(0===u.length)return i("track arrived empty for",e),null;if(E.size>=6){const t=E.keys().next();t.done||t.value===e||E.delete(t.value)}return E.set(e,{mime:s,bytes:u}),ae(`loaded theme ${e} (${(u.length/1048576).toFixed(2)} MiB)`),{appId:e,mime:s,bytes:u}}function se(){return K?K.volume:z?z.gain.gain.value:0}function ce(e){const t=Math.max(0,Math.min(1,e));if(K&&(K.volume=t),z)try{z.gain.gain.value=t}catch{}}function ue(){ee&&(clearInterval(ee),ee=null),te&&(clearTimeout(te),te=null)}function de(e,t,n){if(__way=null,__wakeWay(),ue(),!Number.isFinite(t)||t<=0)return ce(e),void n?.();const a=se(),o=Date.now();ee=setInterval(()=>{const i=Math.min(1,(Date.now()-o)/t);ce(a+(e-a)*i),i>=1&&(ue(),n?.())},50),te=setTimeout(()=>{ee&&(ue(),ce(e),n?.())},t+2500)}let __way=null,__wayWake=null,__toolWake=null,__toolShownAt=0;
// Lets the loader that waits for the old theme's fade continue.
function __wakeWay(){__wayWake&&(__wayWake(),__wayWake=null)}
// Another game was selected (or its theme is missing): fade the current theme
// out exactly like a library leave does - de to zero, then pe(). __way just
// marks "that fade is running" (de clears it: any other fade takes over).
function __makeWay(){const e=k(),t=e.fades?e.fadeOutMs:0;__way=null;
  if("playing"!==H||!K&&!z||!(t>0)||se()<=0)return pe(),void(H="idle");
  de(0,t,()=>{__way=null,__wakeWay(),pe(),H="idle"}),__way=!0}
// The new game has no theme: whatever is still audible fades out the same way.
function __giveUp(){__way||__makeWay()}
// me() waits here until the old theme is silent, so the new one starts on
// silence, like after a library leave. The fade's end wakes the wait, the
// 250 ms watchdog guards a lost wake, and no wait outlives 15 seconds.
async function __waitWay(n){
  const e=Date.now()+15e3;
  for(;n===Q&&Date.now()<e;){
    if(__way){
      if("playing"!==H)return;                   // muted / auto-paused meanwhile
      await new Promise(t=>{__wayWake=t,setTimeout(t,250)});
      __wayWake=null;
      continue
    }
    if("playing"!==H||!K&&!z||se()<=0)return;    // silent or stopped: nothing in the way
    __makeWay();                                  // another fade took the timer over
    if(!__way)return
  }
}
// What a finished tool job adds up to, for the note; seen = this client watched it run.
function __toolEnd(e,t){
  const n=e.ytdlp||{},a=e.ffmpeg||{},o=[],i=[],r=n=>n?"yt-dlp "+n:"yt-dlp",l=n=>n?"ffmpeg "+n:"ffmpeg";
  "downloaded"===n.action&&o.push(r(n.version)),"updated"===n.action&&i.push(r(n.version)),
  "downloaded"===a.action&&o.push(l(a.version)),"updated"===a.action&&i.push(l(a.version));
  if("failed"===e.last_status||"failed"===n.action||"failed"===a.action){
    const t=[ "failed"===n.action?n.message:"","failed"===a.action?a.message:""].filter(Boolean).join(" - ")||e.message||"see .tools.log in the bin folder";
    return{text:"the bundled tools could not be set up - "+t,kind:"error",ms:12e3}}
  if(o.length||i.length){
    const e=o.length?o.join(" and ")+" downloaded":"",t=i.length?i.join(" and ")+(o.length?" updated too":" updated"):"";
    return{text:[e,t].filter(Boolean).join(", ")+(n.present?" - themes can be fetched":""),kind:"success",ms:6e3}}
  return t&&"up-to-date"===n.action?{text:r(n.version)+" is up to date",kind:"info",ms:4e3}:null}
// A result note from the theme search (theme ready / no theme found - ...) keeps
// its time: a tool progress line never replaces it while it is on screen. Since
// the line is written again at every poll, it is back once that note fades.
function __noteHeld(){return !!O&&!!(L&&L.isConnected)}
// Polls the tool job and mirrors it in the library note: the progress while it
// runs, the outcome when it ends. A kick polls right away (window attached,
// panel button).
async function __toolLoop(){let e=!1;for(;;){
  let t=5e3;   // 5 s when idle; 1.5 s while a job runs
  if(Se)try{
    const n=await f(()=>__toolStatus({probe:!1}),"GetToolStatus",{timeoutMs:2e4,retries:0});
    if(n&&n.job){
      const a=n.job;
      if(a.running){
        e=!0,t=1500;
        const o=a.activity||("http"===a.stage?"downloading the bundled tools through Millennium's http module":"setting up the bundled tools ("+__fmtSince(a.seconds)+")");
        __noteHeld()||D(o,"info",null)
      }else{
        const o=1e3*(n.ytdlp&&n.ytdlp.at||0);
        if(e||o>Date.now()-9e5&&o!==__toolShownAt){
          const t=__toolEnd(n,e);
          t&&(D(t.text,t.kind,t.ms),__toolShownAt=o||__toolShownAt)
        }
        e=!1
      }
    }
  }catch(t){i("tool note failed",t)}
  await new Promise(e=>{const n=setTimeout(()=>{__toolWake=null,e()},t);__toolWake=()=>{__toolWake=null,clearTimeout(n),e()}})
}}
function __toolKick(){__toolWake&&__toolWake()}
// The game selected last, kept for the settings panel's per-game target.
let __lastGame=null;
// v1.6.0: the watched window minimized (or closed) - the theme fades out and
// pauses; visible again - it fades back in where it was. Mirrors the launch
// auto-pause: same fade engine, same position bookkeeping, its own state so
// the launch/mute flows can tell them apart.
let __wasHidden=!1,__visDoc=null;
function __onVis(){__visDoc&&("hidden"===__visDoc.visibilityState?__onHidden():__onShown())}
function __watchVisibility(e){__unwatchVisibility();__visDoc=e;try{e.addEventListener("visibilitychange",__onVis)}catch{}}
function __unwatchVisibility(){if(__visDoc){try{__visDoc.removeEventListener("visibilitychange",__onVis)}catch{}}__visDoc=null}
function __onHidden(){
  if("playing"!==H||!K&&!z)return void(__wasHidden=!1);
  __wasHidden=!0;
  J=K?K.currentTime:he();
  H="windowHidden";
  const e=k(),t=e.fades?e.fadeOutMs:0;
  if(t>0&&se()>0)de(0,t,()=>{try{K?.pause()}catch{}});
  else{ce(0);try{K?.pause()}catch{}}
  ae("window hidden - pausing theme at",J.toFixed(2),"s")
}
function __onShown(){
  const e=__wasHidden;__wasHidden=!1;
  if(!e)return;
  if("windowHidden"!==H)return;               // something else took over meanwhile
  const t=k();
  if(null==Ie||!q||q.appId!==Ie){              // the selection moved while hidden: start over
    H="idle";try{Ie=null,Ce()}catch{}
    return
  }
  H="playing";
  K?K.play().then(()=>de(t.volume,t.fades?t.fadeInMs:0)).catch(e=>{i("could not resume after the window returned",e),H="windowHidden"}):me(Ie,J)
}
// A closed watched window: no hook exists, so the 1 s selection poll checks.
function __windowGone(){
  try{
    if(!Se)return!1;
    if(_e&&_e.closed)return!0;
    const e=Se.body;
    return !e||!1===e.isConnected
  }catch{return!0}
}
// Drop everything the frontend remembers about a game, then re-select it:
// the player re-asks the backend, so a toggle, an override or an upload is
// heard at once (used by the panel's per-game section).
function __kickGame(e){
__themeAsk.delete(e), __themeOn.has(e) && __askTheme(e);
"muted" === H && q && q.appId === e && pe();
  try{E.delete(e),ne.delete(e),B.delete(e),G.delete(e)}catch(t){}
  null!=e&&e===Ie&&(Ie=null,Ce())
}
// bytes -> base64 for the panel's file upload (chunked, because
// String.fromCharCode takes a limited number of arguments).
function __b64enc(e){let t="";for(let n=0;n<e.length;n+=32768)t+=String.fromCharCode.apply(null,e.subarray(n,Math.min(n+32768,e.length)));return btoa(t)}
function pe(){if(ue(),K){try{K.pause()}catch{}K=null}if(W){try{oe().URL.revokeObjectURL(W)}catch{}W=null}if(z){try{z.source.stop()}catch{}try{z.ctx.close()}catch{}z=null}V=null,q=null}function he(){if(!z||!V)return 0;const e=Math.max(0,z.ctx.currentTime-V.at),t=V.offset+e;return V.duration>0?t%V.duration:t}async function me(e,t){if(!Number.isFinite(e)||e<=0)return;Y=e,X=null,__makeWay();const n=++Q,a=await le(e,()=>n!==Q);if(n!==Q)return void ae("stale load discarded for",e);if(!a)return void __giveUp();await __waitWay(n);if(n!==Q)return void ae("stale hand-over discarded for",e);if("idle"!==H)return void ae("theme not started for",e,"- the player is",H);pe();const r=k(),l=oe();try{const o=new l.Blob([a.bytes],{type:a.mime}),i=l.URL.createObjectURL(o),s=new l.Audio(i);if(s.loop=r.loop,s.volume=0,t&&Number.isFinite(t)&&t>0)try{s.currentTime=t}catch{}return K=s,W=i,q=a,await s.play(),n!==Q?(s.pause&&s.pause(),void ae("stale play discarded for",e)):(H="playing",de(r.volume,r.fades?r.fadeInMs:0),__wasHidden&&__onHidden(),void ae("playing theme via <audio> for",e))}catch(t){const n=t?.name??"";if(ae("<audio> playback failed:",n,t),pe(),"NotAllowedError"===n)return X=e,H="idle",void o("autoplay blocked by the client - the theme will start on your next click or keypress")}try{const o=l.AudioContext||l.webkitAudioContext;if(!o)throw new Error("AudioContext is unavailable in this context");const i=new o,s=await i.decodeAudioData(a.bytes.slice().buffer);if(n!==Q){try{i.close()}catch{}return}const c=i.createBufferSource();c.buffer=s,c.loop=r.loop;const u=i.createGain();u.gain.value=0,c.connect(u),u.connect(i.destination);const d=t&&Number.isFinite(t)&&t>0?t%(s.duration||1):0;c.start(0,d),V={at:i.currentTime,offset:d,duration:s.duration||0};try{await i.resume()}catch{}z={ctx:i,source:c,gain:u},q=a,H="playing",de(r.volume,r.fades?r.fadeInMs:0),ae("playing theme via WebAudio for",e)}catch(t){i("could not play the theme for",e,t),pe(),H="idle"}}function fe(e=!0){Y=null,X=null,++Q,__way=null,__wakeWay(),O&&(clearTimeout(O),O=null),L&&(L.style.opacity="0");const t=k(),n=e&&t.fades?t.fadeOutMs:0;if("idle"===H||!K&&!z)return pe(),void(H="idle");n>0&&se()>0?de(0,n,()=>{pe(),H="idle"}):(pe(),H="idle")}function ye(){return"playing"===H}_(e=>{K&&(K.loop=e.loop),z&&(z.source.loop=e.loop),"playing"===H&&de(e.volume,250)});let ge=null,we=null,be=null,xe=null,ve=null,ke=null,Se=null,Me=null,_e=null,Ie=null,Ne=null;function Fe(e){const t=function(e){const t=e.trim().toLowerCase().split("+").map(e=>e.trim()).filter(Boolean);if(0===t.length)return null;const n={ctrl:!1,alt:!1,shift:!1,meta:!1,key:""};for(const e of t)"ctrl"===e||"control"===e?n.ctrl=!0:"alt"===e?n.alt=!0:"shift"===e?n.shift=!0:"meta"===e||"win"===e||"super"===e||"cmd"===e?n.meta=!0:n.key=e;return n.key?n:null}(k().hotkey);if(!t)return!1;const n=(e.key||"").toLowerCase(),a=e.code||"";return!(n!==t.key&&a!==`Key${t.key.toUpperCase()}`&&a!==`Digit${t.key}`)&&(t.ctrl===(e.ctrlKey||!1)&&t.alt===e.altKey&&t.shift===e.shiftKey&&t.meta===e.metaKey)}function Ae(e){try{const t=window.SteamUIStore,n=t?.RunningApps;if(n&&"function"==typeof n[Symbol.iterator])for(const t of n){const n=Number(t?.appid??t?.m_unAppID??("number"==typeof t?t:0));if(Number.isFinite(n)&&0!==n){if((n<0?n>>>0:n)===e)return!0}}}catch{}try{const t=window.SteamClient?.Apps,n="function"==typeof t?.GetRunningAppIDs?t.GetRunningAppIDs():"function"==typeof t?.GetRunningApps?t.GetRunningApps():null;if(Array.isArray(n))for(const t of n){const n=Number(t?.appid??t?.m_unAppID??("number"==typeof t?t:0));if(Number.isFinite(n)&&0!==n){if((n<0?n>>>0:n)===e)return!0}}}catch{}try{const t=window.appStore?.GetAppOverviewByAppID?.(e);if(t&&4===t.eDisplayStatus)return!0}catch{}return!1}function je(){if(null==Ie)return;const e=k();if(ye()&&e.autoPauseOnLaunch&&Ae(Ie))return o("the selected game is running - auto-pausing the theme"),Ne=Ie,void function(){if("playing"!==H)return;const e=k();J=K?K.currentTime:he(),H="launchPaused";const t=e.fades?e.fadeOutMs:0;if(t>0&&se()>0)de(0,t,()=>{try{K?.pause()}catch{}});else{ce(0);try{K?.pause()}catch{}}ae("auto-paused for launch at",J.toFixed(2),"s")}();var t;Ne!==Ie||ye()||"muted"===H||Ae(Ie)||(e.resumeAfterGame&&(o("game quit and the same game is still selected - resuming theme"),t=Ie,"launchPaused"===H&&q&&q.appId===t&&(K?(H="playing",K.play().then(()=>de(k().volume,k().fades?k().fadeInMs:0)).catch(e=>{i("could not resume after launch",e),H="launchPaused"})):me(t,J))),Ne=null)}async function Ce(){if(__windowGone()&&("playing"===H||"windowHidden"===H))return o("the watched window is gone - fading the theme out"),void fe(!0);if(!Se||!Me)return;const e=function(e,t){if("desktop"===t){try{const e=window.MainWindowBrowserManager?.m_lastLocation?.pathname;if(e){const t=String(e).match(/\/app\/(\d+)/);return t?parseInt(t[1],10):null}}catch{}try{const e=(window.location.hash||"").match(/\/app\/(\d+)/);if(e)return parseInt(e[1],10)}catch{}const t=e.querySelector(".NZMJ6g2iVnFsOOp-lDmIP");if(!t)return null;const n=t.querySelector('a[href*="store.steampowered.com/app/"], a[href*="steamcommunity.com/app/"]');if(n){const e=(n.href||"").match(/\/app\/(\d+)/);if(e)return parseInt(e[1],10)}return null}if(N)return N;const n=A(e,"._3NBxSLAZLbbbnul8KfDFjw._2dzwXkCVAuZGFC-qKgo8XB")||A(e,'img.HNbe3eZf6H7dtJ042x1vM[src*="library_hero"]');if(n)return n;try{const e=window.MainWindowBrowserManager?.m_lastLocation?.pathname;if(e){const t=String(e).match(/\/app\/(\d+)/);if(t)return parseInt(t[1],10)}}catch{}return null}(Se,Me);if(e===Ie)return;if(Ie=e,Ne=null,null==e)return o("selection cleared - stopping theme"),void fe(!0);const t=F(e);__lastGame=e,o("game selected:",e,t?`"${t}"`:"(unknown name)"),await async function(e){if("muted"===H)return Y=e,void ae("staying muted; selected theme is now",e);await me(e)}(e)}// v1.7.0: theme music toggle in the game page's Play bar. A plain DOM button
// placed beside the gear and wearing the gear's own classes, so whatever theme
// styles the gear styles it too.
const __themeOn = new Map(), // app id -> enabled
  __themeAsk = new Map(), // app id -> time of the last state request
  __themeSaving = new Set();
let __noBarSince = 0;
// Steam's hashed class names change between client builds: ask Millennium for
// the current map and keep the known hashes as a fallback.
function __barClasses() {
  let m;
  try {
    m = a.playSectionClasses || a.findClassModule?.((e) => e.PlayBarDetailLabel);
  } catch {}
  const sel = (...n) => [...new Set(n.filter(Boolean))].map((e) => "." + e).join(",");
  return {
    box: sel(m?.AppButtonsContainer, "lO1IF132jJ1gc9yz2HYvV"),
    button: sel(m?.MenuButton, "_3qDWQGB0rtwM3qpXTb11Q-"),
    active: m?.MenuActive,
  };
}
// The watched document plus any desktop main window Steam knows about (the
// fallback attach may be watching a document that is not the visible one).
function __toggleDocs() {
  const docs = new Set(Se ? [Se] : []);
  try {
    for (const p of window.g_PopupManager?.GetPopups?.() ?? []) {
      const n = p?.m_strName ?? "";
      n.startsWith("SP ") && !n.includes("BPM") && p.m_popup?.document && docs.add(p.m_popup.document);
    }
  } catch {}
  return docs;
}
function __removeToggles() {
  __noBarSince = 0;
  for (const doc of __toggleDocs()) doc.querySelectorAll("[data-gtm-toggle]").forEach((e) => e.remove());
}
// Music note; "off" adds a slash across it.
const __NOTE = '<circle cx="8.5" cy="17.5" r="4"/><path d="M10.5 3H19v5h-6.5v9.5h-2z"/>',
  __SLASH = '<path d="M2.7 4.1 4.1 2.7 21.3 19.9 19.9 21.3z"/>';
function __paintToggle(btn, id) {
  const on = __themeOn.get(id),
    state = `${id}:${on}`;
  if (btn.dataset.gtmState === state) return; // no DOM writes, no observer loop
  btn.dataset.gtmState = state;
  btn.dataset.gtmApp = String(id);
  btn.title =
    void 0 === on ? "Theme music" : `Theme music is ${on ? "on" : "off"} for this game - click to turn it ${on ? "off" : "on"}`;
  btn.setAttribute("aria-label", "Theme music");
  btn.setAttribute("aria-pressed", String(!1 !== on));
  const svg = btn.querySelector("svg");
  svg.innerHTML = !1 === on ? __NOTE + __SLASH : __NOTE;
  svg.style.opacity = !1 === on ? "0.55" : "1";
}
function __makeToggle(doc, gear, activeClass) {
  const btn = doc.createElement(gear.tagName.toLowerCase());
  btn.className = [...gear.classList].filter((e) => e !== activeClass && !e.startsWith("gpfocus")).join(" ");
  btn.setAttribute("data-gtm-button", "");
  if ("BUTTON" === btn.tagName) btn.type = "button";
  else {
    btn.setAttribute("role", "button");
    btn.tabIndex = 0;
    btn.addEventListener("keydown", (e) => {
      ("Enter" === e.key || " " === e.key) && (e.preventDefault(), btn.click());
    });
  }
  const NS = "http://www.w3.org/2000/svg",
    svg = doc.createElementNS(NS, "svg"),
    size = Math.round(gear.querySelector("svg")?.getBoundingClientRect().height || 0) || 18;
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("fill", "currentColor");
  svg.setAttribute("aria-hidden", "true");
  svg.setAttribute("width", String(size));
  svg.setAttribute("height", String(size));
  btn.appendChild(svg);
  btn.addEventListener("click", (e) => {
    e.preventDefault();
    e.stopPropagation();
    __flipTheme(Number(btn.dataset.gtmApp));
  });
  return btn;
}
// Idempotent; runs after DOM mutations and on the 1 s poll. Steam has two play
// bars (in-page and sticky), so every one of them gets a button.
function __syncToggle() {
  if ("desktop" !== Me || null == Ie) return void __removeToggles();
  const cls = __barClasses(),
    id = Ie;
  let found = !1;
  for (const doc of __toggleDocs())
    for (const box of doc.querySelectorAll(cls.box)) {
      let slot = box.querySelector("[data-gtm-toggle]");
      if (!slot) {
        const gear = [...box.querySelectorAll(cls.button)].find((e) => !e.closest("[data-gtm-toggle]"));
        if (!gear) continue;
        let anchor = gear;
        while (anchor.parentElement !== box) anchor = anchor.parentElement;
        const btn = __makeToggle(doc, gear, cls.active);
        slot = btn;
        if (anchor !== gear) {
          // the gear sits in a wrapper (spacing): give ours the same one
          slot = doc.createElement(anchor.tagName.toLowerCase());
          slot.className = anchor.className;
          slot.appendChild(btn);
        }
        slot.setAttribute("data-gtm-toggle", "");
        box.insertBefore(slot, anchor);
      }
      found = !0;
      __paintToggle(slot.matches("[data-gtm-button]") ? slot : slot.querySelector("[data-gtm-button]"), id);
    }
  if (found) {
    __noBarSince = 0;
    !__themeOn.has(id) && Date.now() - (__themeAsk.get(id) ?? 0) > 2e4 && __askTheme(id);
  } else if (!__noBarSince) __noBarSince = Date.now();
  else if (__noBarSince > 0 && Date.now() - __noBarSince > 8e3) {
    __noBarSince = -1;
    o("play bar not found - the theme toggle could not be added (Steam class names may have changed)");
  }
}
async function __askTheme(id) {
  __themeAsk.set(id, Date.now());
  const info = await y(id);
  info && (__themeOn.set(id, !1 !== info.enabled), __syncToggle());
}
async function __flipTheme(id) {
  const on = __themeOn.get(id);
  if (void 0 === on) return void __askTheme(id);
  if (__themeSaving.has(id)) return;
  __themeSaving.add(id);
  const res = await f(() => __gameEnabled({ app_id: id, enabled: !on }), "SetGameEnabled", {
    timeoutMs: 1e4,
    retries: 1,
  });
  __themeSaving.delete(id);
  if (!res) return void D("could not save the theme setting for " + ie(id), "error", 8e3);
  __themeOn.set(id, !on);
  __kickGame(id); // drops cached audio and re-selects: fades out or in now
  __syncToggle();
}
function Te(e,t){Le(),Se=e,Me=t,_e=e.defaultView??null,Ie=null,Ne=null,_e&&(U=_e),P(e),__watchVisibility(e),"bigpicture"===t&&(ke=j(),o(ke?"Big Picture route patch installed":"router hook unavailable - using image fallback only")),ge=new MutationObserver(()=>{Ce(),__syncToggle()}),e.body&&ge.observe(e.body,{childList:!0,subtree:!0}),we=setInterval(()=>{Ce(),__syncToggle()},1e3),be||(be=setInterval(je,3e3)),xe=e=>{Fe(e)&&(e.preventDefault(),e.stopPropagation(),function(){const e=k();if("playing"===H){if(Z=K?K.currentTime:he(),H="muted",e.fades&&e.fadeOutMs>0&&se()>0)de(0,e.fadeOutMs,()=>{try{K?.pause()}catch{}});else{ce(0);try{K?.pause()}catch{}if(z){try{z.source.stop()}catch{}try{z.ctx.close()}catch{}z=null,V=null}}return o("theme music muted"),!0}if("muted"===H){const t=Y;return null==t||t<=0?(H="idle",!1):(K&&q&&q.appId===t?(H="playing",ce(0),K.play().then(()=>de(e.volume,e.fades?e.fadeInMs:0)).catch(e=>{i("could not unmute",e),H="muted"})):me(t,Z),o("theme music unmuted"),!1)}}())},e.addEventListener("keydown",xe,!0),ve=()=>{!function(){if(null!=X){const e=X;return X=null,o("user interaction detected - starting theme"),void me(e)}z&&"playing"===H&&"suspended"===z.ctx.state&&z.ctx.resume().catch(()=>{})}()},e.addEventListener("pointerdown",ve,!0),o("watching the library for game selection ("+t+")"),Ce(),__syncToggle(),__toolKick()}function Le(){__removeToggles(),__unwatchVisibility(),ge&&(ge.disconnect(),ge=null),we&&(clearInterval(we),we=null),be&&(clearInterval(be),be=null),Se&&xe&&(Se.removeEventListener("keydown",xe,!0),xe=null),Se&&ve&&(Se.removeEventListener("pointerdown",ve,!0),ve=null),ke&&(ke(),ke=null),Se&&fe(!1),P(null),Se=null,Me=null,_e=null,Ie=null,Ne=null}// v1.9.0: narrow or portrait settings window. This code runs in another window
// than the panel, so measure through the element's own document.
const __NARROW_PX = 600;
function __useNarrow() {
  const [el, setEl] = n.useState(null),
    [narrow, setNarrow] = n.useState(!1);
  n.useEffect(() => {
    if (!el) return;
    const win = el.ownerDocument.defaultView;
    const check = () => {
      const w = el.clientWidth;
      setNarrow((w > 0 && w < __NARROW_PX) || win.innerHeight > win.innerWidth);
    };
    check();
    const ro = win.ResizeObserver ? new win.ResizeObserver(check) : null;
    ro?.observe(el);
    win.addEventListener("resize", check);
    return () => {
      ro?.disconnect();
      win.removeEventListener("resize", check);
    };
  }, [el]);
  return [setEl, narrow];
}
// v1.10.0: "Choose theme" dialog. A <dialog> in the panel's own document, so it
// needs no extra window and shares the panel's state.
const __ThemeDialog = ({ open, onClose, name, busy, message, percent, link, setLink, onLink, onFile }) => {
  const box = n.useRef(null),
    picker = n.useRef(null),
    [linkMode, setLinkMode] = n.useState(!1);
  n.useEffect(() => {
    const d = box.current;
    if (!d) return;
    if (open && !d.open) setLinkMode(!1), d.showModal();
    else if (!open && d.open) d.close();
  }, [open]);
  const line = { display: "flex", flexWrap: "wrap", gap: "8px", marginTop: "14px" },
    small = { width: "auto", minWidth: 0, padding: "6px 16px" },
    choice = { flex: "1 1 160px", minWidth: 0, height: "auto", padding: "18px 12px" },
    button = (label, onClick, style, off) => t.jsx(a.DialogButton, { onClick, style, disabled: off, children: label });
  return t.jsxs("dialog", {
    ref: box,
    "data-gtm-dialog": "",
    "aria-label": "Choose theme",
    onClose,
    onKeyDown: (e) => "Escape" === e.key && e.stopPropagation(), // close this, not Settings
    style: {
      width: "min(440px, calc(100% - 48px))", boxSizing: "border-box", padding: "20px", color: "#dcdedf",
      background: "#23262e", border: "1px solid rgba(255,255,255,0.12)", borderRadius: "4px",
    },
    children: [
      t.jsx("style", { children: "dialog[data-gtm-dialog]::backdrop{background:rgba(0,0,0,.65)}" }),
      t.jsx("div", { style: { fontSize: "16px", overflowWrap: "anywhere" }, children: "Theme for " + name }),
      linkMode
        ? t.jsxs("div", {
            children: [
              t.jsx("input", {
                type: "text",
                autoFocus: !0,
                value: link,
                disabled: busy,
                "aria-label": "Theme link",
                placeholder: "https://www.youtube.com/watch?v=...",
                onChange: (e) => setLink(e.target.value),
                onKeyDown: (e) => "Enter" === e.key && !busy && link.trim() && onLink(),
                style: {
                  width: "100%", boxSizing: "border-box", marginTop: "14px", padding: "8px", color: "#dcdedf",
                  background: "rgba(0,0,0,0.3)", border: "1px solid rgba(255,255,255,0.15)", borderRadius: "3px",
                },
              }),
              t.jsxs("div", {
                style: line,
                children: [
                  button("Set theme", () => onLink(), small, busy || !link.trim()),
                  button("Back", () => setLinkMode(!1), small, busy),
                ],
              }),
            ],
          })
        : t.jsxs("div", {
            style: line,
            children: [
              button("YouTube link", () => setLinkMode(!0), choice, busy),
              button("Browse files", () => ((picker.current.value = ""), picker.current.click()), choice, busy),
            ],
          }),
      t.jsx("input", {
        ref: picker,
        type: "file",
        accept: ".mp3,.ogg,.m4a,.flac,.wav,.opus,.aac,.webm,audio/*",
        onChange: onFile,
        style: { display: "none" },
      }),
      message &&
        t.jsx("div", {
          role: "status",
          style: { marginTop: "14px", fontSize: "12px", color: "#8f98a0", overflowWrap: "anywhere" },
          children: message + (null != percent ? " " + percent + "%" : ""),
        }),
      t.jsx("div", { style: { ...line, justifyContent: "flex-end" }, children: button("Close", onClose, small) }),
    ],
  });
};
// v1.8.0: the per-game list, searchable and paged.
let __pageSize = 5; // remembered until Steam restarts
const __smallBtn = { width: "auto", minWidth: 0, flex: "0 0 auto", padding: "2px 10px", fontSize: "11px" };
const __TrackList = ({ games, busy, nameOf, sizeOf, onToggle, onRemove, narrow }) => {
  const [query, setQuery] = n.useState(""),
    [size, setSize] = n.useState(__pageSize),
    [wanted, setPage] = n.useState(0);
  const q = query.trim().toLowerCase(),
    hits = games.filter((g) => !q || String(g.app_id).includes(q) || (F(g.app_id) ?? "").toLowerCase().includes(q)),
    pages = Math.max(1, Math.ceil(hits.length / size)),
    page = Math.min(wanted, pages - 1), // removing the last row steps back a page
    first = page * size,
    rows = hits.slice(first, first + size);
  const row = { display: "flex", gap: "8px", alignItems: "center", padding: "4px 0", flexWrap: narrow ? "wrap" : "nowrap" },
    lead = narrow ? "1 1 100%" : 1, // takes a whole line when narrow
    pager = narrow ? { ...__smallBtn, flex: "1 1 0" } : __smallBtn;
  const button = (label, onClick, extra) =>
    t.jsx(a.DialogButton, { onClick, style: __smallBtn, ...extra, children: label }, label);
  return t.jsxs("div", {
    style: { fontSize: "12px", color: "#8f98a0", padding: "8px 0" },
    children: [
      t.jsxs("div", {
        style: row,
        children: [
          t.jsx("input", {
            type: "search",
            value: query,
            placeholder: "Search by game name or app id",
            "aria-label": "Search themes",
            onChange: (e) => (setQuery(e.target.value), setPage(0)),
            style: {
              flex: lead, minWidth: 0, padding: "4px 8px", fontSize: "12px", color: "#cfd8de",
              background: "rgba(255,255,255,0.05)", border: "1px solid rgba(255,255,255,0.15)", borderRadius: "3px",
            },
          }),
          t.jsx("span", { children: "Per page" }),
          [5, 10, 15].map((v) =>
            button(v, () => ((__pageSize = v), setSize(v), setPage(0)), {
              "aria-pressed": size === v,
              style: size === v ? { ...__smallBtn, background: "#1a9fff", color: "#fff" } : __smallBtn,
            }),
          ),
        ],
      }),
      rows.map((g) =>
        t.jsxs(
          "div",
          {
            "data-gtm-row": g.app_id,
            style: row,
            children: [
              t.jsx("div", {
                style: { flex: lead, minWidth: 0, overflowWrap: "anywhere" },
                children: nameOf(g.app_id) + (g.file ? " — " + g.file + " (" + sizeOf(g.size) + ")" : " — no track file yet"),
              }),
              t.jsx("input", {
                type: "checkbox",
                checked: g.enabled !== !1,
                onChange: (e) => onToggle(g.app_id, e.target.checked),
                title: "Theme music on/off for this game",
                style: { width: "16px", height: "16px" },
              }),
              button("Remove", () => onRemove(g.app_id), { disabled: busy }),
            ],
          },
          g.app_id,
        ),
      ),
      t.jsxs("div", {
        style: row,
        children: [
          t.jsx("div", {
            style: { flex: lead },
            children: hits.length
              ? `${first + 1}-${first + rows.length} of ${hits.length} · page ${page + 1} of ${pages}`
              : `No games match "${query.trim()}"`,
          }),
          button("Previous", () => setPage(page - 1), { disabled: page === 0, style: pager }),
          button("Next", () => setPage(page + 1), { disabled: page >= pages - 1, style: pager }),
        ],
      }),
    ],
  });
};
const Oe={fontSize:"16px",fontWeight:"bold",textTransform:"uppercase",letterSpacing:"1px"},Pe={fontSize:"11px",color:"#8f98a0",padding:"4px 0 8px",borderBottom:"1px solid rgba(255,255,255,0.1)"},$e={width:"60px",padding:"4px 8px"};function De(e){const t=F(e.app_id);return t?`${t} (${e.app_id})`:`App ${e.app_id}`}const __TOOL_WORDS={downloaded:"downloaded",updated:"updated","up-to-date":"checked - up to date",failed:"update failed","needs-http":"downloaded through Millennium's http module"},__toolNoteStyle={fontSize:"12px",color:"#8f98a0",padding:"4px 0 8px",borderBottom:"1px solid rgba(255,255,255,0.1)"};
function __fmtSince(e){const t=Math.floor((e||0)/60),n=(e||0)%60;return t>0?`${t}m ${n}s`:`${n}s`}
// Status of one tool for the panel: "short" is the Field description (one
// line), "long" is an optional paragraph under the field.
function __toolLine(e,t){
  if(!e)return{short:"Loading…",long:""};
  const n=e[t]||{},a=e.job||{};
  if(a.running)return{short:`working - ${__fmtSince(a.seconds)}`,long:a.activity||("http"===a.stage?"downloading the file through Millennium's http module":"")};
  if(!n.present)return{short:"Not installed yet",long:n.message||""};
  const o=__TOOL_WORDS[n.action]||"",i=n.message||"",s=Number.isFinite(n.at)?` (${new Date(1e3*n.at).toLocaleString()})`:"";
  return{short:`Version ${n.version??"unknown"}`,long:[o,i].filter(Boolean).join(" - ")+s}}
// One-line result shown under the buttons: e = status[kind], t = "ytdlp"|"ffmpeg",
// n = whole status, a = the version before the click.
function __toolResult(e,t,n,a){
  const o="ytdlp"===t?"yt-dlp":"ffmpeg";
  if(!e)return`The backend did not report the state of ${o}`;
  if(!e.present)return e.message?`Not installed - ${e.message}`:"Not installed (see .tools.log in the bin folder)";
  const i=e.message||"";
  switch(e.action){
    case"downloaded":return a&&a===e.version?`${o} ${e.version} was downloaded again - this is the newest build available`:a?`${o} updated from ${a} to ${e.version}`:`${o} ${e.version} downloaded`;
    case"updated":return a&&a!==e.version?`${o} updated from ${a} to ${e.version}`:`${o} updated to ${e.version}`;
    case"up-to-date":return i||`${o} ${e.version} is already the newest release`;
    case"failed":return`Update failed - ${i||n.message||"see .tools.log in the bin folder"}`;
    case"needs-http":return`${o} is being downloaded through Millennium's http module - the result will appear in the status lines`;
    default:return i||n.message||(n.last_status==="failed"?"The last tool job failed - see .tools.log in the bin folder":"Nothing to do")}}
const Ee=()=>{const[dlgId,setDlgId]=n.useState(0);const[rootRef,narrow]=__useNarrow(),stack=narrow?{childrenLayout:"below",childrenContainerWidth:"max"}:{};const[e,o]=n.useState(()=>k()),[i,r]=n.useState([]),[l,c]=n.useState(""),[u,p]=n.useState("");const[toolInfo,setToolInfo]=n.useState(null),[toolBusy,setToolBusy]=n.useState(""),[toolNote,setToolNote]=n.useState(""),toolRef=n.useRef(null),toolMounted=n.useRef(!1);const[pgGames,setPgGames]=n.useState([]),[pgTarget,setPgTarget]=n.useState(""),[pgLink,setPgLink]=n.useState(""),[pgBusy,setPgBusy]=n.useState(!1),[pgMsg,setPgMsg]=n.useState(""),[pgPct,setPgPct]=n.useState(null),pgAlive=n.useRef(!1);n.useEffect(()=>{const e=_(e=>o({...e}));return M().then(()=>o({...k()})),e},[]);const h=async()=>{const e=await f(()=>s(),"ListTracks");e?(r(e.tracks),c(e.music_folder),p(`${e.tracks.length} theme track(s) detected`)):p("Could not read the music folder (backend not running?)")};n.useEffect(()=>{h()},[]);const m=e=>{const t={...k(),...e};o(t),S(t)};const loadTools=e=>f(()=>__toolStatus({probe:e===!0}),"GetToolStatus",{timeoutMs:2e4,retries:0}).then(e=>{null!==e&&(toolRef.current=e,toolMounted.current&&setToolInfo(e));return e});
n.useEffect(()=>(toolMounted.current=!0,loadTools(!0),()=>{toolMounted.current=!1}),[]);
const toolJobRunning=!!(toolInfo&&toolInfo.job&&toolInfo.job.running);
n.useEffect(()=>{const e=setInterval(()=>loadTools(!1),toolJobRunning?2e3:5e3);return()=>clearInterval(e)},[toolJobRunning]);
const updateTool=async e=>{if(""!==toolBusy)return;setToolBusy(e),setToolNote("");const t=toolRef.current&&toolRef.current[e],a=t&&t.present?t.version:"";const o=await f(()=>__toolUpdate({tool:e}),"UpdateTools",{timeoutMs:2e4,retries:0});if(null===o||!1===o.ok){toolMounted.current&&(setToolBusy(""),setToolNote(null===o?"The backend did not answer - see millennium.log":o.reason||"The backend refused the request"));return}__toolKick();const s=Date.now();let i=!1;for(;;){const t=await loadTools(!1);if(!toolMounted.current)return;if(!(toolRef.current&&toolRef.current.job&&toolRef.current.job.running)){i=!0;break}if(Date.now()-s>18e5)break;await new Promise(e=>setTimeout(e,2e3))}const r=await loadTools(!0);if(!toolMounted.current)return;const l=r?r[e]:void 0,u=r&&r.job&&r.job.running;setToolBusy(""),l&&(i?setToolNote(__toolResult(l,e,r,a)):setToolNote(o.running&&u?"A tool job was already running when the button was clicked - this line shows its result when it is done":"Still running - the result will appear in the status lines"))};
n.useEffect(()=>(pgAlive.current=!0,pgReload(),()=>{pgAlive.current=!1}),[]);
const pgReload=async()=>{const e=await f(()=>__gamesList(),"ListGames");pgAlive.current&&e&&setPgGames(e.games||[])};
const pgTargetId=()=>{if(dlgId)return dlgId;const e=Number.parseInt(pgTarget,10);return Number.isFinite(e)&&e>0?e:__lastGame&&__lastGame>0?__lastGame:0};
const pgName=e=>{const t=F(e);return t?`${t} (${e})`:`App ${e}`};
const pgRow=e=>pgGames.find(t=>t.app_id===e);
const pgSize=e=>!Number.isFinite(e)||e<=0?"?":e>=1048576?(e/1048576).toFixed(1)+" MB":Math.max(1,Math.round(e/1024))+" KB";
const pgToggle=async(e,t)=>{if(!e)return;setPgBusy(!0);const a=await f(()=>__gameEnabled({app_id:e,enabled:t}),"SetGameEnabled",{timeoutMs:1e4,retries:1});a?(setPgGames(pgGames.map(a=>a.app_id===e?{...a,enabled:t}:a)),__kickGame(e)):setPgMsg("Could not change it (backend not running?)");setPgBusy(!1)};
const pgRemove=async e=>{setPgBusy(!0);const t=await f(()=>__trackRemove({app_id:e}),"RemoveTrack",{timeoutMs:1e4,retries:1});t?(setPgGames(pgGames.filter(t=>t.app_id!==e)),__kickGame(e)):setPgMsg("Could not remove it (backend not running?)");setPgBusy(!1)};
const pgWatch=async e=>{const t=Date.now()+39e4;for(;Date.now()<t&&pgAlive.current;){await R(2500);if(!pgAlive.current)return;const n=await f(()=>__gameFetchStatus({app_id:e}),"GetFetchStatus",{timeoutMs:15e3,retries:0});if(n){if("done"===n.state)return setPgMsg("Theme ready: "+(n.file??"downloaded")),await pgReload(),void __kickGame(e);if("failed"===n.state)return void setPgMsg(n.reason||"the download failed")}}setPgMsg("The download is still running in the background - the library note tells when it is ready")};
const pgSetLink=async()=>{const e=pgTargetId();if(!e)return void setPgMsg("Enter the app id of a game first - the number in its store page URL");const t=pgLink.trim();if(!t)return void setPgMsg("Paste a link or a file path first");setPgBusy(!0),setPgMsg("Setting the theme…");const a=await f(()=>__trackSource({app_id:e,source:t}),"SetTrackSource",{timeoutMs:2e4,retries:0});setPgBusy(!1);if(!a)return void setPgMsg("Could not set it (backend not running?)");if(!a.ok)return void setPgMsg(a.reason||"the theme could not be set");if(a.file)return setPgMsg("Theme set: "+a.file),await pgReload(),void __kickGame(e);setPgMsg("Downloading the link in the background…"),pgWatch(e)};
const pgReadFile=async t=>{if("function"==typeof t.arrayBuffer)return await t.arrayBuffer();return await new Promise(e=>{const n=new FileReader;n.onload=()=>e(n.result),n.onerror=()=>e(null),n.readAsArrayBuffer(t)})};
const pgFile=async e=>{const t=e.target.files&&e.target.files[0];if(!t)return;const a=pgTargetId();if(!a)return void setPgMsg("Enter the app id of a game first - the number in its store page URL");const o=((t.name||"").match(/\.(\w+)$/)||[])[1]||"";if(!o)return void setPgMsg("The file has no extension");setPgBusy(!0),setPgPct(0),setPgMsg("Uploading "+t.name+"…");try{const e=await pgReadFile(t);if(!e||!e.byteLength)throw new Error("could not read the file");const n=768000,r=Math.max(1,Math.ceil(e.byteLength/n));for(let l=0;l<r;l+=1){if(!pgAlive.current)return;const s=new Uint8Array(e.slice(l*n,Math.min((l+1)*n,e.byteLength))),i=__b64enc(s);if(!i)throw new Error("could not encode the file");const c=await f(()=>__trackWrite({app_id:a,data_b64:i,done:l===r-1,ext:o.toLowerCase(),offset:l*n}),"WriteTrackChunk",{timeoutMs:3e4,retries:1});if(!c||!c.written)throw new Error("the upload failed")}setPgMsg("Theme set: "+a+"."+o.toLowerCase()),await pgReload(),__kickGame(a)}catch(t){setPgMsg(t&&t.message?String(t.message):"the upload failed")}setPgBusy(!1),setPgPct(null),e.target.value=""};
const pgInput={width:narrow?"100%":"280px",boxSizing:"border-box",padding:"4px 8px",background:"rgba(255,255,255,0.05)",color:"#cfd8de",border:"1px solid rgba(255,255,255,0.15)",borderRadius:"3px",fontSize:"12px"};const ytLine=__toolLine(toolInfo,"ytdlp"),ffLine=__toolLine(toolInfo,"ffmpeg");return t.jsxs("div",{ref:rootRef,"data-gtm-layout":narrow?"narrow":"wide",style:{minWidth:0},children:[t.jsx("div",{style:Oe,children:"Playback"}),t.jsx("div",{style:Pe,children:"Click a game in your library and its theme starts playing. Changes apply immediately."}),t.jsx(a.Field,{label:"Volume",...stack,description:`Theme volume (${Math.round(100*e.volume)}%)`,bottomSeparator:"standard",children:t.jsx("input",{type:"range",min:0,max:100,step:5,value:Math.round(100*e.volume),onChange:t=>o({...e,volume:Number(t.target.value)/100}),onPointerUp:()=>m({volume:e.volume}),onKeyUp:()=>m({volume:e.volume}),style:{width:"140px"}})}),t.jsx(a.Field,{label:"Loop theme",description:"Keep looping while the game stays selected",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.loop,onChange:e=>m({loop:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Fade in/out",description:"Smooth volume ramps when the theme starts and stops",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.fades,onChange:e=>m({fades:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Fade in (ms)",...stack,description:"Fade-in duration in milliseconds",bottomSeparator:"standard",children:t.jsx("input",{type:"number",min:0,max:1e4,value:e.fadeInMs,onChange:t=>o({...e,fadeInMs:Number(t.target.value)}),onBlur:()=>m({fadeInMs:e.fadeInMs}),style:$e})}),t.jsx(a.Field,{label:"Fade out (ms)",...stack,description:"Fade-out duration in milliseconds",bottomSeparator:"standard",children:t.jsx("input",{type:"number",min:0,max:1e4,value:e.fadeOutMs,onChange:t=>o({...e,fadeOutMs:Number(t.target.value)}),onBlur:()=>m({fadeOutMs:e.fadeOutMs}),style:$e})}),t.jsx("div",{style:{...Oe,paddingTop:"28px"},children:"When you launch the game"}),t.jsx("div",{style:Pe,children:"The theme automatically fades out when the selected game starts running."}),t.jsx(a.Field,{label:"Auto-pause on launch",description:"Fade the theme out when the game is running",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.autoPauseOnLaunch,onChange:e=>m({autoPauseOnLaunch:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Resume after quitting",description:"Resume the theme where it left off when you return",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.resumeAfterGame,onChange:e=>m({resumeAfterGame:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Mute hotkey",...stack,description:"Toggles the theme music anywhere in Steam. E.g. Ctrl+Alt+M",bottomSeparator:"standard",children:t.jsx("input",{type:"text",value:e.hotkey,onChange:t=>o({...e,hotkey:t.target.value}),onBlur:()=>{const t=e.hotkey.trim();m({hotkey:t.length>0?t:"Ctrl+Alt+M"})},style:{width:"140px",padding:"4px 8px"}})}),t.jsx(a.Field,{label:"Debug logging",description:"Verbose output in the console (start Steam with -dev)",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.debug,onChange:e=>m({debug:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx("div",{style:{...Oe,paddingTop:"28px"},children:"Auto-fetch themes"}),t.jsx("div",{style:Pe,children:"Downloads a missing theme from YouTube when you select a game. Delete the file to fetch it again."}),t.jsx(a.Field,{label:"Fetch missing themes",description:"Search and download a theme automatically",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.autoFetch,onChange:e=>m({autoFetch:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Search YouTube (yt-dlp)",description:'Searches for "<game> main menu theme"',bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:e.fetchWithYtdlp,onChange:e=>m({fetchWithYtdlp:e.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"yt-dlp command",...stack,description:"Your own yt-dlp name or path. Empty = bundled.",bottomSeparator:"standard",children:t.jsx("input",{type:"text",value:e.ytdlpCommand,onChange:t=>o({...e,ytdlpCommand:t.target.value}),onBlur:()=>m({ytdlpCommand:e.ytdlpCommand.trim()||"yt-dlp"}),style:{width:"160px",padding:"4px 8px"}})}),t.jsx("div",{style:{...Oe,paddingTop:"28px"},children:"Bundled tools"}),t.jsxs("div",{style:{...Pe,wordBreak:"break-all"},children:["yt-dlp and ffmpeg are installed in ",t.jsx("code",{children:toolInfo?toolInfo.bin_dir:"<Millennium data>/bin"}),"."]}),t.jsx(a.Field,{label:"Manage tools automatically",description:"Download and use a bundled yt-dlp",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:!!e.manageTools,onChange:t=>m({manageTools:t.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Update yt-dlp at startup",description:'Run "yt-dlp -U" at every Steam start',bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:!!e.ytdlpAutoUpdate,onChange:t=>m({ytdlpAutoUpdate:t.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"Download ffmpeg",description:"Needed for mp3 conversion",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:!!e.bundleFfmpeg,onChange:t=>m({bundleFfmpeg:t.target.checked}),style:{width:"20px",height:"20px"}})}),t.jsx(a.Field,{label:"yt-dlp",description:ytLine.short,bottomSeparator:ytLine.long?"none":"standard",children:t.jsx(a.DialogButton,{onClick:()=>updateTool("ytdlp"),disabled:!e.manageTools||""!==toolBusy,style:{padding:"4px 12px",opacity:e.manageTools?1:.5},children:"ytdlp"===toolBusy?"Working…":"Update yt-dlp"})}),ytLine.long&&t.jsx("div",{style:__toolNoteStyle,children:ytLine.long}),t.jsx(a.Field,{label:"ffmpeg",description:ffLine.short,bottomSeparator:ffLine.long?"none":"standard",children:t.jsx(a.DialogButton,{onClick:()=>updateTool("ffmpeg"),disabled:!e.manageTools||""!==toolBusy,style:{padding:"4px 12px",opacity:e.manageTools?1:.5},children:"ffmpeg"===toolBusy?"Working…":"Update ffmpeg"})}),ffLine.long&&t.jsx("div",{style:__toolNoteStyle,children:ffLine.long}),toolNote&&t.jsx("div",{style:{fontSize:"12px",color:"#8f98a0",padding:"8px 0"},children:toolNote}),t.jsx("div",{style:{...Oe,paddingTop:"28px"},children:"Theme tracks"}),t.jsx("div",{style:Pe,children:"Your games' themes."}),pgGames.length>0&&t.jsx(__TrackList,{narrow,games:pgGames,busy:pgBusy,nameOf:pgName,sizeOf:pgSize,onToggle:pgToggle,onRemove:pgRemove}),t.jsx(a.Field,{label:"Music folder",...stack,description:l||"unknown",bottomSeparator:"standard",children:t.jsx(a.DialogButton,{onClick:async()=>{await async function(){return null!==await f(()=>d(),"OpenMusicFolder")}()||p("Could not open the folder (see millennium.log)")},style:{padding:"4px 12px"},children:"Open folder"})}),t.jsx(a.Field,{label:"Detected tracks",description:`${i.length} track(s)`,bottomSeparator:"standard",children:t.jsx(a.DialogButton,{onClick:()=>{h()},style:{padding:"4px 12px"},children:"Refresh"})}),u&&t.jsx("div",{style:{fontSize:"12px",color:"#8f98a0",padding:"8px 0"},children:u}),t.jsx("div",{style:{...Oe,paddingTop:"28px"},children:"Add or override a theme"}),t.jsx("div",{style:Pe,children:"Set a theme here, or add files named by app id (e.g. 72850.mp3) to the music folder."}),t.jsx(a.Field,{label:"Game",...stack,description:pgTargetId()?pgName(pgTargetId()):"App id from the store URL. Empty = selected game.",bottomSeparator:"standard",children:t.jsx("input",{type:"number",min:"1",value:pgTarget,onChange:e=>setPgTarget(e.target.value),placeholder:__lastGame?String(__lastGame):"app id",style:pgInput,disabled:pgBusy})}),t.jsx(a.Field,{label:"Add or change theme",description:"From a YouTube link or a file on this PC",bottomSeparator:"standard",children:t.jsx(a.DialogButton,{onClick:()=>{setPgLink(""),setPgMsg(""),setDlgId(pgTargetId())},disabled:pgBusy||!pgTargetId(),style:{width:"auto",padding:"4px 12px"},children:"Choose theme"})}),t.jsx(__ThemeDialog,{open:dlgId>0,onClose:()=>setDlgId(0),name:dlgId?pgName(dlgId):"",busy:pgBusy,message:pgMsg,percent:pgPct,link:pgLink,setLink:setPgLink,onLink:pgSetLink,onFile:pgFile}),t.jsx(a.Field,{label:"Theme music",description:pgTargetId()?"Play a theme for "+pgName(pgTargetId()):"Play a theme for this game",bottomSeparator:"standard",children:t.jsx("input",{type:"checkbox",checked:(pgRow(pgTargetId())||{enabled:!0}).enabled!==!1,onChange:e=>pgToggle(pgTargetId(),e.target.checked),disabled:pgBusy||!pgTargetId(),style:{width:"20px",height:"20px"}})}),pgMsg&&t.jsx("div",{style:__toolNoteStyle,children:pgMsg})]})};var Ge=a.definePlugin(()=>(o("Game Theme Music loaded - watching the library"),M(),__toolLoop(),a.Millennium.AddWindowCreateHook?.(e=>{if(!e?.m_strName?.startsWith("SP "))return;const t=e?.m_popup?.document;if(!t?.body)return;const n=e.m_strName.includes("BPM")?"bigpicture":"desktop";o("Steam window attached:",e.m_strName,"("+n+")"),Te(t,n)}),setTimeout(()=>{if(null===Se)try{window.MainWindowBrowserManager&&document?.body&&(o("fallback: attaching to the current main window"),Te(document,"desktop"))}catch(e){o("fallback attach failed",e)}},4e3),{title:"Game Theme Music",icon:t.jsx(a.IconsModule.Settings,{}),content:t.jsx(Ee,{})}));if("undefined"!=typeof window){const e=window.__gtmDetach;e&&e(),window.__gtmDetach=Le}return e.default=Ge,Object.defineProperty(e,"__esModule",{value:!0}),e}({},SP_JSX_FACTORY,window.SP_REACT,window.MILLENNIUM_API)};(async()=>{const e=PluginEntryPointMain();Object.assign(window.PLUGIN_LIST[pluginName],{...e,__millennium_internal_plugin_name_do_not_use_or_change__:pluginName});const t=await e.default();t&&void 0!==t.title&&void 0!==t.icon&&void 0!==t.content&&(window.MILLENNIUM_SIDEBAR_NAVIGATION_PANELS[pluginName]=t),MILLENNIUM_BACKEND_IPC.postMessage(1,{pluginName:pluginName})})();
