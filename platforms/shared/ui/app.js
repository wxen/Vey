// SPDX-License-Identifier: MIT
(() => {
"use strict";
const $ = id => document.getElementById(id);
const dom = (tag, attrs = {}, ...children) => {
  const element = document.createElement(tag);
  Object.entries(attrs).forEach(([name, value]) => {
    if (value === undefined || value === null) return;
    if (name.startsWith("on")) element.addEventListener(name.slice(2), value);
    else if (name === "class") element.className = value;
    else if (name.startsWith("aria-") || name.startsWith("data-")) element.setAttribute(name, String(value));
    else element[name] = value;
  });
  for (const item of children.flat()) if (item !== null && item !== undefined && item !== false) element.append(item);
  return element;
};
const replace = (element, ...children) => element.replaceChildren(...children.flat().filter(x => x !== null && x !== undefined && x !== false));
const label = (...args) => dom("span", {class:"ellipsis"}, ...args);
const spacer = () => dom("div",{class:"spacer"});
const paths = {
  image:"M5 3h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2M3 16l6-6 5 5 3-3 4 4M15 7h.1",
  plus:"M12 5v14M5 12h14", close:"M6 6l12 12M6 18 18 6",
  arrow:"M12 19V5M5 12l7-7 7 7", down:"M6 9l6 6 6-6", right:"M9 6l6 6-6 6", back:"M15 6l-6 6 6 6",
  check:"M5 12l4 4L19 6", more:"M5 12h.01 M12 12h.01 M19 12h.01",
  panel:"M5 4h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zM9 4v16",
  menu:"M3 7h18M3 16h12",
  new:"M14 4H6a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8M18.4 3.5a1.65 1.65 0 0 1 2.4 2.4l-9.1 9-3.1.7.7-3z",
  search:"M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0M15 15l6 6",
  memory:"M5 5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16l-7-4-7 4z",
  temporary:"M11 3a9 9 0 0 1 7 2M21 10a9 9 0 0 1-1 6M17 19q-3 2-7 1L4 21l1-5M3 13Q2 9 5 6",
  palette:"M21 11a9 9 0 1 0-10 10q3 0 3-2l-1-2q0-2 2-2h3a3 3 0 0 0 3-4M7 11h.01M10 7h.01M15 8h.01",
  settings:"M10 3h4l.7 2.2 2 .9 2.2-1 2 3.5-1.7 1.8v3.1l1.7 1.9-2 3.5-2.2-1-2 .9L14 21h-4l-.7-2.2-2-.9-2.2 1-2-3.5 1.7-1.9v-3.1L3.1 8.6l2-3.5 2.2 1 2-.9zM15.3 12a3.3 3.3 0 1 1-6.6 0 3.3 3.3 0 0 1 6.6 0",
  depth:"M12 3q0 9 9 9-9 0-9 9 0-9-9-9 9 0 9-9M19 2v5M16.5 4.5h5",
  time:"M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0M12 7v5l3 2",
  timer:"M9 2h6M12 2v3M18 7l2-2M20 13a8 8 0 1 1-16 0 8 8 0 1 1 16 0M12 13l3-3",
  toolbox:"M4 4h6v6H4zM14 14h6v6h-6zM10 17a3 3 0 1 1-6 0 3 3 0 1 1 6 0M17 3.5l3.5 3.5-3.5 3.5L13.5 7z",
  attach:"M19.5 11.5 11 20a5.6 5.6 0 0 1-8-8l9.2-9.2a4 4 0 0 1 5.8 5.6l-8.9 8.9a2.2 2.2 0 0 1-3-3.2L14 6.2",
  mic:"M9 5a3 3 0 0 1 6 0v6a3 3 0 0 1-6 0zM5 10v1a7 7 0 0 0 14 0v-1M12 18v4",
  stop:"M7.5 6h9A1.5 1.5 0 0 1 18 7.5v9a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 6 16.5v-9A1.5 1.5 0 0 1 7.5 6z",
  copy:"M9 8h10a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2v-9a2 2 0 0 1 2-2M3 15V5a2 2 0 0 1 2-2h10",
  talk:"M3 9h4l5-4v14l-5-4H3zM16 8q4 4 0 8M19 5q6 7 0 14",
  flag:"M5 21V4q3-2 7 0t7 0v10q-3 2-7 0t-7 0",
  share:"M12 15V3M7 8l5-5 5 5M4 12v7a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7",
  branch:"M8 5a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0M8 19a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0M21 6a2.5 2.5 0 1 1-5 0 2.5 2.5 0 1 1 5 0M5.5 8v8M18.5 9q0 5-6 5t-6 3",
  retry:"M3 5v6h6M3 11a9 9 0 1 1 2 7",
  trash:"M3 6h18M9 6V3h6v3M5 6l1 13a2 2 0 0 0 2 2h8a2 2 0 0 0 2-2l1-13M10 10v7M14 10v7",
  chat:"M20 14a4 4 0 0 1-4 4H9l-5 3V7a4 4 0 0 1 4-4h8a4 4 0 0 1 4 4v7M8 9h8M8 13h5",
  model:"M12 3l9 5-9 5-9-5zM3 12l9 5 9-5M3 16l9 5 9-5",
  network:"M21 12a9 9 0 1 0-18 0 9 9 0 1 0 18 0M3 12h18M12 3q-8 9 0 18 8-9 0-18",
  plug:"M8 2v5M16 2v5M5 7h14v3a7 7 0 0 1-14 0zM12 17v5",
  sliders:"M3 6h3M12 6h9M3 18h9M18 18h3M12 6a3 3 0 1 1-6 0 3 3 0 1 1 6 0M18 18a3 3 0 1 1-6 0 3 3 0 1 1 6 0",
  code:"M7 7l-5 5 5 5M17 7l5 5-5 5M14 4l-4 16",
  download:"M12 3v12M7 10l5 5 5-5M4 17v3h16v-3",
  shield:"M12 2L4 6v6q0 6 8 10 8-4 8-10V6zM9 12l2 2 4-5",
  pin:"M8 3h8l-1 7 4 4H5l4-4zM12 14v7",
  research:"M19 11a8 8 0 1 1-16 0 8 8 0 0 1 16 0M17 17l4 4M7.5 11h7M11 7.5v7",
  calculator:"M6 2h12a2 2 0 0 1 2 2v16a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2zM8 6h8v3H8zM8 13h.1M12 13h.1M16 13h.1M8 17h.1M12 17h.1M16 17h.1",
  person:"M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0M4 21v-2a6 6 0 0 1 6-5h4a6 6 0 0 1 6 5v2",
};
function icon(name,size=19) {
  const ns = "http://www.w3.org/2000/svg";
  const svg = document.createElementNS(ns,"svg");
  const path = document.createElementNS(ns,"path");
  for (const [k,v] of Object.entries({width:size,height:size,viewBox:"0 0 24 24",fill:name==="stop"?"currentColor":"none",
    stroke:"currentColor","stroke-width":name==="more"?3.5:1.85,"stroke-linecap":"round","stroke-linejoin":"round","aria-hidden":"true"}))
    svg.setAttribute(k,v);
  path.setAttribute("d",paths[name]||paths.plus);
  svg.append(path);
  return svg;
}
const languageChoices = [["en","English"],["zh","简体中文"],["ja","日本語"]];
const languages = languageChoices.map(([code])=>code);
const locales = ["en-US","zh-CN","ja-JP"];
const accentChoices=["black","violet","ocean","forest","clay","ink"];
const emphasisChoices=[["standard","emphasisStandard"],["subtle","emphasisSubtle"],["plain","emphasisPlain"]];
const language = raw => languages.indexOf(String(raw||"").slice(0,2));
let locale = Math.max(0,language(navigator.language));
const t = key => lexicon[key]?.[locale] || lexicon[key]?.[0] || key;
const depthSteps = ["auto","low","medium","high","max"];
const media = matchMedia("(max-width:840px)");
const narrow = matchMedia("(max-width:600px)");
const night = matchMedia("(prefers-color-scheme:dark)");
const defaults = {
  language:"system",theme:"system",accent:"black",appearanceVersion:1,replyEmphasis:"subtle",size:16,compact:false,glass:true,model:"",
  depth:"auto",description:"native",instructions:"",budget:16384,tools:true,incremental:false,
  notes:false,olderEvidence:false,reopen:true,persistent:false,home:"",metrics:false,mcpId:"",searchId:"",readId:"",hold:false,
  dismissKeyboard:true,lowerKeyboard:false,
  finishFromSearch:true,confirmEvery:false,registryProxy:"",routeLonger:false,disabledChatTools:[],readAloud:false,
  sustainedTokens:0,sustainedMinutes:60,sustainedRounds:32
};
const sustainedTotals=[0,32768,65536,131072,262144],sustainedTimes=[15,30,60,120];
let preferences={...defaults}, config={services:[],proxies:[]}, notes=[], index={items:[],last:""};
let selectedImage=null, picking=false, confirming=false;
let state, platform={}, selectedFile="", research=false, running=null, listening=null, speaking=null;
let readingRevision=0, savingReading=false;
let searchTerm="", toastTimeout, connected=false, initialized=false, sequence=0, channel;
const inbox=new Map();
const uuid = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), n=>n.toString(16).padStart(2,"0")).join("");
const compatibilityErrors={
  responses_required:"effortResponsesOnly",responses_tools:"effortResponsesTools",
  effort_temperature:"effortSampling",effort_top_k:"effortSampling",effort_top_p:"effortSampling",
  effort_logprobs:"effortSampling",unsupported_pro:"effortIncompatible",adaptive_required:"effortAdaptive",
  unsupported_forced_tool:"effortForced",invalid_output_limit:"effortInvalidLimit",incompatible_settings:"effortIncompatible"
};
const pageErrors = {
  reader_dns:"hostedReadDNS",reader_timeout:"hostedReadTimeout",reader_deepseek_404:"hostedReadFetch404",
  page_destination:"pageDestination",page_type:"pageType",page_source:"pageSource",
  page_unreadable:"pageUnreadable",page_limit:"pageLimit",page_dns:"pageDNS",page_tls:"pageTLS",
  page_network:"pageNetwork",page_timeout:"pageTimeout",page_http:"pageHTTP"
};
const errorMap = {
  ...pageErrors,
  configured_limit:"configuredLimit",sustained_limit:"sustainedLimit",sustained_usage:"sustainedUsage",
  ...compatibilityErrors,
  restricted_request:"restrictedRequest",restricted_reply:"restrictedReply",
  context_bytes:"contextBytes",context_message:"contextMessage",context_record:"contextRecord",
  context_bridge:"contextBridge",provider_context:"providerContext",output_limit:"replyLimit",model_refused:"replyRefused",
  web_key:"webKey",web_url:"webURL",web_failed:"webFailed",web_query:"webQueryLong",
  correction_fit:"fileCorrectionFit",memory_revoked:"memoryRevoked",local_route:"localRoute",local_key:"localKey",local_conversation:"localConversation",
  catalog_changed:"catalogChanged",adapter_changed:"adapterChanged",local_unavailable:"localUnavailable",
  worker_refused:"workerRefused",worker_length:"workerLength",research_output_limit:"researchOutputLimit",
  research_plan:"researchPlanInvalid",researchLimit:"researchLimit",noteChanged:"noteChanged",transferInvalid:"transferInvalid",transferAuth:"transferAuth",transferLarge:"transferLarge",
  transferSecret:"transferSecret",transferRecordLimit:"transferRecordLimit",transferConflict:"transferConflict",
  transferNoteLimit:"transferNoteLimit",transferRecovery:"transferRecovery",transferUnavailable:"transferUnavailable",
  transferWrongPicker:"transferWrongPicker",
  trialIncomplete:"trialIncomplete",consent:"approvalChanged",modelUnavailable:"modelUnavailable",image:"imageError",image_large:"imageLarge",unsupported_image:"imageDisabled",
  image_expired:"imageReattach",
  dns:"errorDNS",pluginInUse:"pluginInUse",invalid:"errorInvalid",provider:"errorProvider",http:"errorHttp",network:"errorNetwork",timeout:"errorTimeout",
  tls:"errorTls",truncated:"errorIncomplete",proxy_auth:"errorProxyAuth",proxy:"errorProxy",endpoint:"errorEndpoint",
  balance_rejected:"errorBalance",quota:"errorCredit",replace_key:"errorKey",in_use:"errorInUse",rate:"errorRate",concurrency:"errorRate",context:"errorContext",
  loop:"errorLoop",empty:"errorIncomplete",vault:"errorVault",file:"errorFile",large:"errorLarge",busy:"errorBusy",
  permission:"errorPermission",dictation:"errorDictation",speech:"errorSpeech",tool:"errorTool",catalog:"errorCatalog",
  calculator_format:"calculatorFormat",calculator_zero:"calculatorZero",calculator_range:"calculatorRange",
  recording_io:"clipStorage",recording_play:"clipPlayFailed",recording_unsupported:"clipUnsupported",
  cancelled:"stopped",speech_failed:"speechFailed",speech_unverified:"speechUnverified"
};
const reason = e => t(e?.error==="http" && e.status===429 ? "errorRate" :
  (known(errorMap,e?.error) ? errorMap[e.error] : "errorOther")) +
  (Number.isInteger(e?.status)&&e.status>=100&&e.status<600?" "+e.status:"");
let toastRevision=0,copyNotice=false;
function notify(message,kind="") {
  toastRevision++;
  copyNotice=kind==="copy";
  const el=$("toast");
  el.textContent=message;
  const shown=$("confirm").open ? $("confirm") : $("panel").open ? $("panel") : document.body;
  if (el.parentElement!==shown) shown.append(el);
  el.hidden=false;
  clearTimeout(toastTimeout);
  toastTimeout=setTimeout(()=>el.hidden=true,3100);
}
const report=e=>{
  if(e?.error!=="cancelled")notify(e?.error==="context"&&e.reviewDraftFile?t("reviewFileForSpace"):reason(e));
};
const safe=fn=>async e=>{try {await fn(e);} catch(err){report(err);}};
const action=(text,fn,style="secondary",sym="")=>dom("button",{type:"button",class:style,onclick:safe(fn)},
  sym?icon(sym,18):null,label(text));
const ico=(sym,text,fn,extra="")=>dom("button",{type:"button",class:"ico "+extra,title:text,
  "aria-label":text,onclick:safe(fn)},icon(sym));
const item=(sym,name,fn,detail="",active=false,extra="")=>dom("button",{type:"button",
  class:"row "+(active?"sel ":"")+extra,onclick:safe(fn)},icon(sym),
  dom("span",{},label(name),detail?dom("small",{class:"subline"},detail):null),icon(active?"check":"right",16));
const muted=key=>dom("p",{class:"muted"},t(key));
const group=(...children)=>dom("div",{class:"rows"},...children);
const heading=key=>dom("div",{class:"section-title"},t(key));
const brand=()=>dom("img",{src:"mark.png",class:"brand",alt:""});
const wordmark=()=>dom("span",{class:"wordmark"},"Vey");
const webProviders=["exa","tavily","brave"];
// A local capability has no service record, credential or reusable host URL.
const deviceReader=Object.freeze({id:"+direct"});
const connectors=["mcp",...webProviders];
const models=()=>config.services.filter(s=>s.provider!=="registry"&&!connectors.includes(s.provider));
const service=()=>models().find(s=>s.id===preferences.model) || models()[0];
const proxyName=key=>config.proxies.find(p=>p.id===key)?.name || t("direct");
const validConnector=(key,provider)=>config.services.some(s=>s.id===key&&s.provider===provider);

// The native limit is in UTF-8 bytes. A JavaScript string's length can
// undercount a multilingual command by a factor of three. Reject locally
// before either host's size guard can drop it without a matching reply.
const bridgeLimit=12*1024*1024,recordLimit=10*1024*1024;
function exceedsBytes(text,limit) {
  return text.length>limit || (text.length>Math.floor(limit/3)&&new TextEncoder().encode(text).length>limit);
}
function rpc(op,data={},events=null,tracker=null) {
  const id = "c"+(++sequence)+"-"+uuid();
  const message=JSON.stringify({...data,op,id});
  return new Promise((resolve,reject)=>{
    if (!channel || exceedsBytes(message,bridgeLimit)) {reject({error:channel?"context_bridge":"platform"});return;}
    inbox.set(id,{resolve,reject,events,tracker});
    if (tracker) tracker.add(id);
    try {channel(message);}
    catch(e) {inbox.delete(id);tracker?.delete(id);reject({error:"platform"});}
  });
}
function receive(e) {
  let response;
  try {response=typeof e.data==="string"?JSON.parse(e.data):e.data;} catch {return;}
  if (!response || typeof response!=="object") return;
  if (!response.id) {
    if(response.event==="launcher" && platform.platform==="android") {
      const selected=["Script","Fold","Bloom"].includes(response.value)?response.value:"";
      if(selected!==platform.launcher) {
        platform.launcher=selected;
        if(panel.open && panel.classList.contains("appearance"))appearance(panelBack);
      }
    }
    if (response.event==="transfer.hide") leaveForeground();
    if(response.event==="recordings.expired"&&androidArchive()) {
      if(listening?.saved===response.value){listening.saved=null;listening.expired=true;}
      draftClips.delete(response.value);
      if(recentRecording?.clip===response.value){recentRecording=null;renderControls();}
    }
    if (response.event==="recordings.changed") {
      if(recentRecording&&response.value?.lastExpired===true){recentRecording=null;renderControls();}
      recordingView?.refresh();
    }
    if (response.event==="speech.hide") {hideRecordings();stopSpeaking();if(!listening?.awaitingPermission)clearDictation();}
    if (response.event==="back") back();
    if (response.event==="share") void paste(response.value);
    return;
  }
  const slot=inbox.get(response.id);
  if (!slot) {
    // Deactivation retires text immediately. A save already in flight can
    // still confirm the exact take. An edit, dismissal or switch retires it.
    if(pendingRecording?.id===response.id&&pendingRecording.thread===state&&androidArchive()&&archiveAudio()) {
      if(response.event==="voiceStored"&&androidClip(response.value)) {
        pendingRecording=null;
        recentRecording={thread:state.id,clip:response.value.clip};
        renderControls();
      } else if(response.event==="voiceSaveFailed") {
        pendingRecording=null;
        notify(t("archiveLost"));
      }
    }
    return;
  }
  // A native permission times out independently. Dismiss the exact dialog
  // (or skip its queued turn) once the request continues or completes.
  if(slot.prompt&&(!response.event||["permission","searchDeclined","webStatus","step","requestAttempt"].includes(response.event))) {
    slot.prompt.cancel?.();
    slot.prompt=null;
  }
  if (response.event) {slot.events?.(response);return;}
  inbox.delete(response.id);
  slot.tracker?.delete(response.id);
  if (response.ok) slot.resolve(response.value);
  else slot.reject(response);
}
let pendingWrites=Promise.resolve(),memoryRevision=0,savingChatNotes=false;
// Read the note list and its generation in one native operation. The same
// path handles imports and rollback. Ordinary records keep their old shape.
async function recordRPC(op,data) {
  const memory=data.record==="memory";
  if(!memory&&!(data.record==="prefs"&&op!=="read")&&
     !(op==="erase"&&data.record?.startsWith("thread-")))return rpc(op,data);
  const receipt=await rpc(op,{...data,withRevision:true,
    memoryRevision:memory&&op!=="read"?memoryRevision:undefined});
  if(!Number.isSafeInteger(receipt?.revision))return receipt;
  if(memory||receipt.previous===memoryRevision)memoryRevision=receipt.revision;
  return receipt.value;
}
function revokeActiveNotes() {
  stopSpeaking();
  invalidateApprovals();
  if(!running?.usesNotes||running.cancelled)return;
  running.revoked=true;
  clearStreamText(running);
  for(const id of running.requests)inbox.get(id)?.prompt?.cancel?.();
  void stopRunning();
}
function writeRecord(record,value,revoking=false) {
  // Capture now and preserve the order of multi-record snapshots.
  const snapshot = JSON.parse(JSON.stringify(value));
  const next = pendingWrites.then(async()=>{
    try {return await recordRPC("write",{record,value:snapshot});}
    catch(error) {
      // A single transient storage error should not restore a withdrawn
      // choice on restart. Retry only the same local, restrictive snapshot.
      if(!revoking||record!=="prefs"||snapshot.noteRoute||error?.error!=="vault")throw error;
      return recordRPC("write",{record,value:snapshot});
    }
  });
  pendingWrites=next.catch(report);
  return next;
}
const readRecord=async record=>{await pendingWrites;return recordRPC("read",{record});};
const savePrefs=()=>writeRecord("prefs",preferences);
const saveIndex=()=>writeRecord("index",index);
const saveNotes=(next=notes)=>{
  // Publish the new in-memory list only after the encrypted store succeeds.
  const previous=notes;
  revokeActiveNotes();
  const transaction=pendingWrites.then(async()=>{
    if(notes!==previous)throw {error:"noteChanged"};
    await recordRPC("write",{record:"memory",value:next});
    retireCorrections(previous,next);
    notes=next;
    invalidateApprovals();
  });
  pendingWrites=transaction.catch(()=>{});
  return transaction;
};
function savedPreferences(saved) {
  const next={...defaults,...(saved||{})};
  next.finishFromSearch=next.finishFromSearch===true;
  next.dismissKeyboard=next.dismissKeyboard!==false;
  next.lowerKeyboard=next.lowerKeyboard===true;
  next.hold=next.hold===true;
  // Older records have no accent-selection flag. Migrate only a complete
  // factory appearance. The next normal save records the new version so an
  // intentional choice of violet will survive a restart.
  const factory=saved?.accent==="violet"&&!known(saved,"appearanceVersion")&&
    ["language","theme","size","compact","glass"].every(key=>saved[key]===defaults[key]);
  if(factory||!accentChoices.includes(next.accent))next.accent=defaults.accent;
  if(!emphasisChoices.some(([id])=>id===next.replyEmphasis))next.replyEmphasis=defaults.replyEmphasis;
  return next;
}
function applySettings() {
  locale=Math.max(0,language(preferences.language==="system"? platform.locale:preferences.language));
  const root=document.documentElement;
  const dark=preferences.theme==="dark" || (preferences.theme==="system" && night.matches);
  root.lang=locales[locale];
  root.dataset.theme=dark?"dark":"light";
  root.dataset.accent=preferences.accent;
  root.dataset.replyEmphasis=preferences.replyEmphasis;
  root.dataset.compact=String(preferences.compact);
  root.dataset.glass=String(preferences.glass);
  root.style.setProperty("--text-size",Math.min(24,Math.max(14,Number(preferences.size)))+"px");
  rpc("bars",platform.platform==="android"?{dark,language:languages[locale]}:{dark}).catch(()=>{});
}
function normalize() {
  // The native store has already committed any 1.2 migration atomically.
  if(Array.isArray(config.installations)){delete preferences.plugin;delete preferences.repositories;}
  // A display fallback is not an explicit destination selection.
  if(!models().some(s=>s.id===preferences.model))preferences.model="";
  if(preferences.noteRoute&&!acceptsNotes(service()))clearNoteRoute();
  if(!Number.isInteger(preferences.budget)||preferences.budget<1024||preferences.budget>1048576)
    preferences.budget=defaults.budget;
  preferences.routeLonger=preferences.routeLonger===true;
  preferences.readAloud=preferences.readAloud===true;
  const disabled=new Set(Array.isArray(preferences.disabledChatTools)?
    preferences.disabledChatTools.filter(name=>typeof name==="string"):[]);
  if(preferences.tools===false){disabled.add("calculate");disabled.add("local_time");}
  preferences.disabledChatTools=[...disabled].sort();
  preferences.tools=!disabled.has("calculate")||!disabled.has("local_time");
  if(!sustainedTotals.includes(preferences.sustainedTokens))preferences.sustainedTokens=0;
  if(!sustainedTimes.includes(preferences.sustainedMinutes))preferences.sustainedMinutes=defaults.sustainedMinutes;
  if(!Number.isInteger(preferences.sustainedRounds)||preferences.sustainedRounds<1||preferences.sustainedRounds>64)
    preferences.sustainedRounds=defaults.sustainedRounds;
  if (!validConnector(preferences.mcpId,"mcp")) preferences.mcpId="";
  for(const name of ["search","read"])
    if(preferences[name+"Id"]&&!webChoice(name+"Id"))selectDestination(name);
}
function newState(transient=false,demo=false) {
  const thread={id:uuid(),title:"",messages:[],created:Date.now(),temporary:transient};
  if(demo)Object.assign(thread,{offlineDemo:true,localOnly:true});
  return thread;
}
async function readThread(id) {
  await pendingWrites;
  const thread=await recordRPC("read",{record:"thread-"+id,withChatNotes:true});
  if(!thread||thread.id!==id)return null;
  if(thread._veyNoteView) {
    chatNoteViews.set(thread,thread._veyNoteView);
    delete thread._veyNoteView;
  }
  const entry=index.items.find(x=>x.id===id);
  if(entry?.offlineDemo||thread?.offlineDemo) {
    // Inconsistent saved markers must never turn a local example into a routed chat.
    if(platform.platform!=="android"||!entry?.offlineDemo||thread?.offlineDemo!==true||
       thread.localOnly!==true||thread.id!==id||thread.calculator||thread.temporary)return null;
  }
  return thread;
}
async function initialize(send) {
  if (connected) return;
  connected=true;
  channel=send;
  try {
    platform=await rpc("ready");
    const records=await Promise.all([rpc("config"),readRecord("prefs"),readRecord("index"),readRecord("memory")]);
    config=records[0];
    preferences=savedPreferences(records[1]);
    // An old installation with no reader selection must keep its old behavior.
    // The next deliberate save (including the first model) persists this default.
    if(records.slice(1).every(row=>row===null)&&!config.revision&&
        !config.services.length&&!config.proxies.length&&!config.installations?.length&&
        !config.publicCatalogs?.length)preferences.devicePage="auto";
    index=records[2]||index;
    notes=records[3]||[];
    normalize();
    applySettings();
    const first=preferences.persistent ? preferences.home : preferences.reopen?index.last:"";
    state=(first&&index.items.some(x=>x.id===first)? await readThread(first):null) || newState();
    setupInput();
    initialized=true;
    $("app").hidden=false;
    $("opening").hidden=true;
    render();
    if (initialShare) await paste(initialShare);
  } catch(e) {
    replace($("opening"),wordmark(),dom("p",{},reason(e)),action(t("retry"),()=>location.reload(),"primary"));
  }
}
const nativeWindow=window.chrome?.webview;
if (nativeWindow) {
  nativeWindow.addEventListener("message",receive);
  void initialize(data=>nativeWindow.postMessage(data));
}
window.addEventListener("message",e=>{
  if (connected || e.data!=="vey" || !e.ports?.[0]) return;
  const port=e.ports[0];
  port.onmessage=receive;
  port.start();
  void initialize(data=>port.postMessage(data));
});

let panelBack=null, transfers=null, panelRevision=0, stopServiceCheck=null;
const panel=$("panel"), confirmation=$("confirm");
function closePanel() {
  if(transfers?.writing)return;
  cancelSavedSearch();
  clearFileReview();
  leaveRecordings();
  panelRevision++;
  stopServiceCheck?.();
  stopServiceCheck=null;
  transfers?.leave();
  if ($("toast").parentNode===panel) document.body.append($("toast"));
  panel.close();
  replace(panel);
  panelBack=null;
}
function page(title,body,up=null,kind="") {
  if(transfers?.writing)return;
  cancelSavedSearch();
  clearFileReview();
  if(listening?.android)clearDictation();
  leaveRecordings();
  panelRevision++;
  stopServiceCheck?.();
  stopServiceCheck=null;
  transfers?.leave(kind);
  if ($("toast").parentNode===panel) document.body.append($("toast"));
  panelBack=up;
  panel.className=kind;
  panel.setAttribute("aria-label",title);
  replace(panel,dom("header",{},up?ico("back",t("back"),up):null,dom("h2",{},title),spacer(),
    ico("close",t("close"),closePanel)),dom("div",{class:"panel-body"},...body));
  if (!panel.open) panel.showModal();
  panel.querySelector(".panel-body").scrollTop=0;
}
let confirmQueue=Promise.resolve();
function ask(title,body,yes=t("yes"),no=t("cancel"),danger=false,prompt=null) {
  const task=()=>new Promise(resolve=>{
    if(prompt&&!prompt.live()){resolve(false);return;}
    const finish=value=>{
      if(prompt)prompt.cancel=null;
      if ($("toast").parentNode===confirmation) document.body.append($("toast"));
      confirmation.oncancel=null;
      confirmation.close();
      replace(confirmation);
      resolve(value);
    };
    if(prompt)prompt.cancel=()=>finish(false);
    const negative=action(no,()=>finish(false));
    const positive=action(yes,()=>finish(true),danger?"secondary danger":"primary");
    prompt?.install?.(positive);
    replace(confirmation,dom("header",{},dom("h2",{},title)),dom("div",{class:"panel-body"},...body,
      dom("div",{class:"button-row"},negative,positive)));
    confirmation.oncancel=e=>{e.preventDefault();finish(false);};
    confirmation.setAttribute("aria-label",title);
    confirmation.showModal();
    negative.focus({preventScroll:true});
  });
  confirmQueue=confirmQueue.then(task,task);
  return confirmQueue;
}
function back() {
  if(transfers?.writing)return;
  if (confirmation.open) {confirmation.dispatchEvent(new Event("cancel",{cancelable:true}));return;}
  if (panel.open) {if(panelBack) panelBack();else closePanel();return;}
  if ($("app").classList.contains("open")) {sidebar(false);return;}
  if (listening) {void stopListening(true,!listening.android);return;}
  if (document.activeElement===$("draft")) {$("draft").blur();return;}
  if (platform.platform==="android") void rpc("background").catch(report);
}
panel.addEventListener("cancel",e=>{e.preventDefault();back();});
panel.addEventListener("click",e=>{
  if (e.target===panel) {
    const b=panel.getBoundingClientRect();
    if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom) closePanel();
  }
});

function field(title,control,hint="") {
  const label=dom("label",{class:"field"},dom("span",{},title),control,hint?dom("p",{},hint):null);
  control.setAttribute("aria-label",title);
  return label;
}
function input(value="",placeholder="",attrs={}) {
  return dom("input",{value,placeholder,autocomplete:"off",spellcheck:false,...attrs});
}
function select(items,value,fn=null) {
  const box=dom("select",{},...items.map(([id,title])=>dom("option",{value:id},title)));
  box.value=value;
  if (fn) box.addEventListener("change",safe(()=>fn(box.value)));
  return box;
}
function toggle(key,enabled,fn,hint="") {
  const box=input("", "", {type:"checkbox",checked:enabled});
  box.addEventListener("change",safe(()=>fn(box.checked)));
  return dom("label",{class:"toggle"},dom("div",{},dom("span",{},t(key)),hint?muted(hint):null),box);
}
const switchPref=(key,hint="",option=key)=>toggle(key,!!preferences[option],async value=>{
  preferences[option]=value;
  applySettings();
  renderControls();
  await savePrefs();
},hint);
function form(fields,fn,buttons=[],save=t("save"),alternate=null) {
  const note = dom("p",{class:"error",hidden:true,role:"alert"});
  const submit = dom("button",{type:"submit",class:"primary"},save);
  const result=dom("form",{autocomplete:"off",onsubmit:async e=>{
    e.preventDefault();
    if (submit.disabled) return;
    submit.disabled=true;
    if(alternate)alternate.disabled=true;
    note.hidden=true;
    try {await fn(!!alternate&&e.submitter===alternate);}
    catch (err) {note.textContent=reason(err);note.hidden=false;note.scrollIntoView({block:"nearest"});}
    finally {submit.disabled=false;if(alternate)alternate.disabled=false;}
  }},...fields,note,dom("div",{class:"button-row"},...buttons,submit,alternate));
  return result;
}
function validation(ok) {if (!ok) throw {error:"invalid"};}

const formats={
  openai:["OpenAI Chat Completions","https://api.openai.com/v1",""],
  "openai-responses":["OpenAI Responses","https://api.openai.com/v1",""],
  anthropic:["Anthropic Messages","https://api.anthropic.com/v1",""],
  google:["Google Gemini","https://generativelanguage.googleapis.com/v1beta",""],
  deepseek:["DeepSeek","https://api.deepseek.com",""],
  mcp:["MCP · HTTPS","",""],
  exa:["Exa","https://api.exa.ai",""],
  tavily:["Tavily","https://api.tavily.com",""],
  brave:["Brave Search","https://api.search.brave.com",""]
};
function usableRoute(s) {
  if(!s||s.enabled===false||s.disabled||routeVersion(s)<0)return false;
  const proxy=s.proxyId&&config.proxies.find(p=>p.id===s.proxyId);
  return !proxy||!(proxy.enabled===false||proxy.disabled);
}
// Match the coordinator's authenticated origins. A custom gateway can
// accept anonymous requests even when it uses a first-party wire format.
const authenticatedOrigins=new Set(["openai","anthropic","google","deepseek"].map(
  type=>new URL(formats[type][1]).origin));
function usableChatModel(model) {
  return usableRoute(model)&&(model.hasKey===true||
    (!model.localOnly&&!authenticatedOrigins.has(new URL(model.baseURL).origin)));
}
function eligibleWeb(s,pref) {
  if(!webProviders.includes(s.provider)||!usableRoute(s))return false;
  if(s.baseURL!==formats[s.provider][1])return s.provider==="exa"&&pref==="searchId"&&!s.keyless;
  if(s.provider==="brave"&&pref==="readId")return false;
  return s.keyless===true?s.provider==="tavily"&&!s.hasKey:s.hasKey===true;
}
const officialDeepSeek=model=>model?.provider==="deepseek"&&
  ["","/v1","/chat/completions","/v1/chat/completions"].some(path=>model.baseURL===formats.deepseek[1]+path);
// Reuse only the deliberately selected official model. A saved web
// connector, even when inactive, keeps the existing independent controls.
function deepSeekWeb() {
  const model=service();
  if(!officialDeepSeek(model)||model.localOnly||!usableRoute(model)||
     model.hasKey!==true||model.keyless||!currentDestination("model",model)||
     config.services.some(s=>webProviders.includes(s.provider)))return null;
  return model;
}
function permitsDeviceReader() {
  const model=service();
  return !state?.offlineDemo&&!state?.localOnly&&Number.isSafeInteger(preferences.modelVersion)&&
    usableChatModel(model)&&!model.localOnly&&!model.keyless&&!model.proxyId&&!model.fallback&&
    currentDestination("model",model);
}
const noSavedWebService=()=>!config.services.some(s=>webProviders.includes(s.provider));
function webChoice(pref) {
  if(preferences[pref])return config.services.find(s=>s.id===preferences[pref]&&eligibleWeb(s,pref));
  // Explicit Off writes a zero version. Untouched automatic choices have
  // no version and retain priority for the official DeepSeek binding.
  const bound=known(preferences,pref==="searchId"?"searchVersion":"readVersion");
  if(!bound) {
    const automatic=deepSeekWeb();
    if(automatic)return automatic;
  }
  if(pref!=="readId"||preferences.readId!=="")return null;
  const active=preferences.devicePage==="direct"&&preferences.readVersion===0||
    preferences.devicePage==="auto"&&!bound&&noSavedWebService();
  return active&&permitsDeviceReader()?deviceReader:null;
}
function activeSearch() {
  const selected=webChoice("searchId");
  return selected?.provider==="brave"&&!state.temporary?null:selected;
}
// The summary and local preflight use the same choices. An MCP selection
// identifies a recipient only. Its methods require a separate discovery.
// A saved destination covers model-driven lookup only on this generation.
// An unsent chat already has an owner ID. Its pending record is committed
// before the native chat command checks that owner.
function lookupAvailable(model) {
  return preferences.notes===true&&permitsNotes(state)&&!state.localOnly&&!state.importedHistory&&
    typeof state.id==="string"&&/^[\w-]{1,57}$/.test(state.id)&&!research&&!selectedImage&&
    !preferences.disabledChatTools.includes("memory_search")&&usableChatModel(model)&&
    !model.localOnly&&!model.fallback&&Number.isSafeInteger(preferences.modelVersion)&&
    currentDestination("model",model);
}
function lookupValid(request,model) {
  const intent=request.noteLookup;
  if(!intent||intent.owner!==state.id||intent.version!==routeVersion(model)||model!==service()||
     !lookupAvailable(model)||request.memoryRevision!==memoryRevision||
     (request.lookupConsent==="saved"?!acceptsNotes(model):request.lookupConsent!=="reviewed"))return false;
  // The shortlist may be smaller than the notebook. Check that every
  // candidate still has the same source, revision, scope and expiry.
  const current=new Map(eligibleNotes(true).map(n=>[n.id,n]));
  return request.memories.some(n=>!n.review&&!n.lookupExcluded)&&request.memories.every(n=>{
    const value=current.get(n.id);
    return value&&(!value.review||n.review)&&value.text===n.text&&value.updated===n.updated&&value.scope===n.scope&&
      value.expiresAt===n.expiresAt&&value.pinned===n.pinned&&value.lookupExcluded===n.lookupExcluded&&
      JSON.stringify(value.tags)===JSON.stringify(n.tags);
  });
}
function chatCapabilities() {
  const model=service();
  const ready=usableChatModel(model)&&!state.offlineDemo&&(!state.localOnly||!!model.localOnly);
  const online=ready&&!model.localOnly;
  const enabled=name=>!preferences.disabledChatTools.includes(name);
  const calculate=ready&&preferences.tools&&enabled("calculate");
  const clock=ready&&preferences.tools&&enabled("local_time");
  const search=online&&activeSearch(),reader=online&&webChoice("readId");
  const mcp=online&&enabled("mcp")&&config.services.find(s=>
    s.id===preferences.mcpId&&s.provider==="mcp"&&usableRoute(s));
  // Skip scanning notes when a visible tool already accounts for the button.
  let available;
  const lookup=()=>available??=lookupAvailable(model)&&eligibleNotes(true).some(n=>!n.lookupExcluded&&!n.review&&!sensitiveText(n.text));
  return {ready,calculate,clock,search,reader,mcp,get lookup(){return lookup();},
    get any(){return !!(calculate||clock||search||reader||mcp||lookup());}};
}
const displayWeb=text=>text.replace(/[\u061c\u200b-\u200f\u2028-\u202e\u2066-\u2069\ufeff]/g,
  c=>"\\u"+c.charCodeAt(0).toString(16).padStart(4,"0"));
function researchSources() {
  if(localChat())return [];
  const search=activeSearch();
  if(search?.provider==="deepseek")return [search];
  return config.services.filter(s=>
    (s.provider==="exa"||s.provider==="tavily")&&eligibleWeb(s,"searchId"));
}
function webAccess(s) {
  return s.keyless?t("webTrial"):s.hasKey?t("api"):"";
}
function webLabel(s) {
  const type=formats[s.provider][0];
  return [displayWeb(s.name),s.name!==type?type:"",recipient(s),webAccess(s),
    s.provider==="brave"?t("webTemporary"):""].filter(Boolean).join(" · ");
}
// Transfer imports serialize with normal chat writes. Never select or send the new copy.
async function importTransfer(value) {
  const transaction=pendingWrites.then(async()=>{
    const result=await VeyTransferUI.writeCopies(value,{rpc:recordRPC,uuid,title:readableTitle});
    if(result.index)index=result.index;
    if(result.notes){retireCorrections(notes,result.notes);notes=result.notes;invalidateApprovals();}
    if(result.appearance) {
      const {theme,glass,size}=result.appearance;
      Object.assign(preferences,{theme,glass,size});
      applySettings();
    }
    render();
  });
  pendingWrites=transaction.catch(()=>{});
  return transaction;
}
transfers=globalThis.VeyTransferUI?.create({
  dom,t,page,group,item,action,input,field,muted,heading,ask,rpc,closePanel,notify,settings,
  local:()=>({thread:state,notes,prefs:preferences,labels:lexicon.attachment}),
  platform:()=>platform.platform,
  active:()=>panel.open && panel.classList.contains("transfer"),
  cancelConfirmation:()=>{if(confirmation.open)back();},
  busy:()=>!!(running||listening||picking||confirming||savingChatNotes),
  commit:importTransfer
});
// Ordinary text paths must not forward a recognized transfer envelope, even
// if a provider renamed the file or another app wrapped it in extra text.
const transferText=value=>typeof value==="string"&&!!globalThis.VeyTransfer&&
  value.includes(VeyTransfer.protectedPart+"..");
const usableNote=n=>!transferText(n?.text)&&!!globalThis.VeyTransferUI?.allowedNote(n);
function leaveForeground() {
  hideRecordings();
  clearDictation();
  stopSpeaking();
  transfers?.hide();
  // Closing the private text view must not decide an unrelated tool prompt.
  if(panel.open&&panel.classList.contains("file-review"))closePanel();
  hideSensitiveContext();
}
document.addEventListener("visibilitychange",()=>{
  if(document.hidden)leaveForeground();
  else showTextWait(running?.textWait);
});
window.addEventListener("pagehide",leaveForeground);

async function reportAI() {
  if(platform.platform!=="android")return;
  if(!await ask(t("reportAI"),[muted("reportRecipient"),muted("reportPrivacy"),muted("reportNetwork")],
    t("openReport")))return;
  // A retry always creates a fresh form. A failed submission may already have
  // reached the form owner, so never repeat the last POST or retry implicitly.
  const support="wxshyys@gmail.com";
  for(;;) {
    try {await rpc("reportAI",{locale:languages[locale]});return;}
    catch {
      const again=await ask(t("reportUnavailable"),[
        muted("reportConnection"),muted("reportNetwork"),muted("reportDelivery"),
        dom("div",{class:"card"},muted("reportMailNote"),dom("strong",{dir:"ltr"},support),
          action(t("copySupport"),()=>copy(support),"secondary","copy"))
      ],t("newReport"),t("close"));
      if(!again)return;
    }
  }
}

async function privacyPolicy() {
  if(platform.platform!=="android")return;
  const body=dom("div");
  const choose=select(languageChoices,languages[locale],load);
  page(t("privacyPolicy"),[field(t("language"),choose),body],settings,"policy");
  const revision=panelRevision;
  async function load(code) {
    replace(body,muted("loading"));
    const text=await rpc("privacyPolicy",{locale:code}).catch(()=>null);
    if(revision!==panelRevision||choose.value!==code)return;
    if(!text){replace(body,muted("policyUnavailable"));return;}
    // Replace the document's language navigation with the selector. Keep other URLs as selectable text.
    const content=text.replace(/^\[English\]\(PRIVACY\.md\).+\(PRIVACY\.ja\.md\)\r?$/m,"")
      .replace(/\[([^\]\n]+)\]\((?:mailto:)?([^)\n]+)\)/g,
        (_,name,url)=>name===url?name:name+" ("+url+")");
    const article=markdownView(content);
    article.lang=code;
    replace(body,article);
  }
  await load(choose.value);
}

function settings() {
  page(t("settings"),[
    group(
      item("model",t("services"),()=>services(settings),service()?.name||t("setup")),
      item("network",t("proxies"),()=>proxies(settings),String(config.proxies.length)),
      item("plug",t("tools"),()=>tools(settings)),
      item("plus",t("plugins"),()=>plugins(settings))
    ),
    group(
      item("sliders",t("behavior"),()=>behavior(settings)),
      platform.speech===true?readAloudSettings():null,
      ordinaryAudio()?item("mic",t(archiveAudio()?"archiveTitle":"clipTitle"),()=>openRecordings(settings)):null,
      item("memory",t("memory"),()=>memories(settings),String(notes.length)),
      transfers?item("share",t("transfer"),transfers.home):null,
      item("shield",t("sendPrivacy"),()=>privacy(settings)),
      platform.platform==="android"?item("flag",t("reportAI"),reportAI):null,
      platform.platform==="android"?item("shield",t("privacyPolicy"),privacyPolicy):null,
      item("palette",t("appearance"),()=>appearance(settings)),
      item("code",t("developer"),()=>advanced(settings))
    ),
    heading("privacy"),muted("privacyNote"),dom("p",{class:"muted"},"Vey 1.8.0 · ",platform.platform==="android"?"Android":"Windows")
  ]);
}
function services(up=settings) {
  const here=()=>services(up);
  const children=[muted("serviceNote")];
  const addGroup=(key,items)=>{
    if (!items.length) return;
    children.push(heading(key),group(...items.map(s=>item(s.provider==="mcp"?"plug":webProviders.includes(s.provider)?"network":"model",
      s.name,()=>serviceEditor(s,here),[s.model||formats[s.provider][0],windowLabel(s),proxyName(s.proxyId),serviceOrigin(s)].filter(Boolean).join(" · "),false))));
  };
  addGroup("models",models());
  addGroup("connectors",config.services.filter(s=>connectors.includes(s.provider)));
  children.push(action(t("addModel"),()=>serviceEditor({},here),"primary stretch","plus"));
  children.push(action(t("addConnector"),()=>serviceEditor({provider:"mcp"},here),"secondary stretch","plug"));
  if(installedPlugins().length)children.push(item("plus",t("installed"),()=>plugins(here),String(installedPlugins().length)));
  page(t("services"),children,up);
}
function proxyOptions() {return [["",t("direct")],...config.proxies.map(p=>[p.id,p.name])];}
const tokenCount=n=>n.toLocaleString(locales[locale]);
const windowLabel=s=>s.contextWindow?t("windowShort")+" "+tokenCount(s.contextWindow):"";
function contextFields(previous) {
  const sizes=[4096,8192,16384,32768,65536,128000,131072,200000,256000,262144,
    400000,512000,524288,1000000,1048576,1050000,2000000,2097152,4000000];
  const saved=previous.contextWindow||0;
  const picker=select([["0",t("contextUnknown")],...sizes.map(n=>[String(n),tokenCount(n)]),
      ["custom",t("contextCustom")]],!saved||sizes.includes(saved)?String(saved):"custom");
  const precise=input(saved||"","",{type:"number",min:1024,max:4000000,step:1,required:true,inputMode:"numeric"});
  const row=field(t("contextPrecise"),precise);
  let eligible=previous.routeEligible!==false;
  const toggleRoute=toggle("routeEligible",eligible,v=>eligible=v);
  const sync=()=>{
    row.hidden=precise.disabled=picker.value!=="custom";
    toggleRoute.hidden=picker.value==="0";
  };
  picker.addEventListener("change",sync);
  sync();
  return {
    rows:[field(t("contextWindow"),picker,t("contextWindowHint")),row,toggleRoute],
    reset(){picker.value="0";precise.value="";sync();},
    value(){
      const value=picker.value==="custom"?precise.value:picker.value;
      const n=Number(value);
      validation(/^\d+$/.test(value)&&Number.isInteger(n)&&
        (picker.value==="0"||(n>=1024&&n<=4000000)));
      return {contextWindow:n,routeEligible:eligible};
    }
  };
}
function serviceEditor(previous={},up=()=>services(settings)) {
  const plugin=previous.binding?installedPlugins().find(p=>sameBinding(previous.binding,p)):null;
  if(previous.binding&&!plugin)throw {error:"catalog_changed"};
  if(plugin&&!supportedInstall(plugin))throw {error:"local_unavailable"};
  const connector=connectors.includes(previous.provider);
  const supported=connector?connectors:plugin?plugin.entry.adapter==="sub2api"?
    ["openai","openai-responses","anthropic"]:[plugin.entry.adapter]:
    ["openai","openai-responses","anthropic","google","deepseek"];
  const type=previous.provider||supported[0];
  const officialLocal=localTextPin(plugin);
  // Only this reviewed source/ID has a client-owned default. No catalog
  // address, prompt or token can populate a model connection.
  const preset=officialLocal&&config.localHTTP&&platform.platform==="windows"?"http://127.0.0.1:19648/v1":"";
  const choices=select(supported.map(k=>[k,formats[k][0]]),type);
  const name=input(previous.name||"",plugin?plugin.entry.name:formats[type][0],{maxLength:160});
  const url=input(previous.baseURL||(plugin?preset:formats[type][1]),
      officialLocal?"https://127.0.0.1:port/v1":"https://…"+(connector?"":"/v1"),
      {type:"url",required:true,maxLength:1024,autocapitalize:"off"});
  const key=input("",previous.hasKey?t("keySaved"):t("optional"),{type:"password",autocomplete:"new-password",maxLength:4096});
  const model=input(previous.model||(officialLocal?"vey-local":""),t("modelId"),{required:!connector,maxLength:180,autocapitalize:"off"});
  const context=connector?null:contextFields(previous);
  // A different model ID may have a different total window.
  model.addEventListener("input",()=>{if(previous.model)context?.reset();resetCache();syncCache();});
  const route=select(proxyOptions(),previous.proxyId||"");
  let stream=previous.stream!==false, legacy=previous.legacy===true, fallback=previous.fallback===true, clearKey=false;
  const cache=select(["auto","off","prefix","conversation"].map(k=>[k,t(k==="auto"?"auto":"cache_"+k)]),
    previous.messageCache||"auto");
  const cacheField=field(t("messageCache"),cache,t("cacheScope"));
  const cacheReview=muted("cacheReview");
  const resetCache=()=>{
    if(cache.value==="prefix"||cache.value==="conversation")cache.value="off";
  };
  const syncCache=()=>{
    const shown=!connector&&choices.value==="anthropic";
    const changed=!!previous.id&&(choices.value!==previous.provider||
      url.value.trim().replace(/\/+$/,"")!==previous.baseURL||model.value.trim()!==previous.model||
      !!key.value.trim()||clearKey);
    cache.disabled=changed&&!!previous.messageCache&&previous.messageCache!=="auto";
    if(cache.disabled)cache.value="off";
    else if(changed)resetCache();
    cacheField.hidden=!shown;
    cacheReview.hidden=!shown||!changed;
    for(const option of cache.children)
      if(option.value==="prefix"||option.value==="conversation")option.disabled=changed;
  };
  key.addEventListener("input",()=>{resetCache();syncCache();});
  const clear=previous.hasKey?toggle("clearKey",false,v=>{
    clearKey=v;
    if(v)key.value="";
    syncRoute();
  }):null;
  const trial=toggle("webTrial",previous.keyless===true,()=>syncRoute(),"webTrialNote");
  const trialBox=trial.querySelector("input");
  const webNote=muted("webSetup");
  const braveNote=muted("webBraveNote");
  const fallbackField=toggle("fallback",fallback,v=>fallback=v,"fallbackNote");
  fallbackField.hidden=!route.value;
  route.addEventListener("change",()=>{fallbackField.hidden=!route.value;});
  const legacyField=toggle("legacy",legacy,v=>legacy=v);
  legacyField.hidden=type!=="mcp";
  const excluded=dom("textarea",{rows:3,maxLength:32768,spellcheck:false,value:previous.excludedMethods||""});
  const exclusions=field(t("excludedMethods"),excluded,t("excludedMethodsNote"));
  exclusions.hidden=type!=="mcp";
  let images=!!previous.images;
  const photoFlag=toggle("allowImages",images,v=>images=v,"allowImagesNote");
  photoFlag.id="modelImages";
  photoFlag.hidden=connector||!visionProvider(type);
  const formatNote=dom("p",{class:"muted"},plugin?
    [sourceLabel(plugin.sourceId,plugin.publisher),plugin.entry.id,plugin.entry.adapter,t("catalogNote")].join(" · "):t("serviceNote"));
  choices.addEventListener("change",()=>{
    const next=choices.value;
    resetCache();
    name.placeholder=plugin?plugin.entry.name:formats[next][0];
    url.value=plugin?url.value:formats[next][1];
    model.value="";
    context?.reset();
    key.value="";
    trialBox.checked=false;
    legacyField.hidden=next!=="mcp";
    exclusions.hidden=next!=="mcp";
    photoFlag.hidden=connector||!visionProvider(next);
    images=false;
    photoFlag.querySelector("input").checked=false;
    syncRoute();
  });
  const nearby=()=>!!(officialLocal||previous.localOnly||/^https?:\/\/127\.0\.0\.1(?::|\/|$)/.test(url.value.trim()));
  const localNote=dom("div",{class:"local-note"},muted(localHostNote()),muted("localBoundary"),muted("localKey"));
  const syncRoute=()=>{
    const local=nearby();
    localNote.hidden=!local;
    route.disabled=local;
    if(local) {
      route.value="";
      fallback=false;fallbackField.querySelector("input").checked=false;fallbackField.hidden=true;
      images=false;photoFlag.querySelector("input").checked=false;
    }
    const kind=choices.value,web=webProviders.includes(kind);
    url.readOnly=kind==="brave"||kind==="tavily";
    trial.hidden=kind!=="tavily";
    if(kind!=="tavily"||(previous.hasKey&&!clearKey))trialBox.checked=false;
    trialBox.disabled=!!previous.hasKey&&!clearKey;
    key.disabled=clearKey||trialBox.checked;
    if(trialBox.checked)key.value="";
    const requiresKey=web&&url.value.trim().replace(/\/+$/,"")===formats[kind][1]&&!trialBox.checked;
    key.required=(local||requiresKey)&&!previous.hasKey&&!clearKey;
    key.placeholder=key.required||key.disabled?"":previous.hasKey?t("keySaved"):t("optional");
    webNote.hidden=!web;
    braveNote.hidden=kind!=="brave";
    photoFlag.hidden=local||connector||!visionProvider(choices.value);
    syncCache();
  };
  url.addEventListener("input",()=>{resetCache();syncRoute();});
  syncRoute();
  const ticket=panelRevision+1;
  const active=()=>panel.open&&ticket===panelRevision;
  // Keep the first submit button as the keyboard default. Changing the
  // recipient of ordinary messages always takes a separate explicit choice.
  const use=previous.id&&!connector?dom("button",{type:"submit",class:"secondary"},t("saveAndUse")):null;
  const buttons=[];
  if(previous.id) buttons.push(action(t("delete"),async()=>{
    if(!active()||use?.disabled)return;
    if(!await ask(previous.name,[muted("deleteNote")],t("delete"),t("cancel"),true)) return;
    if(!active()||use?.disabled)return;
    config=await rpc("service.delete",{value:{id:previous.id}});
    invalidateApprovals();
    normalize();
    await savePrefs();
    renderControls();
    up();
  },"danger"));
  const fields=[formatNote,localNote,field(t("format"),choices),field(t("name"),name),field(t("url"),url),
    field(t("api"),key),clear,connector?trial:null,connector?webNote:null,connector?braveNote:null,
    connector?null:field(t("modelId"),model),...(context?.rows||[]),cacheField,cacheReview,
    field(t("proxy"),route),fallbackField,
    connector?legacyField:toggle("stream",stream,v=>stream=v),connector?exclusions:null,photoFlag,
    use?muted("useModelNote"):null];
  const editor=form(fields,async select=>{
    if(!active())return;
    if(select&&navigationBusy())throw {error:"busy"};
    stopServiceCheck?.();
    syncRoute();
    const provider=choices.value,id=previous.id||uuid();
    const value={id,provider,name:name.value.trim()||name.placeholder,baseURL:url.value.trim(),
      apiKey:key.value.trim(),clearKey,keyless:provider==="tavily"?trialBox.checked:undefined,
      model:connector?"":model.value.trim(),...context?.value(),proxyId:route.value,
      messageCache:provider==="anthropic"?cache.value:undefined,
      excludedMethods:provider==="mcp"?excluded.value:undefined,
      stream,legacy,fallback,images:visionProvider(provider)&&images,binding:plugin?bindingFor(plugin):undefined};
    validation(value.name&&value.baseURL&&(connector||value.model));
    if(select&&!usableChatModel({...previous,baseURL:value.baseURL,proxyId:value.proxyId,
        hasKey:!!value.apiKey||(!clearKey&&previous.hasKey)}))throw {error:"modelUnavailable"};
    const before=config;
    const updated=await rpc("service.save",{value});
    // An older editor can finish after a newer save. Never roll the visible
    // routes back or let a dismissed editor change the selected model.
    key.value="";
    const superseded=config!==before;
    if(superseded&&updated.revision<=config.revision)return;
    config=updated;
    invalidateApprovals();
    // Editing a selected connector must not silently select a different
    // service or change a paid binding to a keyless one.
    if(previous.id&&(provider!==previous.provider||value.baseURL!==previous.baseURL||
        !!value.keyless!==!!previous.keyless))
      for(const name of ["search","read"])if(preferences[name+"Id"]===id)selectDestination(name);
    normalize();
    renderControls();
    if(!active()&&!connector)return;
    if(select||(!connector&&!previous.id)) {
      const saved=models().find(s=>s.id===id);
      if(superseded||!saved||saved.provider!==provider||saved.model!==value.model)throw {error:"consent"};
      if(select&&!usableChatModel(saved))throw {error:"modelUnavailable"};
      if(!await useSavedModel(saved,active))return;
      renderControls();
    } else await savePrefs();
    if(!active())return;
    up();
    notify(t("saved"));
  },buttons,t("save"),use);
  const elements=[editor];
  if (previous.id && !webProviders.includes(previous.provider)&&!previous.localOnly&&!officialLocal) {
    const results=dom("div",{class:"rows",role:"status","aria-live":"polite"});
    const revision=config.revision||0;
    // Only a saved service ID and its revision may cross the bridge. Never
    // test a different recipient from the one displayed in this editor.
    const changed=reply=>(config.revision||0)!==revision||choices.value!==previous.provider||
      url.value.trim()!==previous.baseURL||key.value.length!==0||clearKey||
      route.value!==(previous.proxyId||"")||fallback!==!!previous.fallback||
      (connector&&legacy!==!!previous.legacy)||
      (reply&&(model.value.trim()!==previous.model||stream!==(previous.stream!==false)));
    const stale=reply=>{
      if(!active())return true;
      if(!changed(reply))return false;
      replace(results,muted("saveBeforeCheck"));
      return true;
    };
    const clearResult=()=>{if(active()){stopServiceCheck?.();replace(results);}};
    editor.addEventListener("input",clearResult);
    editor.addEventListener("change",clearResult);
    const check=action(t("verify"),()=>test(false),"secondary stretch","retry");
    const send=connector?null:action(t("testReply"),()=>test(true),"secondary stretch","chat");
    async function test(reply) {
      if(use?.disabled||stopServiceCheck||stale(reply)||reply&&!send)return;
      const pending=new Set();
      let stopped=false;
      const cancel=()=>{
        if(stopped)return;
        stopped=true;
        for(const target of pending)void rpc("cancel",{target}).catch(()=>{});
        if(active())replace(results,muted("stopped"));
      };
      stopServiceCheck=cancel;
      check.disabled=true;
      if(send)send.disabled=true;
      replace(results,muted("loading"),action(t("stop"),cancel,"secondary","stop"));
      try {
        const data=reply?
          await rpc("probe.reply",{serviceId:previous.id,revision},null,pending):
          await rpc(previous.provider==="mcp"?"mcp":"probe",{serviceId:previous.id},null,pending);
        if(stopped||stale(reply))return;
        if(reply) {
          if(data?.received!==true)throw {error:"empty"};
          replace(results,dom("p",{},t("testReplyReceived")));
          return;
        }
        const list=data.tools||data.models||[];
        const label=data.tools?"connected":list.length?"modelListReceived":"modelListEmpty";
        replace(results,dom("p",{},t(label)+(data.tools||list.length?" · "+list.length:"")));
        if(data.usage) results.append(dom("p",{},Object.entries(data.usage).map(([key,v])=>key+" "+v).join(" · ")));
        if(data.usageStatus) results.append(dom("p",{class:"error"},"/v1/usage · HTTP "+data.usageStatus));
        if (data.tools) results.append(dom("p",{},list.join(" · ")));
        else if(list.length) {
          const choose=select([["",t("choose")],...list.map(m=>[m,m])],"",value=>{
            if(value) {
              if(value!==model.value){context?.reset();resetCache();}
              model.value=value;syncCache();model.scrollIntoView({block:"nearest"});
            }
          });
          results.append(field(t("modelId"),choose));
        }
      } catch(e) {
        if(stopped||stale(reply))return;
        const specific={model_key:"testReplyKey",empty:"testReplyEmpty",
          model_refused:"testReplyRefused",output_limit:"testReplyLimit"};
        const message=reply&&known(specific,e?.error)?t(specific[e.error]):reason(e);
        replace(results,dom("p",{class:"error"},message));
        if(!reply&&!connector&&e?.error==="http"&&[404,405,501].includes(e.status))
          results.append(muted("modelListUnavailable"));
      } finally {
        if(stopServiceCheck===cancel)stopServiceCheck=null;
        check.disabled=false;
        if(send)send.disabled=false;
      }
    }
    if(send)elements.push(dom("section",{class:"card"},muted("testReplyNotice"),
      dom("div",{class:"field-row"},check,send),results));
    else elements.push(check,results);
  }
  page(plugin?plugin.entry.name:previous.id?t("edit"):connector?t("addConnector"):t("addModel"),elements,up);
}
// Store only the chosen ID and the native generation. The separate history
// receipt still requires review before prior messages can change recipients.
async function useSavedModel(model,active) {
  if(navigationBusy())throw {error:"busy"};
  const version=routeVersion(model);
  if(version<0)throw {error:"consent"};
  const current=()=>active()&&config.services.includes(model)&&routeVersion(model)===version;
  const task=pendingWrites.then(async()=>{
    if(!current())return false;
    const next={...preferences,model:model.id,modelVersion:version};
    if(!acceptsNotes(model,next))delete next.noteRoute;
    await recordRPC("write",{record:"prefs",value:next});
    // A panel change while storage was writing invalidates this selection.
    // Restore the current choice before any queued operation can observe it.
    if(!current()) {
      await recordRPC("write",{record:"prefs",value:preferences});
      return false;
    }
    selectDestination("model",model);
    return true;
  });
  pendingWrites=task.catch(()=>{});
  return task;
}
function selectModel() {
  const available=models();
  if(!available.length) {serviceEditor({},closePanel);return;}
  const ticket=panelRevision+1;
  page(t("model"),[
    group(...available.map(s=>item("model",s.name,async()=>{
      if(!await useSavedModel(s,()=>panel.open&&ticket===panelRevision))return;
      closePanel();
      renderControls();
    },[s.model,windowLabel(s),proxyName(s.proxyId),serviceOrigin(s)].filter(Boolean).join(" · "),currentDestination("model",s)))),
    action(t("addModel"),()=>serviceEditor({},selectModel),"secondary stretch","plus"),
    action(t("services"),()=>services(selectModel),"secondary stretch","settings")
  ]);
}
function proxies(up) {
  const here=()=>proxies(up);
  const cards=config.proxies.map(p=>dom("div",{class:"card"},
    item("shield",p.name,()=>proxyEditor(p,here),p.limit+" · "+(p.rpm?p.rpm+"/min":"∞")),
    dom("p",{},p.requests+" "+t("requests")+" · "+formatBytes(p.bytes)+" · "+p.fallbacks+" "+t("fallbacks"))));
  page(t("proxies"),[muted("proxiesNote"),...cards,
    action(t("addProxy"),()=>proxyEditor({},here),"primary stretch","plus"),
    config.services.some(s=>!s.localOnly)?action(t("routes"),()=>routes(here),"secondary stretch","sliders"):null,
    cards.length?muted("usageNote"):null],up);
  rpc("config").then(async value=>{
    if (panel.open && panel.querySelector("h2")?.textContent===t("proxies") && JSON.stringify(value)!==JSON.stringify(config)) {
      config=value;
      await refreshNoteRoute();
      if(panel.open&&panel.querySelector("h2")?.textContent===t("proxies"))here();
    }
  }).catch(report);
}
function formatBytes(count) {
  if(!count) return "0 B";
  let n=0;
  while(count>=1024&&n<4){count/=1024;n++;}
  return count.toFixed(n?1:0)+" "+["B","KB","MB","GB","TB"][n];
}
function proxyEditor(old,up) {
  const name=input(old.name||"","",{required:true,maxLength:100});
  const url=input("",old.id?t("keySaved"):"https://user:password@proxy.example:443",
    {type:"password",required:!old.id,autocomplete:"new-password",maxLength:1024});
  const count=input(old.limit||4,"",{type:"number",required:true,min:1,max:128});
  const rpm=input(old.rpm||0,"",{type:"number",required:true,min:0,max:1000});
  const buttons=old.id?[action(t("delete"),async()=>{
    if(!await ask(old.name,[muted("deleteNote")],t("delete"),t("cancel"),true)) return;
    if(preferences.registryProxy===old.id) throw {error:"in_use"};
    config=await rpc("proxy.delete",{value:{id:old.id}});
    await refreshNoteRoute();
    up();
  },"danger")]:[];
  page(old.id?t("edit"):t("addProxy"),[form([
    field(t("name"),name),field(t("endpoint"),url),field(t("concurrent"),count),field(t("perMinute"),rpm)
  ],async()=>{
    config=await rpc("proxy.save",{value:{id:old.id||uuid(),name:name.value.trim(),url:url.value.trim(),
      limit:Number(count.value),rpm:Number(rpm.value)}});
    await refreshNoteRoute();
    url.value="";
    up();
    notify(t("saved"));
  },buttons)],up);
}
function routes(up) {
  const selected=new Set();
  const list=group();
  const all=toggle("chooseAll",false,value=>{
    list.querySelectorAll("input").forEach(el=>{el.checked=value;el.dispatchEvent(new Event("change"));});
  });
  for(const s of config.services) {
    if(s.localOnly)continue;
    const row=toggle(s.name,false,v=>{if(v) selected.add(s.id);else selected.delete(s.id);});
    row.querySelector("div").append(dom("p",{},proxyName(s.proxyId)));
    list.append(row);
  }
  let fallback=false;
  const flag=toggle("fallback",false,v=>fallback=v,"fallbackNote");
  flag.hidden=true;
  const route=select(proxyOptions(),"",value=>flag.hidden=!value);
  page(t("routes"),[form([all,list,field(t("proxy"),route),flag],async()=>{
    validation(selected.size>0);
    config=await rpc("routes",{value:{id:"batch",ids:[...selected],proxyId:route.value,fallback}});
    await refreshNoteRoute();
    up();
  })],up);
}
// SDK metadata is useful only if it came from a finished request. Accept
// known parameters only, including when reading an older protected thread.
const effortKinds={native:"effortNative",mapped:"effortMapped",custom:"effortCustom",default:"effortDefault",
  unmapped:"effortUnmapped",limited:"effortLimited"};
const effortLevels={auto:"effortMissing",none:"effortOff",minimal:"effortMinimal",low:"low",medium:"medium",
  high:"high",xhigh:"effortXHigh",max:"max",budget:"effortBudget"};
const known=(table,key)=>typeof key==="string"&&Object.prototype.hasOwnProperty.call(table,key);
function publicEffort(raw,worker=false) {
  if(!(depthSteps.includes(raw?.selected)||(worker&&raw?.selected==="none"))||!known(effortKinds,raw.effortSource)||
     !known(effortLevels,raw.appliedEffort))return null;
  const data={selected:raw.selected,appliedEffort:raw.appliedEffort,effortSource:raw.effortSource};
  const field=raw.effortField,value=raw.effortValue;
  const fields=["reasoning.effort","reasoning_effort","output_config.effort","thinking.type",
    "generationConfig.thinkingConfig.thinkingLevel","generationConfig.thinkingConfig.thinkingBudget"];
  if(fields.includes(field)&&typeof value==="string"&&
    (/^(?:none|minimal|low|medium|high|xhigh|max|disabled)$/i.test(value)||
    (field.endsWith("thinkingBudget")&&/^(?:-1|\d{1,8})$/.test(value)))) {
    data.effortField=field;
    data.effortValue=value;
  }
  if(["enabled","disabled","adaptive","between_tools"].includes(raw.thinkingType))data.thinkingType=raw.thinkingType;
  if(Number.isSafeInteger(raw.outputLimit)&&raw.outputLimit>0&&raw.outputLimit<=16777216)data.outputLimit=raw.outputLimit;
  return data;
}
function effortCode(effort) {
  const code=[];
  if(effort.effortField)code.push(effort.effortField+" = "+effort.effortValue);
  if(effort.thinkingType&&effort.effortField!=="thinking.type")code.push("thinking.type = "+effort.thinkingType);
  return code;
}
function effortCard(record,planned,preview=false) {
  const effort=publicEffort(record);
  if(preview&&known(compatibilityErrors,record?.compatibilityIssue))
    return dom("p",{class:"error"},reason({error:record.compatibilityIssue}));
  if(!effort)return null;
  if(preview&&effort.selected==="auto")return muted("effortAutomatic");
  const code=effortCode(effort);
  const choice=[t("effortSelected")+" · "+t(effort.selected)];
  if(!preview&&depthSteps.includes(planned))choice.push(t("effortResolved")+" · "+t(planned));
  return dom("section",{class:"card effort-summary"},
    dom("strong",{},t(preview?"effortPreview":"effortInitial")),
    dom("p",{},choice.join("  /  ")),dom("p",{},t("effortSent")+" · "+t(effortLevels[effort.appliedEffort])),
    muted(effortKinds[effort.effortSource]),code.length?dom("pre",{dir:"ltr"},code.join("\n")):null,
    preview&&!code.length&&effort.effortSource==="unmapped"&&effort.appliedEffort==="auto"
      ?muted(effort.selected==="max"?"effortMaxInstructions":"effortCommonInstructions"):null,
    effort.outputLimit?dom("p",{},t("effortOutput")+" · "+effort.outputLimit):null,
    muted(preview?"effortPreviewNote":"effortNotice"));
}

function depth(up=null,selection=preferences.depth) {
  const scale=input(depthSteps.indexOf(selection),"",{type:"range",min:0,max:4,step:1,
      "aria-label":t("depth")});
  const cells=dom("div",{class:"ticks"});
  const preview=dom("div",{class:"effort-preview","aria-live":"polite",hidden:true});
  let records=null;
  const show=()=>{
    const n=Number(scale.value);
    scale.dataset.effort=depthSteps[n];
    scale.setAttribute("aria-valuetext",t(depthSteps[n]));
    const card=effortCard(records?.[depthSteps[n]],null,true);
    preview.hidden=!card;
    replace(preview,card);
    for (const [i,button] of [...cells.children].entries()) button.classList.toggle("sel",i===n);
  };
  const commit=async()=>{
    preferences.depth=depthSteps[Number(scale.value)];
    await savePrefs();
    renderControls();
    if(up)up();else closePanel();
  };
  depthSteps.forEach((step,n)=>cells.append(action(t(step),()=>{scale.value=n;show();return commit();},"")));
  scale.addEventListener("input",show);
  show();
  const chosen=service(),options=chatCapabilities();
  const budget=canSustain(chosen)?item("timer",t("sustained"),
    ()=>sustainedSettings(()=>depth(up,depthSteps[Number(scale.value)])),
    sustainedFor(chosen)?sustainedSummary():t("offline"),false,"sustained-control"):null;
  page(t("depth"),[dom("div",{class:"depth-scale"},scale,cells),budget,muted("depthNote"),preview,
    action(t("done"),commit,"primary stretch")],up);
  const revision=panelRevision;
  if(options.ready)void rpc("effort.preview",{serviceId:chosen.id,revision:config.revision||0,
    ...sustainedOptions(chosen),tools:options.any}).then(data=>{
    if(revision===panelRevision&&service()?.id===chosen.id){records=data;show();}
  }).catch(()=>{});
}
const canSustain=model=>!localChat()&&usableChatModel(model)&&!model.localOnly&&currentDestination("model",model);
const sustainedFor=model=>!!preferences.sustainedTokens&&canSustain(model);
const sustainedOptions=model=>sustainedFor(model)?{sustainedTokens:preferences.sustainedTokens,
  sustainedMinutes:preferences.sustainedMinutes,sustainedRounds:preferences.sustainedRounds}:{};
function sustainedSummary() {
  return sustainedTotal()+" · "+t("sustainedSummary").replace("{minutes}",preferences.sustainedMinutes)
    .replace("{rounds}",preferences.sustainedRounds);
}
const sustainedTotal=()=>tokenCount(preferences.sustainedTokens)+" "+t("tokenUnit");
function chatTools(up=null) {
  const {calculate,clock,search,reader,mcp,lookup,any}=chatCapabilities();
  if(!any) {if(up)up();else closePanel();return;}
  const rows=[];
  const destination=s=>dom("p",{dir:"auto"},s===deviceReader?t("deviceReader"):displayWeb(s.name)+" · "+recipient(s));
  const row=(name,sym,key,source)=>dom("li",{"data-tool":name},
    icon(sym),dom("div",{},t(key),source?destination(source):null));
  if(calculate)rows.push(row("calculate","calculator","chatCalculate"));
  if(clock)rows.push(row("local_time","time","chatClock"));
  if(lookup)rows.push(row("memory_search","memory","lookupTool",service()));
  if(search)rows.push(row("web_search","search","webSearch",search));
  if(reader)rows.push(row("page_read","network","pageRead",reader));
  page(t("chatTools"),[
    rows.length?muted("chatToolsNote"):null,
    rows.length?dom("ul",{class:"chat-tool-list"},...rows):null,
    reader===deviceReader?muted("deviceReaderNote"):null,
    mcp?dom("section",{class:"chat-connector"},dom("h3",{},icon("plug",17),t("selectedMcp")),
      destination(mcp),muted("connectorConsent")):null,
    action(t("manageTools"),()=>tools(()=>chatTools(up)),"secondary stretch manage-tools","sliders")
  ],up,"chat-tools-overview");
}
// Optional one-time setup. This path adds an ordinary saved connector. It
// cannot discover models, make a lookup, or use a key from another account.
function trialSearchSetup(ticket,reopen) {
  const selected=service();
  const canOffer=()=>permitsDeviceReader()&&!state.temporary&&!state.private&&!state.privateMode&&
    !preferences.searchId&&!known(preferences,"searchVersion")&&!deepSeekWeb()&&noSavedWebService();
  if(!canOffer())return null;
  const panelHere=()=>panel.open&&ticket===panelRevision;
  const start=action(t("startSearchTrial"),async()=>{
    if(start.disabled||!panelHere()||service()!==selected||!canOffer())return;
    if(navigationBusy())throw {error:"busy"};
    const key=permissionKey(selected),before=config,thread=state;
    // The reader can change without reopening this panel.
    const holdReader=webChoice("readId")===deviceReader;
    start.disabled=true;
    const task=pendingWrites.then(async()=>{
      if(!panelHere()||pendingWrites!==settled||config!==before||state!==thread||
         !canOffer()||permissionKey(selected)!==key||navigationBusy())return;
      const id=uuid(),[name,baseURL]=formats.tavily;
      const result=await rpc("service.save",{value:{id,name,provider:"tavily",baseURL,
        apiKey:"",keyless:true,model:"",proxyId:"",fallback:false,stream:false}});
      const unchanged=config===before&&state===thread&&service()===selected&&permissionKey(selected)===key;
      // The service and its selection are separate protected records. An
      // interrupted setup can leave a saved, unselected connector, never a
      // grant for a newly edited account.
      if(!unchanged&&result.revision<=config.revision)return;
      config=result;
      normalize();
      invalidateApprovals();
      renderControls();
      const saved=config.services.find(s=>s.id===id);
      if(!unchanged||!saved||!eligibleWeb(saved,"searchId")||saved.provider!=="tavily"||
          saved.baseURL!==baseURL||saved.keyless!==true||saved.hasKey||saved.proxyId||saved.fallback||
          service()?.id!==selected.id||!permitsDeviceReader()||
          result.revision!==(before.revision||0)+1)throw {error:"consent"};
      const snapshot=permissionKey(service());
      const active=()=>panelHere()&&pendingWrites===settled&&config===result&&state===thread&&
        !navigationBusy()&&service()?.id===selected.id&&permissionKey(service())===snapshot;
      if(!active())return;
      const version=routeVersion(saved);
      const next={...preferences,searchId:id,searchVersion:version};
      // Saving the first search account retires automatic reading. Preserve
      // the explicitly disclosed on-device path, including its original URL gate.
      if(holdReader)Object.assign(next,{devicePage:"direct",readId:"",readVersion:0});
      try {await recordRPC("write",{record:"prefs",value:next});}
      catch {throw {error:"trialIncomplete"};}
      if(!active()) {
        await recordRPC("write",{record:"prefs",value:preferences});
        return;
      }
      selectDestination("search",saved);
      if(holdReader) {selectDestination("read");preferences.devicePage="direct";}
      return true;
    });
    const settled=task.catch(()=>{});
    pendingWrites=settled;
    try {
      const enabled=await task;
      if(enabled&&panelHere())notify(t("saved"));
    } finally {
      start.disabled=false;
      renderControls();
      if(panelHere()&&config!==before)reopen();
    }
  },"secondary stretch","search");
  return dom("section",{class:"card"},muted("trialSetupNote"),start);
}

let finishRevocations=0;
// Disabling applies immediately in this window. Only a confirmed write
// can enable a previously disabled, potentially billable final answer.
function finishFromSearchControl(ticket) {
  const here=()=>panel.open&&panelRevision===ticket;
  const row=toggle("finishFromSearch",preferences.finishFromSearch===true,async enabled=>{
    if(!here()||box.disabled)return;
    box.disabled=true;
    if(!enabled) {
      preferences.finishFromSearch=false;
      ++finishRevocations;
      // Never wait for an unrelated record save before publishing an opt-out.
      // This non-granting signal bypasses both hosts' network worker queues.
      if(running?.publicReads)void rpc("web.withdrawFinish").catch(report);
    }
    const saveOff=async()=>{
      const write=()=>recordRPC("write",{record:"prefs",value:{...preferences,finishFromSearch:false}});
      try {await write();}
      catch(e) {if(e?.error!=="vault")throw e;await write();}
    };
    const task=pendingWrites.then(async()=>{
      if(!enabled)return saveOff();
      if(!here()||pendingWrites!==settled)return;
      await recordRPC("write",{record:"prefs",value:{...preferences,finishFromSearch:true}});
      if(!here()||pendingWrites!==settled)return saveOff();
      preferences.finishFromSearch=true;
    });
    const settled=task.catch(()=>{});
    pendingWrites=settled;
    try {await task;}
    catch {notify(t("finishFromSearchSaveFailed"));}
    finally {
      box.checked=preferences.finishFromSearch===true;
      box.disabled=false;
    }
  },"finishFromSearchNote");
  const box=row.querySelector("input");
  return row;
}
// Disabling is immediate. A failed enable must not make saved notes
// available to a future lookup. The initial selection has its own policy.
function lookupControl(ticket) {
  const current=()=>panel.open&&panelRevision===ticket;
  const enabled=()=>!preferences.disabledChatTools.includes("memory_search");
  const row=toggle("lookupTool",enabled(),async on=>{
    if(!current()||box.disabled)return;
    box.disabled=true;
    try {
      if(!on) {
        preferences.disabledChatTools=[...new Set([...preferences.disabledChatTools,"memory_search"])].sort();
        if(confirmation.open&&confirmation.querySelector(".lookup-disclosure"))back();
        if(running?.noteLookup)revokeActiveNotes();else invalidateApprovals();
        renderControls();
      }
      const saveOff=async()=>{
        const write=()=>recordRPC("write",{record:"prefs",value:preferences});
        try {await write();}
        catch(e) {if(e?.error!=="vault")throw e;await write();}
      };
      const task=pendingWrites.then(async()=>{
        if(!on)return saveOff();
        if(!current()||pendingWrites!==settled)return;
        const disabled=preferences.disabledChatTools.filter(name=>name!=="memory_search");
        await recordRPC("write",{record:"prefs",value:{...preferences,disabledChatTools:disabled}});
        if(!current()||pendingWrites!==settled)return saveOff();
        preferences.disabledChatTools=disabled;
        invalidateApprovals();
        renderControls();
      });
      const settled=task.catch(()=>{});
      pendingWrites=settled;
      await task;
    } finally {box.checked=enabled();box.disabled=false;}
  },"lookupToolHint");
  const box=row.querySelector("input");
  return row;
}
function tools(up=settings) {
  const here=()=>tools(up);
  const automatic=deepSeekWeb();
  const ticket=panelRevision+1;
  const direct=permitsDeviceReader();
  const selected=service();
  const reselect=selected&&selected.id===preferences.model&&
    (!currentDestination("model",selected)||!Number.isSafeInteger(preferences.modelVersion))&&
    usableChatModel(selected)&&!state.localOnly&&!state.offlineDemo;
  // Enabling a direct website request must survive the protected write.
  // A failed or interrupted activation keeps the previous reader selection.
  async function enableDeviceReader(mode) {
    const active=()=>panel.open&&ticket===panelRevision&&service()===selected&&
      permitsDeviceReader()&&(mode==="direct"||(!deepSeekWeb()&&noSavedWebService()));
    const task=pendingWrites.then(async()=>{
      if(!active())throw {error:"consent"};
      const next={...preferences,readId:"",readVersion:0,devicePage:mode};
      if(mode==="auto")delete next.readVersion;
      await recordRPC("write",{record:"prefs",value:next});
      if(!active()||pendingWrites!==settled) {
        await recordRPC("write",{record:"prefs",value:preferences});
        return;
      }
      selectDestination("read");
      preferences.devicePage=mode;
      if(mode==="auto")delete preferences.readVersion;
    });
    const settled=task.catch(()=>{});
    pendingWrites=settled;
    return task;
  }
  const selector=(name,pref)=>{
    const mcp=pref==="mcpId";
    const role=pref==="searchId"?"search":"read";
    const entries=[["",t("offline")],...config.services.filter(s=>mcp?s.provider==="mcp":eligibleWeb(s,pref))
      .map(s=>[s.id,mcp?s.name:webLabel(s)])];
    if(!mcp&&automatic)entries.push(["+deepseek",t("auto")+" · DeepSeek"]);
    const page=pref==="readId";
    if(page&&direct) {
      if(!automatic&&noSavedWebService())entries.push(["+auto",t("auto")+" · "+t("deviceReader")]);
      entries.push([deviceReader.id,t("deviceReader")]);
    }
    const choice=()=>{
      const route=mcp?null:webChoice(pref);
      if(route===deviceReader)return preferences.devicePage==="auto"?"+auto":deviceReader.id;
      return automatic&&route===automatic?"+deepseek":preferences[pref];
    };
    const control=select(entries,choice(),async value=>{
      if(!panel.open||ticket!==panelRevision||control.disabled||!entries.some(([key])=>key===value))return;
      if(page&&(value==="+auto"||value===deviceReader.id)) {
        control.disabled=true;
        try {await enableDeviceReader(value==="+auto"?"auto":"direct");}
        finally {control.disabled=false;control.value=choice();renderControls();}
        return;
      }
      if(mcp) {preferences[pref]=value;invalidateApprovals();}
      else {
        selectDestination(role,config.services.find(s=>s.id===value));
        if(value==="+deepseek")delete preferences[role+"Version"];
      }
      renderControls();
      await savePrefs();
    });
    if(mcp)control.disabled=preferences.disabledChatTools.includes("mcp");
    return field(t(name),control);
  };
  const server=selector("mcp","mcpId");
  const capability=(label,name)=>toggle(label,!preferences.disabledChatTools.includes(name),async enabled=>{
    const disabled=new Set(preferences.disabledChatTools);
    if(enabled)disabled.delete(name);else disabled.add(name);
    invalidateApprovals();
    preferences.disabledChatTools=[...disabled].sort();
    preferences.tools=!disabled.has("calculate")||!disabled.has("local_time");
    if(name==="mcp")server.querySelector("select").disabled=!enabled;
    renderControls();
    await savePrefs();
  });
  page(t("tools"),[
    reselect?item("model",t("selectAgain"),selectModel,selected.name):null,
    capability("chatCalculate","calculate"),capability("chatClock","local_time"),lookupControl(ticket),
    switchPref("incremental","incrementalNote"),
    heading("connectors"),capability("chatMcp","mcp"),server,selector("webSearch","searchId"),
    trialSearchSetup(ticket,here),
    config.services.some(s=>s.provider==="brave")?muted("webBraveNote"):null,
    selector("pageRead","readId"),direct?muted("deviceReaderNote"):null,
    automatic?muted("deepSeekWeb"):null,muted("webOptions"),
    finishFromSearchControl(ticket),
    action(t("addConnector"),()=>serviceEditor({provider:"mcp"},here),"secondary stretch","plus")
  ],up);
}
function behavior(up) {
  const instructions=dom("textarea",{maxLength:8192,rows:5,value:preferences.instructions});
  const effort=select(depthSteps.map(x=>[x,t(x)]),preferences.depth);
  const desc=select(["native","guided"].map(x=>[x,t(x)]),preferences.description);
  let reopen=preferences.reopen, persistent=preferences.persistent, hold=preferences.hold;
  let {dismissKeyboard,lowerKeyboard}=preferences;
  const lower=toggle("lowerKeyboard",lowerKeyboard,v=>lowerKeyboard=v,"lowerKeyboardNote");
  lower.hidden=!hold;
  const resume=toggle("reopen",reopen,v=>reopen=v);
  resume.hidden=persistent;
  page(t("behavior"),[form([
    field(t("instructions"),instructions,t("instructionsNote")),field(t("depth"),effort,t("depthNote")),
    field(t("description"),desc),toggle("persistent",persistent,v=>{persistent=v;resume.hidden=v;}),
    resume,switchPref("olderEvidence","olderEvidenceNote"),
    toggle("dismissKeyboard",dismissKeyboard,v=>dismissKeyboard=v),
    toggle("hold",hold,v=>{hold=v;lower.hidden=!v;},"holdNote"),lower,muted(archiveAudio()?"archiveGuide":ordinaryAudio()?"clipGuide":"voiceNoClip")
  ],async()=>{
    if(preferences.instructions!==instructions.value)invalidateApprovals();
    preferences.instructions=instructions.value;
    preferences.depth=effort.value;
    preferences.description=desc.value;
    if (persistent && !preferences.persistent) preferences.home=state.temporary||state.offlineDemo?"":state.id;
    Object.assign(preferences,{persistent,reopen,hold,dismissKeyboard,lowerKeyboard});
    await savePrefs();
    renderControls();
    up();
  })],up);
}
function sustainedFields() {
  const totals=select(sustainedTotals.map(n=>[String(n),n?tokenCount(n):t("offline")]),String(preferences.sustainedTokens));
  const minutes=select(sustainedTimes.map(n=>[String(n),String(n)]),String(preferences.sustainedMinutes));
  const rounds=input(preferences.sustainedRounds,"",{type:"number",min:1,max:64,step:1,required:true,inputMode:"numeric"});
  const sync=()=>{minutes.disabled=rounds.disabled=totals.value==="0";};
  totals.addEventListener("change",sync);sync();
  const rows=[field(t("sustainedTokens"),totals,t("sustainedNote")),
    field(t("sustainedMinutes"),minutes),field(t("sustainedRounds"),rounds)];
  const value=()=>{
    const tokens=Number(totals.value),duration=Number(minutes.value);
    const count=tokens===0?preferences.sustainedRounds:Number(rounds.value);
    validation(sustainedTotals.includes(tokens)&&sustainedTimes.includes(duration)&&Number.isInteger(count)&&count>=1&&count<=64);
    return {sustainedTokens:tokens,sustainedMinutes:duration,sustainedRounds:count};
  };
  return {rows,value};
}
async function saveLimits(changes,up) {
  const revision=panelRevision;
  if(Object.keys(changes).some(key=>changes[key]!==preferences[key])) {
    invalidateApprovals();
    // A failed write must not activate a paid continuation in the composer.
    await writeRecord("prefs",{...preferences,...changes});
    Object.assign(preferences,changes);
    renderControls();
  }
  if(panel.open&&revision===panelRevision)up();
}
function sustainedSettings(up) {
  const limits=sustainedFields(),chosen=service();
  page(t("sustained"),[form(limits.rows,()=>{
    if(service()!==chosen||!canSustain(chosen))throw {error:"consent"};
    return saveLimits(limits.value(),up);
  })],up,"sustained-settings");
}
function advanced(up) {
  const budget=input(preferences.budget,"",{type:"number",min:1024,max:1048576,step:1,required:true,inputMode:"numeric"});
  const limits=sustainedFields();
  let routeLonger=preferences.routeLonger;
  page(t("developer"),[form([field(t("inputBudget"),budget,t("inputBudgetHint")),
    toggle("routeLonger",routeLonger,v=>routeLonger=v,"routeLongerHint"),switchPref("metrics"),...limits.rows],async()=>{
    const value=Number(budget.value);
    validation(Number.isInteger(value)&&value>=1024&&value<=1048576);
    await saveLimits({budget:value,routeLonger,...limits.value()},up);
    renderMessages();
  })],up);
}
function appearance(up) {
  const here=()=>appearance(up);
  const apply=async (key,value,refresh=false)=>{
    preferences[key]=value;
    applySettings();
    if(key!=="replyEmphasis")render();
    if(refresh) here();
    await savePrefs();
  };
  const choose=select([["system",t("system")],...languageChoices],
    preferences.language,v=>apply("language",v,true));
  const mode=select(["system","light","dark"].map(k=>[k,t(k)]),preferences.theme,v=>apply("theme",v));
  const accents=dom("div",{class:"choices accents",role:"group","aria-label":t("accent")});
  for(const name of accentChoices) accents.append(
    dom("button",{type:"button",title:t(name),"aria-label":t(name),"aria-pressed":preferences.accent===name,
      class:"choice-"+name+(preferences.accent===name?" sel":""),onclick:safe(()=>apply("accent",name,true))},
      preferences.accent===name?icon("check"):null));
  const size=input(preferences.size,"",{type:"range",min:14,max:24,step:1});
  const sizeLabel=field(t("typeSize")+" · "+size.value,size);
  size.addEventListener("input",()=>{
    document.documentElement.style.setProperty("--text-size",size.value+"px");
    sizeLabel.querySelector("span").textContent=t("typeSize")+" · "+size.value;
  });
  size.addEventListener("change",safe(()=>apply("size",Number(size.value))));
  const emphasis=field(t("replyEmphasis"),select(emphasisChoices.map(([id,key])=>[id,t(key)]),
    preferences.replyEmphasis,value=>apply("replyEmphasis",value)));
  emphasis.className+=" emphasis-field";
  emphasis.append(dom("small",{class:"emphasis-preview"},linked(t("emphasisPreview"))));
  const fields=[field(t("language"),choose),field(t("theme"),mode),heading("accent"),accents,sizeLabel,emphasis,
    switchPref("glass"),switchPref("compact")];
  if (platform.platform==="android"&&["Script","Fold","Bloom"].includes(platform.launcher)) {
    const icons=dom("div",{class:"choices"});
    for(const [name,path] of [["Script","mark"],["Fold","fold"],["Bloom","bloom"]]) {
      icons.append(dom("button",{type:"button",class:"launcher"+(platform.launcher===name?" sel":""),
        title:t("icon"+name),"aria-label":t("icon"+name),"aria-pressed":platform.launcher===name,
        onclick:safe(async()=>{
          try {await rpc("launcher",{name});platform.launcher=name;}
          catch(e) {
            if(e?.error!=="launcher_unavailable")throw e;
            platform.launcher="";
            if(panel.open&&panel.classList.contains("appearance"))here();
            notify(t("iconUnavailable"));
            return;
          }
          if(panel.open&&panel.classList.contains("appearance"))here();
        })},dom("img",{src:path+".png",alt:t("icon"+name)})));
    }
    fields.push(heading("launcher"),icons,muted("launcherNote"));
  }
  page(t("appearance"),fields,up,"appearance");
}
// These links stay only in the OS-protected local chat. Never match by text,
// title, order or similarity. A missing receipt differs from a confirmed zero.
function noteRef(ref) {
  const id=typeof ref==="string"?ref:ref?.id;
  if(typeof id!=="string"||!id||exceedsBytes(id,256)||/[\u0000-\u001f\u007f\ud800-\udfff]/u.test(id))return null;
  const value={id};
  if(ref?.ambiguous===true)value.ambiguous=true;
  if(Number.isSafeInteger(ref?.updated)&&ref.updated>=0)value.updated=ref.updated;
  return value;
}
function permitsNotes(thread) {
  return thread&&!thread.temporary&&!thread.privateMode&&!thread.private&&!thread.deleted&&
    !thread.offlineDemo&&!thread.calculator&&!thread.restricted&&!thread.scope;
}
// Missing means an older chat with no exceptions. A malformed list may hide
// a real exclusion, so never fall back to sending the entire notebook.
function chatExclusions(thread) {
  const {excludedNoteIds:ids=[]}=thread;
  if(!Array.isArray(ids)||ids.length>512||ids.some(id=>typeof id!=="string"||!noteRef(id)))return null;
  return new Set(ids);
}
function initialNotes(message) {
  if(!message || message.failure || message.role!=="assistant" || !permitsNotes(state) || !permitsNotes(message))return null;
  const current=message.initialContext;
  if(current!=null) {
    if(current.version!==1||!Array.isArray(current.notes)||current.notes.length>64)return null;
    const refs=current.notes.map(noteRef);
    if(refs.some(r=>!r)||(message.info?.memoryCount!==undefined&&message.info.memoryCount!==refs.length))return null;
    return refs;
  }
  // 1.1 stored the exact used_memories identifiers in info.memories. Read
  // them on demand without rewriting or inventing historical note versions.
  const old=message.info?.memories;
  if(Array.isArray(old)&&old.length<=64) {
    const refs=old.map(id=>typeof id==="string"?noteRef(id):null);
    return refs.some(r=>!r)?null:refs;
  }
  return message.info?.memoryCount===0?[]:null;
}
function reviewableNote(n) {
  return !!noteRef(n) && !localNoteId(n.id) && (n.enabled===undefined || typeof n.enabled==="boolean") &&
    usableNote({...n,enabled:true});
}
// Source bindings never become notebook entries or own properties of the
// public transcript. Storage generations are known only to the native host.
const chatNoteViews=new WeakMap();
const localNoteId=key=>typeof key==="string"&&key.startsWith("~vey.here.");
const corrections=(thread=state)=>chatNoteViews.get(thread)?.entries||[];
const threadBudget=thread=>recordLimit-(chatNoteViews.get(thread)?.bytes||0);
function retireCorrections(previous,next) {
  for(const row of corrections()) {
    const a=previous.filter(n=>n?.id===row.source),b=next.filter(n=>n?.id===row.source);
    if(a.length!==1||b.length!==1||JSON.stringify(a[0])!==JSON.stringify(b[0])) {
      row.active=false;delete row.title;delete row.text;
    }
  }
}
function localCandidate(row) {
  if(!row?.active||!localNoteId(row.id)||!savedNoteChat(state)||state.localOnly||row.scope!==state.id||
     !chatExclusions(state)?.has(row.source)||!Number.isSafeInteger(row.updated)||typeof row.text!=="string")return null;
  const source=currentNote({id:row.source});
  if(!source||!usableNote(source)||source.updated!==row.sourceUpdated||!usableNote({text:row.text,expiresAt:row.expiresAt}))
    return null;
  const item={id:row.id,scope:row.scope,text:row.text,updated:row.updated};
  if(row.expiresAt!=null)item.expiresAt=row.expiresAt;
  return item;
}
function eligibleCandidate(item) {
  if(!localNoteId(item.id))return usableNote(item);
  const current=localCandidate(corrections().find(row=>row.id===item.id));
  return preferences.notes&&!localChat()&&current&&item.scope===current.scope&&
    item.updated===current.updated&&item.text===current.text;
}
function localScope(items) {
  return items.some(n=>localNoteId(n.id))?{noteOwner:state.id,memoryRevision}:{};
}
// Only pass the fields consumed by ranking, expiration and local references.
// Reject collisions before filtering. A hidden duplicate cannot be mistaken
// for a separately enabled note. Existing records are never rewritten here.
function eligibleNotes(lookup=false) {
  const excluded=permitsNotes(state)&&chatExclusions(state);
  if(!excluded)return [];
  const ids=new Map();
  for(const n of notes)if(n?.id)ids.set(n.id,(ids.get(n.id)||0)+1);
  const result=[];
  for(const n of notes) {
    if(excluded.has(n?.id)||localNoteId(n?.id)||!usableNote(n)||!noteRef(n)||ids.get(n.id)!==1)continue;
    const value={id:n.id,text:n.text};
    if(Number.isSafeInteger(n.updated)&&n.updated>=0)value.updated=n.updated;
    if(n.pinned===true)value.pinned=true;
    if(Array.isArray(n.tags))value.tags=n.tags.filter(x=>typeof x==="string").slice(0,64);
    if(n.expiresAt!=null)value.expiresAt=typeof n.expiresAt==="number"?n.expiresAt:Date.parse(n.expiresAt);
    // Legacy dates can still participate in initial matching. A later
    // search needs an exact stored revision and numeric expiration.
    if(lookup) {
      if(n.review===true)value.review=true;
      if((n.expiresAt!=null&&!Number.isSafeInteger(n.expiresAt))||
         (n.updated!=null&&value.updated===undefined)||exceedsBytes(n.text,8192))value.lookupExcluded=true;
    }
    result.push(value);
  }
  if(preferences.notes&&!localChat())for(const row of corrections()) {
    const candidate=localCandidate(row);
    if(candidate&&!ids.has(row.id)&&!excluded.has(row.id))result.push(candidate);
  }
  return result;
}
function currentNote(ref) {
  if(!ref||ref.ambiguous)return null;
  const matches=notes.filter(n=>n?.id===ref.id);
  if(matches.length!==1||!reviewableNote(matches[0]))return null;
  return matches[0];
}
function displayNoteName(note) {
  return typeof note?.title==="string"&&note.title.trim() ? note.title.trim() : t("untitledNote");
}
function noteTimestamp(note) {
  const previous=Number.isSafeInteger(note?.updated)?note.updated:0;
  return Math.max(Date.now(),previous<Number.MAX_SAFE_INTEGER?previous+1:0);
}
function assertCurrent(note) {
  if(!note?.id || currentNote({id:note.id})!==note)throw {error:"noteChanged"};
}
async function removeNote(note,backTo) {
  const revision=panelRevision;
  if(!await ask(t("deleteSavedNote"),[muted("deleteNoteEffect")],t("delete"),t("cancel"),true))return;
  assertCurrent(note);
  if(revision!==panelRevision)return;
  await saveNotes(notes.filter(item=>item!==note));
  if(revision===panelRevision)backTo();
}
async function flipNote(note,backTo) {
  assertCurrent(note);
  const revision=panelRevision,enable=note.enabled===false;
  if(enable&&!await ask(t("enableNote"),[muted("enableNoteEffect")],t("enableNote")))return;
  assertCurrent(note);
  if(revision!==panelRevision)return;
  const revised={...note,updated:noteTimestamp(note),enabled:enable};
  await saveNotes(notes.map(item=>item===note?revised:item));
  if(revision===panelRevision)backTo();
}
function savedNoteChat(thread) {
  // Native record names allow 64 characters including the "thread-" prefix.
  if(!permitsNotes(thread)||typeof thread.id!=="string"||!/^[\w-]{1,57}$/.test(thread.id)||
      !Array.isArray(thread.messages)||!thread.messages.length)return false;
  const entries=index.items.filter(item=>item.id===thread.id);
  return entries.length===1&&permitsNotes(entries[0]);
}
// Editing the first turn inherits choices but creates no record until
// Send. Only branch() can mark this in-memory object as an unsent fork.
const unsentNoteBranches=new WeakSet();
function unsentNoteBranch(thread) {
  return unsentNoteBranches.has(thread)&&permitsNotes(thread)&&thread.messages.length===0&&
    !index.items.some(item=>item.id===thread.id);
}
function chatNoteOptions(message=null) {
  const thread=state,unsent=!message&&unsentNoteBranch(thread);
  const excluded=(unsent||savedNoteChat(thread))&&chatExclusions(thread);
  if(!excluded)return null;
  return {thread,id:thread.id,unsent,excluded,message,position:thread.messages.indexOf(message),revision:panelRevision+1};
}
// Bind the intended change to this sheet, thread, note and (in the inspector)
// exact receipt. The notebook can undo it even after that turn is gone.
function chatNoteAction(options,note,backTo) {
  if(!options)return null;
  const {thread,id,unsent,excluded,message,position,revision}=options;
  if(corrections(thread).some(row=>row.source===note.id))return null;
  const noteId=note.id,restore=excluded.has(noteId),stamp=note.updated;
  if(!restore&&(!message||!usableNote(note)))return null;
  const shown=()=>panel.open&&panelRevision===revision&&state===thread&&thread.id===id;
  const matches=copy=>{
    if(copy?.id!==id)return false;
    if(unsent?copy!==thread||!unsentNoteBranch(copy)||!restore:!savedNoteChat(copy))return false;
    const saved=chatExclusions(copy);
    return saved?.size===excluded.size&&[...excluded].every(key=>saved.has(key))&&
      (!message||initialNotes(copy.messages[position])?.some(ref=>!ref.ambiguous&&ref.id===noteId));
  };
  const current=()=>shown()&&matches(thread)&&(!message||thread.messages[position]===message)&&
    currentNote({id:noteId})===note&&note.updated===stamp&&(restore||usableNote(note));
  const button=action(t(restore?"allowNoteHere":"excludeNoteHere"),async()=>{
    if(!current())return;
    if(navigationBusy()||confirmation.open)throw {error:"busy"};
    button.disabled=savingChatNotes=true;
    navigationRevision++;
    autoSize();
    // Update only the exceptions in the existing protected record. A failed
    // write cannot change eligibility or publish an unsaved transcript.
    const task=pendingWrites.then(async()=>{
      if(!current())return;
      const record="thread-"+id,saved=unsent?thread:await recordRPC("read",{record});
      if(!current())return;
      if(!matches(saved))throw {error:"vault"};
      const existing=new Set([...notes.map(n=>n?.id),...corrections(thread).map(row=>row.source)]);
      const next=[...excluded].filter(key=>key!==noteId&&existing.has(key));
      if(!restore)next.push(noteId);
      const updated={...saved};
      if(next.length)updated.excludedNoteIds=next;
      else delete updated.excludedNoteIds;
      if(next.length>512||exceedsBytes(JSON.stringify(updated),threadBudget(thread)))throw {error:"context_record"};
      if(!unsent)await recordRPC("write",{record,value:updated});
      if(next.length)thread.excludedNoteIds=next;
      else delete thread.excludedNoteIds;
      invalidateApprovals();
      if(shown()) {
        const offset=panel.querySelector(".panel-body").scrollTop;
        backTo();
        panel.querySelector(".panel-body").scrollTop=offset;
      }
    });
    pendingWrites=task.catch(()=>{});
    try {await task;} finally {button.disabled=savingChatNotes=false;autoSize();}
  },"secondary","chat");
  return button;
}
function correctionContext(thread,source,entry=null,message=null) {
  return {thread,source,entry,message,position:thread.messages.indexOf(message),version:memoryRevision,
    configVersion:config.revision};
}
function correctionCurrent(context) {
  const {thread,entry,source,message,position,version}=context;
  if(state!==thread||thread.localOnly||!savedNoteChat(thread)||memoryRevision!==version||
      config.revision!==context.configVersion)return false;
  if(entry)return corrections(thread).includes(entry);
  return message&&thread.messages[position]===message&&currentNote({id:source.id})===source&&usableNote(source)&&
    !chatExclusions(thread)?.has(source.id);
}
async function changeCorrection(context,action,fields={}) {
  if(navigationBusy()||confirmation.open)throw {error:"busy"};
  const {thread,entry,source,message,position,version}=context,screen=panelRevision;
  savingChatNotes=true;navigationRevision++;autoSize();
  const job=pendingWrites.then(async()=>{
    if(screen!==panelRevision||!panel.open||!correctionCurrent(context))throw {error:"noteChanged"};
    const change=entry?{localId:entry.id,updated:entry.updated}:{position,reply:message,original:source};
    const result=await rpc("note.changeHere",{owner:thread.id,source:entry?.source??source.id,
      memoryRevision:version,action,...change,...fields});
    if(result?.previous!==version||result.revision!==version+1||!Array.isArray(result.excluded)||
       !Array.isArray(result.view?.entries)||!Number.isSafeInteger(result.view.bytes))throw {error:"vault"};
    memoryRevision=result.revision;
    if(result.excluded.length)thread.excludedNoteIds=result.excluded;
    else delete thread.excludedNoteIds;
    chatNoteViews.set(thread,result.view);
    invalidateApprovals();
  });
  pendingWrites=job.catch(()=>{});
  try {await job;}finally{savingChatNotes=false;autoSize();}
}
function correctionButton(row,backTo) {
  const thread=state,revision=panelRevision+1;
  return action(t("reviewChatCorrection"),()=>{
    if(!panel.open||panelRevision!==revision||thread!==state||!corrections(thread).includes(row))return;
    const context=correctionContext(thread,currentNote({id:row.source}),row);
    const valid=localCandidate(row),current=panelRevision+1;
    const original=valid?dom("details",{class:"context-note"},dom("summary",{},t("previewChatOriginal"))):null;
    if(original) {
      const body=dom("div",{class:"context-text"});
      original.append(body);
      original.addEventListener("toggle",()=>{
        replace(body);
        if(!original.open||!panel.open||panelRevision!==current||!correctionCurrent(context)||!localCandidate(row))return;
        replace(body,dom("h3",{},displayNoteName(context.source)),
          dom("p",{class:"note",dir:"auto",tabIndex:0},context.source.text));
      });
    }
    const remove=valid?"removeChatCorrection":"unlinkChatCorrection";
    const finish=async restore=>{
      if(!panel.open||panelRevision!==current||!correctionCurrent(context))return;
      const title=t(restore?"restoreChatOriginal":remove);
      const effect=restore?"restoreChatEffect":valid?"removeChatEffect":"unlinkChatEffect";
      if(!await ask(title,[muted(effect)],title,t("cancel"),!restore))return;
      if(!panel.open||panelRevision!==current)return;
      await changeCorrection(context,restore?"restore":"remove");
      if(panel.open&&panelRevision===current)backTo();
    };
    page(t("reviewChatCorrection"),[muted(valid?"chatCorrectionEffect":"chatCorrectionStale"),
      valid?dom("section",{class:"card"},dom("h3",{},displayNoteName(row)),dom("p",{class:"note",dir:"auto"},row.text),original):null,
      valid?action(t("editChatCorrection"),()=>{
        if(panel.open&&panelRevision===current&&correctionCurrent(context)&&localCandidate(row))
          noteEditor({title:row.title,text:row.text},backTo,context);
      },"primary stretch","new"):null,
      valid?action(t("restoreChatOriginal"),()=>finish(true),"secondary stretch"):null,
      action(t(remove),()=>finish(false),"danger stretch","trash")],backTo,"note-context");
  },"secondary","chat");
}
function correctHere(local,note,backTo) {
  if(!local||local.unsent||local.thread.localOnly)return null;
  const link=corrections().find(row=>row.source===note.id);
  if(link)return correctionButton(link,backTo);
  const {message,position,thread,revision}=local;
  if(!message||message.importedHistory||message.partial||message.incomplete||message.complete===false||message.pending||
      typeof message.text!=="string"||!message.text.trim()||
      !message.initialContext||!Number.isSafeInteger(message.info?.memoryCount)||local.excluded.has(note.id)||
      !usableNote(note)||!Number.isSafeInteger(note.updated)||note.updated<0||
      (note.expiresAt!=null&&!Number.isSafeInteger(note.expiresAt))||
      (thread.branch&&(!Number.isSafeInteger(thread.branch.position)||thread.branch.position<0||
        position<=thread.branch.position)))return null;
  const refs=initialNotes(message);
  if(!refs||refs.some(r=>r.ambiguous)||new Set(refs.map(r=>r.id)).size!==refs.length||
     !refs.some(r=>r.id===note.id&&r.updated===note.updated))return null;
  const context=correctionContext(thread,note,null,message);
  return action(t("correctNoteHere"),()=>{
    if(!panel.open||revision!==panelRevision||!correctionCurrent(context))return;
    noteEditor({title:note.title,text:note.text},backTo,context);
  },"secondary","chat");
}
function noteControls(note,backTo,caption,local) {
  const key=note.enabled===false?"enableNote":"disableNote";
  return dom("div",{class:"inline-actions note-actions",role:"group","aria-label":caption},
    correctHere(local,note,backTo),chatNoteAction(local,note,backTo),
    action(t("edit"),()=>noteEditor(note,backTo),"secondary","new"),
    action(t(key),()=>flipNote(note,backTo),"secondary",note.enabled===false?"check":"close"),
    action(t("delete"),()=>removeNote(note,backTo),"danger","trash"));
}
function openNoteContext(message) {
  const refs=initialNotes(message);
  if(!refs?.length || !state.messages.includes(message))return;
  const thread=state,local=chatNoteOptions(message);
  const again=()=>{
    if(panel.open && panel.classList.contains("note-context") &&
        state===thread && state.messages.includes(message))openNoteContext(message);
  };
  let canChoose=false;
  const rows=refs.map((ref,index)=>{
    const note=currentNote(ref);
    const ordinal=t("note")+" "+(index+1);
    if(!note) {
      const link=local&&!ref.ambiguous&&corrections().find(row=>row.id===ref.id||row.source===ref.id);
      const active=link&&localCandidate(link);
      return dom("section",{class:"card note-unavailable"},dom("h3",{},ordinal),
        muted(active?"chatCorrectionUsed":"noteUnavailable"),
        active&&ref.updated!==link.updated?muted("noteChangedSince"):null,
        link?correctionButton(link,again):null);
    }
    const changed=Number.isSafeInteger(ref.updated)&&Number.isSafeInteger(note.updated)&&ref.updated!==note.updated;
    const status=local?.excluded.has(note.id)?"excludedHere":note.enabled===false?"disabledNow":"availableNow";
    if(local&&status!=="disabledNow")canChoose=true;
    const view=dom("details",{class:"context-note"},
      dom("summary",{},dom("span",{},ordinal+" · "+displayNoteName(note))));
    // Keep the body out of the initial DOM and remove it on collapse. Resolve
    // the entry again on expansion to honor deletions and expiry.
    const contents=dom("div",{class:"context-text"});
    view.append(contents);
    view.addEventListener("toggle",()=>{
      if(!view.open) {replace(contents);return;}
      if(currentNote(ref)!==note || state!==thread || !permitsNotes(state)) {again();return;}
      replace(contents,dom("p",{class:"note",dir:"auto",tabIndex:0},note.text));
    });
    return dom("section",{class:"card note-reference"},view,muted(status),
      status==="excludedHere"&&note.enabled===false?muted("disabledNow"):null,
      changed?muted("noteChangedSince"):
        (!Number.isSafeInteger(ref.updated)||!Number.isSafeInteger(note.updated))?muted("noteVersionUnknown"):null,
      noteControls(note,again,ordinal+" · "+displayNoteName(note),local));
  });
  page(t("contextNotes"),[muted("contextExplanation"),muted("noteEditEffect"),canChoose?muted("chatNoteEffect"):null,
    ...rows,action(t("memory"),()=>memories(again),"secondary stretch","memory")],null,"note-context");
}
function hideSensitiveContext() {
  fileReviewEpoch++;
  if(confirmation.open&&(confirmation.querySelector(".research-editor")||confirmation.querySelector(".research-plan")||
     confirmation.querySelector(".file-correction")||confirmation.querySelector(".lookup-disclosure")))back();
  if(!panel.open||(!panel.classList.contains("note-context")&&!panel.classList.contains("research-context")&&
                   !panel.classList.contains("reply-link-context")&&!panel.classList.contains("reply-table-view")&&
                   !panel.classList.contains("saved-search")))return;
  if(confirmation.open)back();
  closePanel();
}
function contextButton(message) {
  const refs=initialNotes(message);
  if(!refs?.length)return null;
  const thread=state,caption=t("notesSupplied")+" · "+refs.length;
  return dom("button",{type:"button",class:"context-button","aria-haspopup":"dialog",
    "aria-label":t("reviewNotes")+" · "+refs.length,onclick:safe(()=>{if(state===thread)openNoteContext(message);})},
    icon("memory",15),dom("span",{},caption));
}
const usageKeys=["inputTokens","outputTokens","totalTokens","cachedTokens","cacheMissTokens","cacheWriteTokens",
  "cacheWrite30mTokens","cacheWrite12hTokens","uncachedInputTokens","reasoningTokens"];
// Read only the numeric allowlist. A complete turn is distinct from the
// requests that supplied just some of its counters.
function usageCard(source) {
  const {usage,usageByRound:parts=[]}=publicInfo(source,0,false);
  const present=u=>Object.keys(u).length>0;
  const line=(key,value,style="")=>dom("div",{class:"usage-value "+style},
    dom("span",{},t(key)),dom("strong",{},value));
  const amount=n=>n===undefined?t("noMetrics"):tokenCount(n);
  const rate=(read,total)=>{
    const percent=100*read/total;
    return (read===0?"0":read===total?"100":percent<0.1?"<0.1":percent>99.9?">99.9":percent.toFixed(1))+"%";
  };
  const card=dom("section",{class:"card usage-card"},dom("h3",{},t("tokenUsage")));
  if(!present(usage)&&!parts.some(present)){
    card.append(muted("noMetrics"));
    return card;
  }
  const valid=u=>{
    const {inputTokens:n,cachedTokens:r,cacheWriteTokens:w,cacheMissTokens:m}=u;
    if(n===undefined)return true;
    if(r>n||w>n||m>n)return false;
    return (r===undefined||m===undefined||m===n-r)&&(r===undefined||w===undefined||w<=n-r);
  };
  const measured=u=>u.inputTokens!==undefined&&u.cachedTokens!==undefined;
  const paired=parts.filter(x=>measured(x)&&valid(x)).length;
  // Arithmetic is display-only. Avoid filling an absent total, including
  // when older clients saved per-request counts without a total.
  const conflict=!valid(usage)||parts.some(x=>!valid(x))||
    (parts.length&&["inputTokens","cachedTokens"].some(k=>usage[k]!==undefined&&
      parts.every(x=>x[k]!==undefined)&&parts.reduce((n,x)=>n+x[k],0)!==usage[k]));
  const partial=parts.length&&paired!==parts.length;
  const complete=!conflict&&!partial&&measured(usage);
  const total=usage.inputTokens,hits=usage.cachedTokens;
  if(complete&&total>0) {
    card.append(line("readShare",rate(hits,total),"usage-share"));
    const bar=dom("div",{class:"usage-meter","aria-hidden":"true"}),fill=dom("div");
    fill.style.width=(100*hits/total)+"%";bar.append(fill);card.append(bar);
  }
  const totals=dom("div",{class:"usage-totals"});
  if(total!==undefined)totals.append(line("usageInput",amount(total)));
  if(!conflict&&!partial)totals.append(line("usageRead",amount(hits)));
  if(complete&&total>0)totals.append(line("usageRemaining",amount(total-hits)));
  if(!conflict&&usage.cacheWriteTokens!==undefined)totals.append(line("writtenInput",amount(usage.cacheWriteTokens)));
  if(!conflict&&usage.uncachedInputTokens!==undefined)totals.append(line("ordinaryInput",amount(usage.uncachedInputTokens)));
  if(usage.outputTokens!==undefined)totals.append(line("usageOutput",amount(usage.outputTokens)));
  if(totals.children.length)card.append(totals);
  if(conflict)card.append(muted("usageConflict"));
  else if(partial)card.append(dom("p",{class:"muted"},t("usagePartial")
      .replace("{shown}",tokenCount(paired)).replace("{all}",tokenCount(parts.length))));
  if(parts.length){
    const byRequest=dom("details",{class:"usage-requests"},dom("summary",{},t("usageRounds")+" · "+parts.length));
    for(const [i,u] of parts.entries()){
      const n=u.inputTokens,r=u.cachedTokens;
      const row=dom("div",{class:"usage-row"},
        line("modelReceipt",String(i+1)));
      if(!present(u))row.append(muted("noMetrics"));
      else if(!valid(u))row.append(muted("usageConflict"));
      else {
        row.append(line("usageInput",amount(n)),line("usageRead",amount(r)+
          (measured(u)&&n>0?" ("+rate(r,n)+")":"")));
        if(u.cacheWriteTokens!==undefined)row.append(line("writtenInput",amount(u.cacheWriteTokens)));
        if(u.outputTokens!==undefined)row.append(line("usageOutput",amount(u.outputTokens)));
      }
      byRequest.append(row);
    }
    card.append(byRequest);
  }
  const raw=dom("details",{class:"usage-raw"},dom("summary",{},t("reportedFields")));
  if(present(usage))raw.append(dom("pre",{class:"muted"},JSON.stringify(usage,null,2)));
  for(const [i,u]of parts.entries())raw.append(dom("p",{},t("modelReceipt")+" "+(i+1)+" · "+
    (Object.entries(u).map(([key,n])=>key+" "+tokenCount(n)).join(" · ")||t("noMetrics"))));
  card.append(raw);
  return card;
}
function publicUsage(usage) {
  const clean={};
  for(const name of usageKeys) {
    const value=usage?.[name];
    if(Number.isSafeInteger(value)&&value>=0)clean[name]=value;
  }
  return clean;
}
function publicInfo(raw,ms,direct) {
  const info={depth:depthSteps.includes(raw?.depth)?raw.depth:"auto",usage:publicUsage(raw?.usage),
      ms:Math.max(0,Math.round(ms)),directFallback:!!direct};
  for(const name of ["estimated","omitted","calls","rounds","toolCount","recovered","window","inputBudget","reserve"])
    if(Number.isSafeInteger(raw?.[name])&&raw[name]>=0)info[name]=raw[name];
  const effort=publicEffort(raw?.effort);
  if(effort)info.effort=effort;
  if(Array.isArray(raw?.usageByRound)&&raw.usageByRound.length===info.rounds&&info.rounds>=2&&info.rounds<=73)
    info.usageByRound=raw.usageByRound.map(publicUsage);
  if(raw?.image===true)info.image=true;
  if(raw?.switched===true)info.switched=true;
  if(info.omitted&&raw?.attachmentOmitted===true)info.attachmentOmitted=true;
  return info;
}
function attachReceipt(reply,result,request) {
  if(request.temporary||request.researchWorker||state.temporary)return;
  const scope=request.approvedContext?.toolScope;
  if(request.noteLookup&&scope?.noteLookup===true&&validLookupCount(result.info?.lookupNotes)) {
    // Keep the warning about possible quotations even when activity
    // diagnostics are suppressed. Never record the query or matched text.
    if(scope.noRecord)reply.lookupContext=true;
    else if(canKeepActivity(request))reply.info.lookupNotes=result.info.lookupNotes;
  }
  const refs=initialNotes({role:"assistant",initialContext:result.initialContext,info:result.info});
  if(!refs||refs.some(ref=>!request.memories.some(n=>n.id===ref.id)))return;
  reply.info.memoryCount=refs.length;
  if(refs.length)reply.initialContext={version:1,notes:refs};
}
// Only the live native result can supply these counts. Never reconstruct
// them from saved info.calls, progress events or the assistant's text.
let toolActivity=new WeakMap(),searchFailures=new WeakMap(),replyBudgets=new WeakMap();
const unusableSearch=e=>e?.ok===false&&e.error==="web_failed"&&e.status===0&&e.searchUnusable===true;
const deepSeekFetch404=e=>e?.ok===false&&e.error==="http"&&e.status===404&&e.deepSeekFetch404===true;
const interruptedReader=reason=>reason==="reader_dns"||reason==="reader_timeout"||reason==="reader_deepseek_404";
// Only the direct, automatic Search and Fetch pair can issue this receipt.
// A failed page read or a status line alone cannot label a saved reply.
function fetchFinishRoute(request,model) {
  return request.finishFromSearch!==false&&request.publicReads===true&&canKeepActivity(request)&&
    Number.isSafeInteger(request.searchFinishRevision)&&request.searchFinishRevision>=0&&
    Number.isSafeInteger(request.webTurn)&&request.webTurn>0&&model&&deepSeekWeb()===model&&
    !model.proxyId&&!model.fallback&&!model.binding&&!request.approvedContext?.switched&&
    request.sourceService===model.id&&request.serviceId===model.id&&
    request.searchId===model.id&&request.readId===model.id;
}
function pageIssueText(issue) {
  if(!issue||!known(pageErrors,issue.reason))return "";
  const status=issue.reason==="page_http"&&Number.isInteger(issue.status)&&issue.status>=300&&issue.status<=599
    ?" · HTTP "+issue.status:"";
  return t(pageErrors[issue.reason])+status;
}
// A local qualification can outlive the individual tool events. It grants
// no permissions, changes no model content and carries no operational data.
function hasExcerptNotice(message) {
  return message.role==="assistant"&&message.searchExcerptsOnly===true&&
    !message.importedHistory&&!message.failure&&!message.partial&&!message.incomplete&&
    typeof message.text==="string"&&!!message.text.trim();
}
function qualifiedText(message,text=message.text) {
  return hasExcerptNotice(message)?t("searchExcerptsOnly")+"\n\n"+text:text;
}
function budgetSelection(model,key,windowSize) {
  return officialDeepSeek(model)&&model.model==="deepseek-flash"&&model.contextWindow===windowSize&&
    !model.proxyId&&!model.fallback&&!model.binding&&!model.plugin&&currentDestination("model",model)&&
    ["auto","medium"].includes(preferences.depth)&&!preferences.sustainedTokens&&permissionKey(model)===key;
}
function canKeepActivity(request) {
  const scope=request.approvedContext?.toolScope;
  return !state.temporary&&!state.private&&!state.privateMode&&!state.offlineDemo&&
    !request.temporary&&!request.private&&!request.privateMode&&!request.research&&!request.researchWorker&&
    !request.researchPlan&&!scope?.noRecord&&!scope?.currentOnly;
}
// The cause and counters belong only to the current in-memory reply.
function keepToolActivity(reply,result,request,issue,fetchFinish=false) {
  const scope=request.approvedContext?.toolScope;
  if(!canKeepActivity(request)||reply.partial||typeof reply.text!=="string"||!reply.text.trim())return;
  const {offered,proposed,started}=result.toolActivity||{};
  if(![offered,proposed,started].every(n=>Number.isSafeInteger(n)&&n>=0&&n<=128)||
     started>proposed||(!offered&&started))return;
  const counts={offered,proposed,started};
  const missed=result.toolActivity.unapproved;
  if(offered>0&&Number.isSafeInteger(missed)&&missed>0&&missed<=proposed-started)counts.unapproved=missed;
  const {searches,pages}=result.webDelivery||{};
  if(proposed&&offered&&(request.searchId||request.readId)&&
     [searches,pages].every(n=>Number.isSafeInteger(n)&&n>=0&&n<=started)&&searches+pages<=started&&
     (!searches||request.searchId)&&(!pages||request.readId))counts.webDelivery={searches,pages};
  if(issue&&proposed&&scope?.readId===deviceReader.id&&request.readId===deviceReader.id)
    counts.pageIssue=issue;
  // The final native response, not a transient progress event, attests to
  // delivery. A suspended renderer can miss the earlier status line.
  const twoSearches=counts.webDelivery?.searches===2&&result.hostedReadIssue==="reader_deepseek_404"&&
    result.finalToolResults===true&&reply.info.rounds===3&&reply.info.calls===3&&
    offered>=2&&offered===reply.info.toolCount&&missed===undefined&&!reply.webPartial;
  if(request.finishFromSearch!==false&&request.publicReads===true&&
     Number.isSafeInteger(request.searchFinishRevision)&&request.searchFinishRevision>=0&&
     request.searchId===request.readId&&request.readId!==deviceReader.id&&
     scope?.readId===request.readId&&scope?.searchId===request.searchId&&
     (counts.webDelivery?.searches===1||twoSearches)&&counts.webDelivery.pages===0&&
     started===searches+1&&proposed===started&&
     interruptedReader(result.hostedReadIssue)&&(!issue||issue.reason===result.hostedReadIssue)&&
     (result.hostedReadIssue!=="reader_deepseek_404"||fetchFinish)) {
    counts.pageIssue={reason:result.hostedReadIssue};
    reply.searchExcerptsOnly=true;
  }
  toolActivity.set(reply,counts);
}
// Measure progress delivered to the renderer. A model step precedes
// transport, a proposal can be declined, and a frame can paint much later.
function replyClock(start) {
  let request,tool,follow,text,phase,invalid=false,last=0,rounds=0,calls=0,resets=0;
  const mark=()=>{
    const ms=performance.now()-start;
    if(!Number.isFinite(ms)||ms<last)invalid=true;
    last=ms;
    return Math.round(ms);
  };
  return {
    step(value) {
      if(value==="tools"&&!rounds)return;
      if(value==="request"&&!rounds)request=mark();
      else if(value==="continue"&&rounds&&phase!=="tool") {
        // A provider can resume the same text without a reset.
        follow=text===undefined?mark():undefined;
      } else invalid=true;
      rounds++;
      phase="model";
    },
    proposal(value) {
      if(!rounds||phase==="reset"||!["calculate","local_time","web_search","page_read","remote"].includes(value))
        invalid=true;
      if(++calls===1)tool=mark();
      phase="tool";
    },
    reset(value) {
      if(!rounds||phase==="reset"||value!=null)invalid=true;
      resets++;
      phase="reset";
      text=undefined;
    },
    visible(value) {
      if(typeof value!=="string"||phase!=="model")invalid=true;
      if(text===undefined)text=mark();
    },
    keep(reply,partialText,elapsed) {
      const counts=toolActivity.get(reply);
      if(!counts||invalid||phase!=="model"||rounds!==reply.info.rounds||!Number.isFinite(elapsed)||last>elapsed||
          calls<counts.started||calls>counts.proposed||!!resets!==!!counts.proposed||resets>counts.proposed||
          text===undefined||partialText!==reply.text)return;
      // Some declined proposals emit no tool event. Identify the first
      // proposal only if we observed all of them.
      counts.timing={request,tool:calls===counts.proposed?tool:undefined,
        follow:counts.proposed?follow:undefined,text};
    }
  };
}
function replyTimingCard(message) {
  const timing=toolActivity.get(message)?.timing;
  if(!timing)return null;
  const row=(key,ms)=>ms===undefined?null:dom("div",{class:"row"},dom("span",{},t(key)),
    dom("strong",{},(ms<100?"<0.1":(ms/1000).toFixed(1))+" "+t("seconds")));
  return dom("section",{class:"card"},dom("h3",{},t("replyElapsed")),
    row("firstModelPrep",timing.request),row("firstToolRequest",timing.tool),
    row("lastModelPrep",timing.follow),row("firstReplyText",timing.text));
}
// Exact links in a reply use byte ranges. Additional public results can
// only come from the terminal native receipt for an ordinary automatic turn.
// This in-memory view is never serialized into a chat or future request.
const linkLabels={page:"pageReceived",excerpt:"replyExcerpt",search:"replySearch",unmatched:"replyUnmatched"};
function keepReplyLinks(reply,counts,key,rows=[],extra=[],limited=false) {
  const web=counts?.webDelivery;
  if(!web||(!web.pages&&!web.searches)||!Array.isArray(rows)||!Array.isArray(extra)||
     !reply.text||reply.text.length>65536||rows.length+extra.length>16||!(rows.length+extra.length))return;
  const bytes=new TextEncoder().encode(reply.text);
  if(bytes.length>65536)return;
  const links=[];
  const add=(address,kind,mentioned)=>{
    if(!known(linkLabels,kind)||(kind==="search"&&!web.searches)||(!mentioned&&kind==="unmatched")||
       ((kind==="page"||kind==="excerpt")&&!web.pages)||!safeSource(address)||
       links.some(entry=>entry.address===address))return false;
    links.push({address,kind,mentioned});
    return true;
  };
  let end=0;
  for(const row of rows) {
    if(!Array.isArray(row)||row.length!==3)return;
    const [start,size,kind]=row;
    if(!Number.isSafeInteger(start)||!Number.isSafeInteger(size)||start<end||size<9||size>512||
       start+size>bytes.length)return;
    end=start+size;
    if(!add(String.fromCharCode(...bytes.subarray(start,end)),kind,true))return;
  }
  for(const row of extra)if(!Array.isArray(row)||row.length!==2||!add(row[0],row[1],false))return;
  counts.citations={links,key,text:reply.text,limited:limited===true};
}
function replyLinksButton(message) {
  const saved=toolActivity.get(message)?.citations;
  const live=()=>saved&&toolActivity.get(message)?.citations===saved&&!state.temporary&&!state.private&&
    !state.privateMode&&!state.offlineDemo&&!state.localOnly&&state.messages.at(-1)===message&&
    !message.partial&&!message.failure&&message.text===saved.text&&service()&&permissionKey(service())===saved.key;
  if(!live())return null;
  const title=t("replySourceList");
  return dom("button",{type:"button",class:"context-button reply-links","aria-haspopup":"dialog",onclick:safe(()=>{
    if(!live())return;
    const body=[];
    for(const mentioned of [true,false]) {
      const rows=saved.links.filter(item=>item.mentioned===mentioned);
      if(!rows.length)continue;
      body.push(heading(mentioned?"replyLinks":body.length?"replyOtherSources":"replyProvidedSources"));
      for(const {address,kind} of rows)body.push(dom("section",{class:"card"},
        dom("div",{class:"row"},dom("h3",{},t(linkLabels[kind])),spacer(),
          ico("copy",t("copyLink")+" · "+address,()=>{if(live())return copy(address);})),
        dom("p",{dir:"ltr",class:"note"},address)));
    }
    if(saved.limited)body.unshift(muted("replyLinksLimited"));
    page(title,[...body,muted("replyLinkNote")],null,"reply-link-context");
  })},icon("attach",15),dom("span",{},title+" · "+saved.links.length));
}
function toolActivityCard(message) {
  const counts=toolActivity.get(message);
  if(!counts)return null;
  const row=(key,n)=>dom("div",{class:"row"},dom("span",{},t(key)),dom("strong",{},String(n)));
  return dom("section",{class:"card"},row("toolsInFirstRequest",counts.offered),
    row("toolCallsProposed",counts.proposed),row("toolCallsStarted",counts.started),
    counts.unapproved?row("callsWithoutApproval",counts.unapproved):null,
    counts.started===0&&counts.unapproved!==counts.proposed
      ?muted(counts.proposed?"toolCallNotStarted":counts.offered?"noToolCall":"firstMenuEmpty"):null,
    counts.webDelivery?row("searchesWithResults",counts.webDelivery.searches):null,
    counts.webDelivery?row("readsWithText",counts.webDelivery.pages):null,
    counts.webDelivery?muted("webDeliveryNote"):counts.started&&!counts.finalToolResults?muted("toolStartNote"):null,
    counts.finalToolResults?muted("finalToolResults"):null,
    counts.pageIssue?dom("p",{class:"muted"},pageIssueText(counts.pageIssue)):null);
}
function hasPrivateContext(message) {
  return !!initialNotes(message)?.length || lookupHistory(message) || (!!message?.info?.recovered && !state.temporary);
}
// A pending history read can switch threads while an existing copy or
// share question is on screen. Cancel only that question, never a send.
let textPrompt=null;
async function deliverText(op,read,live,local,quotes=false) {
  if(!live())return false;
  const text=read();
  const review=async(title,note)=>{
    const prompt={live,install:()=>{textPrompt=prompt;}};
    try {return await ask(t(title),[muted(note)],t(op),t("cancel"),false,prompt)&&live();}
    finally {if(textPrompt===prompt)textPrompt=null;}
  };
  if(local&&!await review("externalCopy","externalCopyNote"))return false;
  if(quotes&&!await review("checkForQuotes","visibleQuotes"))return false;
  if(!live()||((local||quotes)&&read()!==text))return false;
  try {
    if(op==="copy")return await copy(text,live);
    await rpc(op,{text});
  }
  catch(error) {if(live())throw error;return false;}
  return live();
}
async function shareVisible(thread,op,shown=()=>true) {
  if(!thread)throw {error:"vault"};
  const owner=state,{title,messages,temporary,localOnly,offlineDemo}=thread,length=messages.length;
  const live=()=>shown()&&state===owner&&thread.title===title&&thread.messages===messages&&
    messages.length===length&&thread.temporary===temporary&&thread.localOnly===localOnly&&thread.offlineDemo===offlineDemo;
  const sensitive=messages.some(m=>m?.initialContext?.notes?.length ||
    m?.info?.memories?.length || lookupHistory(m) || m?.info?.recovered);
  return deliverText(op,()=>markdown(thread),live,localOnly||offlineDemo,sensitive);
}

// This one device-local choice covers only the selected model generation.
// It grants neither a new recipient for older chats nor access to web tools.
function noteTarget(model,prefs=preferences) {
  return prefs.notes===true&&prefs.confirmEvery===false&&!!model&&!model.localOnly&&!model.fallback&&
    model.id===prefs.model&&prefs.modelVersion===routeVersion(model)&&usableChatModel(model);
}
function acceptsNotes(model,prefs=preferences) {
  const saved=prefs.noteRoute;
  return !!saved&&noteTarget(model,prefs)&&saved.id===model.id&&saved.version===prefs.modelVersion;
}
function clearNoteRoute() {
  delete preferences.noteRoute;
  if(running?.automaticNotes||running?.noteLookup)revokeActiveNotes();
  else invalidateApprovals();
}
async function refreshNoteRoute() {
  if(preferences.noteRoute&&!acceptsNotes(service())) {
    clearNoteRoute();
    await writeRecord("prefs",preferences,true);
  }
  renderControls();
}
function noteSettings() {
  const ticket=panelRevision+1,container=dom("div"),model=service();
  const current=()=>panel.open&&ticket===panelRevision;
  let writing=false;
  const memory=toggle("notes",preferences.notes,v=>change(false,v),"notesNote");
  const draw=()=>{
    const enabled=memory.querySelector("input");
    enabled.checked=preferences.notes;
    enabled.disabled=writing;
    const visible=service()===model&&noteTarget(model)&&!state.localOnly&&permitsNotes(state);
    container.hidden=!visible;
    if(!visible){replace(container);return;}
    const control=toggle("autoNotes",acceptsNotes(model),v=>{
      if(container.querySelector("input")===control.querySelector("input"))return change(true,v);
    },"autoNotesNote");
    control.querySelector("input").disabled=writing;
    control.querySelector("div").append(dom("p",{dir:"ltr"},recipient(model)+" · "+displayWeb(model.model)));
    replace(container,control);
  };
  async function change(grant,on) {
    if(writing||!current())return;
    writing=true;
    try {
      if(!on) {
        // Stop a pending handoff before waiting for protected storage.
        if(!grant) {
          preferences.notes=false;
          delete preferences.noteRoute;
          revokeActiveNotes();
        } else clearNoteRoute();
        draw();
        await writeRecord("prefs",preferences,true);
      } else {
        const valid=()=>current()&&(!grant||(service()===model&&noteTarget(model)&&
          !state.localOnly&&permitsNotes(state)));
        if(!valid())throw {error:"consent"};
        draw();
        const task=pendingWrites.then(async()=>{
          if(!valid())return;
          const patch=grant?{noteRoute:{id:model.id,version:routeVersion(model)}}:{notes:true};
          await recordRPC("write",{record:"prefs",value:{...preferences,...patch}});
          if(!valid()) {
            await recordRPC("write",{record:"prefs",value:preferences});
            return;
          }
          Object.assign(preferences,patch);
          invalidateApprovals();
        });
        pendingWrites=task.catch(()=>{});
        await task;
      }
    } finally {
      writing=false;
      if(current())draw();
      renderControls();
    }
  }
  draw();
  return [memory,container];
}
function memories(up=null) {
  const here=()=>memories(up),local=chatNoteOptions();
  const cards=[];
  let canRestore=false;
  const counts=new Map();
  for(const n of notes)if(n?.id)counts.set(n.id,(counts.get(n.id)||0)+1);
  if(local)for(const entry of corrections())if(!currentNote({id:entry.source}))
    cards.push(dom("section",{class:"card"},muted("chatCorrectionStale"),correctionButton(entry,here)));
  for(const n of notes) {
    if(!reviewableNote(n)||counts.get(n.id)!==1) {
      cards.push(dom("div",{class:"card"},muted("noteUnavailable")));continue;
    }
    const excluded=local?.excluded.has(n.id);
    if(excluded)canRestore=true;
    cards.push(dom("div",{class:"card"},
      n.title?dom("h3",{},displayNoteName(n)):null,dom("p",{class:"note",dir:"auto"},n.text),
      !usableNote(n)?muted("transferNoteOff"):null,excluded?muted("excludedHere"):null,
      noteControls(n,here,displayNoteName(n),excluded?local:null)));
  }
  page(t("memory"),[...noteSettings(),action(t("addNote"),()=>noteEditor({},here),"primary stretch","plus"),
       canRestore?muted("chatNoteEffect"):null,cards.length?heading("library"):muted("notesEmpty"),...cards],up,"note-context");
}
function noteTitlePrefix(raw,body) {
  const title=raw.trim();
  if(!title||/[\p{Cc}\p{Cs}\u2028\u2029]/u.test(raw)||exceedsBytes(title,1024)||
    !body.trim()||transferText(title)||transferText(body))return "";
  const first=body.split(/[\r\n\u0085\u2028\u2029]/,1)[0].trim(),heading="["+title+"]";
  if(first===title||first===heading||exceedsBytes(heading+"\n"+body,8192))return "";
  return heading+"\n";
}
function noteEditor(old,up,correction=null) {
  if(old.id)assertCurrent(old);
  const revision=panelRevision+1,current=()=>panel.open&&revision===panelRevision;
  const name=input(old.title||"",t("untitledNote"),{maxLength:1024});
  const text=dom("textarea",{rows:8,maxLength:8192,required:true,autocomplete:"off",spellcheck:false,value:old.text||""});
  // A single-line input can strip line breaks from a legacy title on load.
  let titleSanitized=name.value!==(old.title||""),inserted="",replacingPrefix=false;
  let composing=false,saving=false,active=old.enabled!==false;
  const locked=()=>composing||saving||name.disabled||text.disabled||text.readOnly;
  const prefix=()=>titleSanitized?"":noteTitlePrefix(name.value,text.value);
  const hint=muted("noteTitleCopy");
  const copy=action(t("addNoteTitle"),()=>{
    if(!current()||locked())return;
    if(old.id)assertCurrent(old);
    if(inserted) {
      if(text.value.startsWith(inserted))text.value=text.value.slice(inserted.length);
      inserted="";
    } else {
      inserted=prefix();
      if(inserted)text.value=inserted+text.value;
    }
    text.scrollTop=0;
    refresh();
  });
  hint.id="note-title-copy";
  copy.setAttribute("aria-describedby",hint.id);
  function refresh() {
    if(locked()){copy.disabled=true;return;}
    // Undo belongs only to the exact prefix inserted in this editor.
    if(inserted&&!text.value.startsWith(inserted))inserted="";
    copy.textContent=t(inserted?"undoNoteTitle":"addNoteTitle");
    copy.disabled=!inserted&&!prefix();
    hint.hidden=copy.disabled;
  }
  for(const control of [name,text]) {
    control.addEventListener("compositionstart",()=>{composing=true;refresh();});
    control.addEventListener("compositionend",()=>{composing=false;refresh();});
  }
  name.addEventListener("input",()=>{titleSanitized=false;refresh();});
  // Pasting a whole note can supply an identical heading in a single edit.
  text.addEventListener("beforeinput",()=>{replacingPrefix=text.selectionStart<inserted.length;});
  text.addEventListener("input",()=>{
    if(replacingPrefix)inserted="";
    replacingPrefix=false;
    refresh();
  });
  refresh();
  const titleAction=dom("div",{class:"inline-actions note-actions"},copy,hint);
  const enable=toggle("transferNoteUse",active,v=>{active=v;});
  page(t(correction?"correctNoteHere":"saveNote"),[form([field(t("title"),name),field(t("note"),text),titleAction,
    correction?null:enable,muted(correction?"chatCorrectionEffect":"notesNote")],async()=>{
    if(!current())return;
    const value=text.value.trim(),title=name.value.trim();
    validation(value);
    if(transferText(value)||transferText(title))throw {error:"transferWrongPicker"};
    if(exceedsBytes(value,8192)||exceedsBytes(title,1024)||(!correction&&!old.id&&notes.length>=512))throw {error:"large"};
    if(correction) {
      if(!correctionCurrent(correction))throw {error:"noteChanged"};
      validation(value!==correction.source?.text);
      saving=copy.disabled=true;
      try {await changeCorrection(correction,correction.entry?"edit":"correct",{text:value,title,review:sensitiveText(value)});}
      finally {saving=false;refresh();}
      if(current()){up();notify(t("saved"));}
      return;
    }
    if(old.id)assertCurrent(old);
    const entry={...old,id:old.id||uuid(),title,text:value,updated:noteTimestamp(old),enabled:active};
    saving=copy.disabled=true;
    try {await saveNotes(old.id?notes.map(n=>n===old?entry:n):[entry,...notes]);}
    finally {saving=false;refresh();}
    if(current()) {
      up();
      notify(t("saved"));
    }
  })],up===closePanel?null:up,"note-context");
}

const official=[
  "https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json",
  "https://gitee.com/wxever/vey-plugins/raw/main/index.json"
];
const installedPlugins=()=>config.installations||[];
const pairKey=(source,id)=>source+"/"+id;
const pinKey=pin=>pairKey(pin.sourceId,pin.entry.id);
const bindingFor=pin=>({sourceId:pin.sourceId,id:pin.entry.id,adapter:pin.entry.adapter});
const sameBinding=(binding,pin)=>binding?.sourceId===pin.sourceId&&binding.id===pin.entry.id&&
    binding.adapter===pin.entry.adapter;
const localTextPin=pin=>pin?.sourceId==="official"&&pin.entry.id==="local-text";
const supportedInstall=pin=>!localTextPin(pin)||pin.entry.adapter==="openai";
const localChat=()=>!!(state?.offlineDemo||state?.localOnly||service()?.localOnly);
const localHostNote=()=>config.localHTTP&&platform.platform==="windows"?"localWindows":"localAndroid";
function sources() {
  return [{sourceId:"official",display:t("official")},
    ...(config.publicCatalogs||[]).map(s=>({sourceId:s.sourceId,display:s.baseURL})),
    ...registryServices().map(s=>({sourceId:s.sourceId,display:registryLabel(s,false)}))];
}
function sourceLabel(sourceId,publisher="") {
  if(sourceId==="official")return t("official");
  if(sourceId==="legacy")return t("legacyInstall");
  const active=sources().find(s=>s.sourceId===sourceId);
  return [active?.display||publisher,!active?t("detachedCatalog"):"",sourceId].filter(Boolean).join(" · ");
}
function serviceOrigin(service) {
  const b=service.binding;
  return b?sourceLabel(b.sourceId)+" · "+b.id:"";
}
function configurePlugin(pin,up) {
  if(!supportedInstall(pin))throw {error:"local_unavailable"};
  serviceEditor({binding:bindingFor(pin)},up);
}
function catalogRequest(op,sourceId) {
  return rpc(op,{sourceId,revision:config.revision||0,proxyId:preferences.registryProxy||""});
}
async function catalogMutation(op,pin) {
  config=await rpc(op,{sourceId:pin.sourceId,pluginId:pin.entry.id,entry:pin.entry,revision:config.revision||0});
  invalidateApprovals();
}
function laterVersion(left,right) {
  const a=left.split(".").map(Number),b=right.split(".").map(Number);
  for(let i=0;i<3;i++)if(a[i]!==b[i])return a[i]>b[i];
  return false;
}
function plugins(up) {
  const here=()=>plugins(up);
  const results=dom("div",{class:"catalog-results"});
  const status=dom("div",{class:"catalog-status","aria-live":"polite"});
  const search=input("",t("searchPlugins"),{type:"search",class:"text-field","aria-label":t("searchPlugins")});
  const profiles=new Map(),warnings=new Map();
  const ticket=panelRevision+1;
  const active=()=>panel.open&&panelRevision===ticket;
  let busy=false,limit=40,installedOnly=false;
  const redraw=()=>{
    if(!active())return;
    const available=new Map();
    for(const [sourceId,profile] of profiles)for(const entry of profile.items)
      available.set(pairKey(sourceId,entry.id),{sourceId,entry});
    const pinned=new Map(installedPlugins().map(pin=>[pinKey(pin),pin]));
    const entries=new Map([...pinned,...[...available].filter(([key])=>!pinned.has(key))]);
    const query=search.value.trim().toLowerCase();
    const rows=[];
    let more=false;
    for(const [key,pin] of entries) {
      const selected=pinned.has(key);
      if(installedOnly&&!selected)continue;
      const incoming=available.get(key),entry=pin.entry;
      const {sourceId}=pin,profile=profiles.get(sourceId);
      const source=sourceLabel(sourceId,pin.publisher);
      const desc=entry.description[languages[locale]];
      if(![entry.name,entry.id,desc,entry.adapter,source].join(" ").toLowerCase().includes(query))continue;
      if(rows.length>=limit){more=true;break;}
      const change=async(op,record=pin)=>{
        if(busy||!active())return;
        busy=true;
        try {
          if(op==="plugin.remove"&&config.services.some(s=>sameBinding(s,pin)))throw {error:"pluginInUse"};
          if(op==="plugin.install"&&selected) {
            const note=record.entry;
            if(!await ask(t("reviewUpdate"),[dom("strong",{},source),
              dom("p",{},entry.name+" · "+entry.version+" → "+note.name+" · "+note.version),
              dom("p",{},note.description[languages[locale]]),muted("catalogNote")],t("updatePlugin")))return;
          }
          if(active())await catalogMutation(op,record);
        } finally {busy=false;redraw();}
      };
      const mismatch=incoming&&incoming.entry.adapter!==entry.adapter;
      const newer=selected&&incoming&&!mismatch&&laterVersion(incoming.entry.version,entry.version);
      const older=selected&&incoming&&!mismatch&&laterVersion(entry.version,incoming.entry.version);
      const drift=selected&&incoming&&!mismatch&&!newer&&!older&&
        (entry.name!==incoming.entry.name||languages.some(l=>entry.description[l]!==incoming.entry.description[l]));
      const remove=action(t(selected?"uninstall":"install"),()=>change(selected?"plugin.remove":"plugin.install"),
        selected?"secondary danger":"secondary",selected?"trash":"download");
      remove.disabled=busy;
      const confirm=newer?action(t("updatePlugin")+" · "+incoming.entry.version,
        ()=>change("plugin.install",incoming),"secondary","retry"):null;
      if(confirm)confirm.disabled=busy;
      const setup=selected&&supportedInstall(pin)?action(t("configure"),()=>configurePlugin(pin,here),"primary","settings"):null;
      if(setup)setup.disabled=busy;
      const flags=[selected?t("installed"):"",profile?.bundled?t("builtIn"):"",
        profile?.cached?t("cachedIndex"):"",profile?.mirror?t("usingMirror"):""].filter(Boolean);
      rows.push(dom("section",{class:"card catalog-entry","data-source":sourceId,"data-plugin":entry.id},
        dom("h3",{dir:"auto"},entry.name+" · "+entry.version),
        dom("p",{class:"publisher"},source),
        dom("p",{dir:"ltr",class:"catalog-id"},entry.id+" · "+entry.adapter),
        dom("p",{dir:"auto"},desc),flags.length?dom("p",{class:"catalog-state"},flags.join(" · ")):null,
        !supportedInstall(pin)?muted("localUnavailable"):localTextPin(pin)?muted(localHostNote()):null,
        mismatch?muted("adapterChanged"):older?muted("olderPlugin"):drift?muted("pluginDrift"):
          selected&&!incoming&&sourceId!=="legacy"?muted("pinRetained"):null,
        dom("div",{class:"inline-actions"},remove,confirm,setup)));
    }
    replace(results,...rows,!rows.length&&!busy?muted("none"):null,
      more?action(t("morePlugins"),()=>{limit+=40;redraw();},"secondary stretch"):null);
    replace(status,busy?muted("loading"):null,...[...warnings].map(([id,message])=>
        dom("p",{class:"error"},sourceLabel(id)+" · "+message)));
    refresh.disabled=busy;
  };
  const load=async online=>{
    if(busy||!active())return;
    busy=true;redraw();
    try {
      for(const {sourceId} of sources()) {
        if(!active())return;
        try {
          const profile=await catalogRequest(online?"catalog.refresh":"catalog.read",sourceId);
          if(!active())return;
          profiles.set(sourceId,{...profile,cached:!online&&!profile.bundled});
          warnings.delete(sourceId);
        } catch(error) {
          if(!active())return;
          const prior=profiles.get(sourceId);
          if(prior&&!prior.bundled)prior.cached=true;
          warnings.set(sourceId,reason(error));
        }
      }
    } finally {busy=false;redraw();}
  };
  const refresh=action(t("refresh"),()=>load(true),"primary stretch","retry");
  search.addEventListener("input",()=>{limit=40;redraw();});
  page(t("plugins"),[muted("catalogNote"),refresh,search,
    toggle("installedOnly",false,value=>{installedOnly=value;limit=40;redraw();}),
    status,results,action(t("repositories"),()=>repositories(here),"secondary stretch","settings")],up);
  void load(false).catch(report);
}
function registryServices() {return config.services.filter(item=>item.provider==="registry");}
function registryLabel(service,mirror) {
  return [service.name,new URL(mirror?service.mirrorURL:service.baseURL).host,mirror?t("usingMirror"):""]
    .filter(Boolean).join(" · ");
}
function registryEditor(old,up) {
  const name=input(old.name||"","",{required:true,maxLength:110});
  const primary=input(old.baseURL||"","https://…/index.json",{type:"url",required:true,maxLength:1024,
    autocapitalize:"off",id:"registryURL"});
  const token=input("",old.hasKey?t("keySaved"):t("optional"),
    {type:"password",autocomplete:"new-password",maxLength:4096,id:"registryKey"});
  const mirror=input(old.mirrorURL||"","https://…/index.json",{type:"url",maxLength:1024,
    autocapitalize:"off",id:"mirrorURL"});
  const backup=input("",old.hasMirrorKey?t("keySaved"):t("optional"),
    {type:"password",autocomplete:"new-password",maxLength:4096,id:"mirrorKey"});
  const route=select(proxyOptions(),old.proxyId||"");
  let clearKey=false,clearMirrorKey=false,fallback=!!old.fallback;
  const direct=toggle("fallback",fallback,v=>fallback=v,"fallbackNote");
  direct.hidden=!route.value;
  route.addEventListener("change",()=>direct.hidden=!route.value);
  const fields=[muted("registryPrivacy"),old.id?muted("publisherChange"):null,field(t("name"),name),field(t("indexURL"),primary,t("githubIndex")),
    field(t("bearer"),token),
    old.hasKey?toggle("clearKey",false,v=>{clearKey=v;token.disabled=v;if(v)token.value="";}):null,
    field(t("mirrorURL"),mirror,t("mirrorNote")),field(t("mirrorKey"),backup),
    old.hasMirrorKey?toggle("clearMirrorKey",false,v=>{clearMirrorKey=v;backup.disabled=v;if(v)backup.value="";}):null,
    field(t("proxy"),route),direct];
  const buttons=old.id?[action(t("delete"),async()=>{
    if(!await ask(t("disconnectCatalog"),[dom("strong",{},old.name),muted("disconnectEffect")],t("delete"),t("cancel"),true))return;
    config=await rpc("service.delete",{value:{id:old.id}});
    invalidateApprovals();
    up();
  },"danger")]:[];
  const editor=form(fields,async()=>{
    validation(name.value.trim() && (!backup.value.trim() || mirror.value.trim()));
    validation(old.id || registryServices().length<12);
    config=await rpc("service.save",{value:{id:old.id||uuid(),provider:"registry",name:name.value.trim(),
      baseURL:primary.value.trim(),apiKey:token.value.trim(),clearKey,mirrorURL:mirror.value.trim(),
      mirrorKey:backup.value.trim(),clearMirrorKey,proxyId:route.value,fallback}});
    token.value=backup.value="";
    invalidateApprovals();
    up();
    notify(t("saved"));
  },buttons);
  page(t(old.id?"edit":"addRepo"),[editor],up);
}
function repositories(up) {
  const here=()=>repositories(up);
  const list=(config.publicCatalogs||[]).map(source=>dom("div",{class:"card"},dom("p",{},source.baseURL),
    action(t("delete"),async()=>{
      if(!await ask(t("disconnectCatalog"),[muted("disconnectEffect")],t("delete"),t("cancel"),true))return;
      config=await rpc("catalog.delete",{sourceId:source.sourceId,revision:config.revision||0});
      invalidateApprovals();here();
    },"danger","trash")));
  const route=select(proxyOptions(),preferences.registryProxy,async v=>{
    preferences.registryProxy=v;await savePrefs();
  });
  const custom=registryServices().map(service=>{
    const status=dom("p",{"aria-live":"polite",class:"registry-result",hidden:true});
    const check=action(t("verify"),async()=>{
      check.disabled=true;
      status.hidden=false;
      status.textContent=t("loading");
      try {
        const data=await catalogRequest("catalog.refresh",service.sourceId);
        const source=registryLabel(service,data.mirror);
        status.textContent=[t("connected"),source,...data.items.map(e=>e.name+" "+e.version)].join(" · ");
      } catch(e) {status.textContent=reason(e);}
      finally {check.disabled=false;}
    },"secondary","retry");
    return dom("div",{class:"card registry"},dom("h3",{},service.name),
      dom("p",{},service.baseURL),service.mirrorURL?dom("p",{},t("mirrorURL")+" · "+service.mirrorURL):null,
      dom("p",{},proxyName(service.proxyId)),dom("div",{class:"inline-actions"},
        action(t("edit"),()=>registryEditor(service,here),"secondary","new"),check),status);
  });
  page(t("repositories"),[heading("official"),dom("p",{},official.join(" · ")),field(t("proxy"),route),
    ...list,heading("customCatalogs"),...custom,action(t("addRepo"),()=>registryEditor({},here),"primary stretch","plus")],up);
}

// Explicit local search never sends the composer or an entire chat through
// the bridge. Keep one vault read in flight and at most one page of excerpts.
const savedSearchRequests=new Set();
function cancelSavedSearch() {
  for(const target of savedSearchRequests)rpc("cancel",{target}).catch(()=>{});
  savedSearchRequests.clear();
}
const searchableChat=chat=>chat&&!chat.private&&!chat.privateMode&&!chat.temporary&&
  !chat.calculator&&!chat.offlineDemo&&!chat.deleted;
async function findSavedMessages() {
  const query=searchTerm.trim(),owner=state,items=index.items;
  if(!query||!searchableChat(owner)||panel.open||confirmation.open||document.hidden)return;
  if(navigationBusy()){notify(t("errorBusy"));return;}
  if(exceedsBytes(query,256)||transferText(query)){notify(t("shorterSearch"));return;}
  const seen=new Set(),chats=[];
  for(const chat of items)if(searchableChat(chat)&&chat.id&&!seen.has(chat.id)) {
    chats.push(chat);seen.add(chat.id);
  }
  if(!chats.length)return;
  const status=dom("p",{role:"status"}),body=dom("section"),paging=dom("div",{class:"button-row"});
  page(t("searchSaved"),[dom("div",{class:"search-phrase",dir:"auto"},query),status,body,paging],null,"saved-search");
  const revision=panelRevision,count=items.length;
  const live=()=>{
    if(!panel.open||panelRevision!==revision)return false;
    if(state===owner&&searchableChat(owner)&&!document.hidden&&searchTerm.trim()===query&&
       index.items===items&&items.length===count)return true;
    closePanel();return false;
  };
  const pageSize=24;
  let busy=false,generation=0;
  const read=async(entry,before)=>{
    const result=await rpc("history.find",{record:"thread-"+entry.id,query,before},null,savedSearchRequests);
    if(!Array.isArray(result?.hits)||result.hits.length>3||typeof result.more!=="boolean"||
       result.hits.some(hit=>!Number.isSafeInteger(hit.position)||hit.position<0||(before!==undefined&&hit.position>=before)||
         !["assistant","user"].includes(hit.role)||typeof hit.prefix!=="string"||typeof hit.suffix!=="string"||
         typeof hit.match!=="string"||hit.match.toLowerCase()!==query.toLowerCase()))
      throw {error:"vault"};
    return result;
  };
  function reveal(entry,result,previous=false) {
    const step=generation,usable=()=>live()&&step===generation&&items.includes(entry);
    const area=dom("details",{}),first=result.hits[0];
    const mark=text=>dom("mark",{},text);
    const lead=[...first.prefix],tail=[...first.suffix];
    const heading=dom("summary",{},dom("bdi",{},entry.title||t("newChat")),
      dom("span",{dir:"auto"},lead.length>18?"…":"",lead.slice(-18).join(""),mark(first.match),
        tail.slice(0,38).join(""),tail.length>38?"…":""));
    const excerpt=hit=>dom("div",{class:"hit-text",dir:"auto"},
      dom("small",{},t(hit.role==="user"?"you":"savedReply")+" · "+t("messageNumber").replace("{n}",hit.position+1)),
      hit.prefix,mark(hit.match),hit.suffix);
    const controls=dom("div",{class:"button-row"});
    const move=(key,before)=>action(t(key),async()=>{
      if(busy||!usable()||area.parentNode!==body)return;
      busy=true;
      try {
        const older=await read(entry,before);
        if(!usable()||area.parentNode!==body)return;
        if(!older.hits.length)throw {error:"vault"};
        const next=reveal(entry,older,before!==undefined);
        next.open=true;
        area.replaceWith(next);
        next.querySelector("summary").focus();
      } catch(error) {if(usable()&&area.parentNode===body)throw error;}
      finally {busy=false;}
    });
    if(previous)controls.append(move("newestHits"));
    if(result.more)controls.append(move("olderHits",result.hits.at(-1).position));
    controls.append(action(t("openSavedChat"),async()=>{
      if(usable()&&area.parentNode===body)await openChat(entry.id);
    },"primary"));
    area.append(heading,...result.hits.map(excerpt),controls);
    return area;
  }
  async function scan(start) {
    if(busy||!live())return;
    busy=true;
    generation++;
    replace(body);replace(paging);
    const end=Math.min(chats.length,start+pageSize);
    status.textContent=t("searchDevice");
    let skipped=false;
    const groups=[];
    try {
      await pendingWrites;
      for(let i=start;i<end;i++) {
        if(!live())return;
        const entry=chats[i];
        if(!items.includes(entry)) {closePanel();return;}
        try {
          const result=await read(entry);
          if(!live())return;
          if(!items.includes(entry)){closePanel();return;}
          if(result.hits.length)groups.push(reveal(entry,result));
        } catch {skipped=true;}
      }
      if(!live())return;
      status.textContent=t("searchedPage").replace("{start}",end?start+1:0).replace("{end}",end)
        .replace("{total}",chats.length)+(skipped?" · "+t("savedSearchSkipped"):"");
      if(groups.length)body.append(...groups);
      else if(!skipped)body.append(muted("none"));
      if(start)paging.append(action(t("previousChats"),()=>scan(start-pageSize)));
      if(end<chats.length)paging.append(action(t("nextChats"),()=>scan(end),"primary"));
      panel.querySelector(".panel-body").scrollTop=0;
    } finally {busy=false;}
  }
  await scan(0);
}

let initialShare="", historyOffset=60;
function sidebar(open) {
  if (media.matches) {
    $("app").classList.toggle("open",open);
    $("scrim").hidden=!open;
    $("app").querySelector("main").inert=!!open;
  } else {
    $("app").classList.toggle("collapsed",!open);
    $("app").classList.remove("open");
    $("scrim").hidden=true;
    $("app").querySelector("main").inert=false;
  }
  if(initialized)renderControls();
}
function renderSidebar() {
  const filter=input(searchTerm,t("search"),{type:"search","aria-label":t("search")});
  filter.addEventListener("input",()=>{searchTerm=filter.value;renderHistory();});
  filter.addEventListener("keydown",safe(async e=>{
    if(e.key!=="Enter"||e.isComposing||e.keyCode===229)return;
    e.preventDefault();
    await findSavedMessages();
  }));
  const fresh=action(t("newChat"),()=>freshChat(),"side-new","new");
  if (platform.platform==="windows") fresh.append(dom("kbd",{"aria-hidden":"true"},"Ctrl N"));
  replace($("sidebar"),dom("div",{class:"side-top"},wordmark(),
      spacer(),ico(media.matches?"close":"panel",t("sidebar"),()=>sidebar(false))),
    fresh,dom("label",{class:"search"},icon("search",18),filter),
    dom("nav",{id:"history","aria-label":t("sidebar")}),
    dom("div",{class:"side-bottom"},
      action(t("memory"),()=>{sidebarIfNarrow();memories();},"side-option","memory"),
      action(t("settings"),()=>{sidebarIfNarrow();settings();},"side-option","settings")));
  renderHistory();
}
function sidebarIfNarrow() { if(media.matches)sidebar(false); }
function renderHistory() {
  if(panel.open&&panel.classList.contains("saved-search"))closePanel();
  const list=$("history");
  if(!list)return;
  const query=searchTerm.trim().toLowerCase();
  const groups={pinned:[],today:[],recent:[],earlier:[]};
  const start=new Date();start.setHours(0,0,0,0);
  for (const entry of index.items) {
    if(query && !(entry.title+" "+(entry.preview||"")).toLowerCase().includes(query)) continue;
    const key=entry.pinned?"pinned":entry.updated>=start.getTime()?"today":
      entry.updated>=start.getTime()-7*86400000?"recent":"earlier";
    groups[key].push(entry);
  }
  const rows=[];
  if(query&&searchableChat(state)&&index.items.some(searchableChat))
    rows.push(action(t("searchSaved"),findSavedMessages,"find-saved","search"));
  for(const [key,entries] of Object.entries(groups)) {
    if(!entries.length) continue;
    rows.push(dom("div",{class:"group"},t(key)));
    for(const entry of entries) rows.push(dom("div",{class:"side-row"+(entry.id===state.id?" selected":"")},
      action((parkedDrafts.has(entry.id)?t("draftBadge")+" · ":entry.offlineDemo?t("offlineDemo")+" · ":"")+
        entry.title,()=>openChat(entry.id),""),
      ico("more",t("more"),()=>chatMenu(entry))));
  }
  if(!query&&parkedDrafts.size)rows.push(dom("p",{class:"draft-note"},t("draftSession")));
  replace(list,...rows,rows.length?null:dom("p",{class:"empty"},t(query?"none":"empty")));
}
// Slice at most two UTF-16 units per scalar first, then crop by scalar.
// A cut through a supplementary character cannot reach the saved preview.
function textPrefix(value,limit) {
  return [...value.slice(0,2*limit)].slice(0,limit).join("");
}
function readableTitle(value) {
  return textPrefix(textPrefix(value,512).replace(/\s+/g," ").trim(),55)||t("newChat");
}
async function persist(thread=state) {
  if (thread.temporary||!thread.messages.length) return;
  const previous=index.items.find(x=>x.id===thread.id);
  const item={id:thread.id,title:thread.title,updated:Date.now(),pinned:previous?.pinned||false,
    preview:textPrefix(thread.messages.slice(-4).map(m=>textPrefix(m.text,250)).join(" "),800)};
  if(thread.offlineDemo)item.offlineDemo=true;
  if(thread.calculator&&thread.localOnly)return saveCalculation(thread,item);
  await writeRecord("thread-"+thread.id,thread);
  index.items=[item,...index.items.filter(x=>x.id!==thread.id)];
  index.last=thread.id;
  await saveIndex();
  if(!thread.offlineDemo&&preferences.persistent&&!index.items.some(x=>x.id===preferences.home)) {
    preferences.home=thread.id;
    await savePrefs();
  }
  renderHistory();
}
// Keep unsent text out of thread records, indexes, exports and model requests.
// Count a return trip as a swap. Never evict another chat to make room.
const parkedDrafts=new Map();
let restoredRoute=null;
function savedChat(thread) {
  return thread.messages?.length&&!thread.temporary&&!thread.private&&!thread.privateMode&&
    !thread.localOnly&&!thread.offlineDemo&&!thread.calculator&&
    index.items.some(row=>row.id===thread.id&&!row.offlineDemo&&!row.calculator);
}
function draftBytes(text,destination) {
  if(text.length>200000)return 0;
  const bytes=new TextEncoder().encode(text).length;
  let count=1,total=bytes;
  for(const [id,draft] of parkedDrafts)if(id!==destination){count++;total+=draft.bytes;}
  return count<=12&&bytes<=200000&&total<=512*1024?bytes:0;
}
// A discard decision covers only the composer the user saw. A newer
// selection or send supersedes a pending read, even if it finishes first.
let navigationRevision=0;
const navigationBusy=()=>running||listening||composingDraft||confirming||picking||transfers?.writing||savingChatNotes;
function beginNavigation() {
  const revision=++navigationRevision,thread=state,panelAtStart=panelRevision;
  const draft=$("draft").value,file=fileRevision,image=selectedImage;
  return ()=>revision===navigationRevision&&state===thread&&panelAtStart===panelRevision&&
    !navigationBusy()&&$("draft").value===draft&&fileRevision===file&&selectedImage===image;
}
async function planDeparture(current,destination) {
  if(navigationBusy()){notify(t("errorBusy"));return;}
  const discard=state.temporary&&state.messages.length>0,text=$("draft").value;
  if(!discard&&!text&&!selectedFile&&!selectedImage&&!dictationReview)return {};
  const plain=text&&!selectedFile&&!selectedImage&&!research&&!draftClips.size&&!dictationReview&&
    !pendingRecording&&savedChat(state)&&!localChat()&&!transferText(text);
  if(plain) {
    const bytes=draftBytes(text,destination),model=service();
    if(bytes)return {text,bytes,route:restoredRoute||{id:model?.id,version:routeVersion(model)}};
  }
  const note=discard?"discardNote":plain?"draftFull":"discardDraft";
  if(await ask(t(discard?"discard":"draftLost"),[muted(note)],t("yes"),t("cancel"),discard,{live:current}))return {};
}
function finishDeparture(next,leaving) {
  const incoming=parkedDrafts.get(next.id);
  if(incoming&&!savedChat(next))throw {error:"vault"};
  parkedDrafts.delete(next.id);
  if(leaving.text)parkedDrafts.set(state.id,leaving);
  switchThread(next,incoming?.text,incoming?.route);
}
function switchThread(next,draft="",route=null) {
  // Retire visible and in-flight copy receipts. Errors and other notices
  // keep their normal lifetime, including when a panel closes.
  toastRevision++;
  if(copyNotice) {
    clearTimeout(toastTimeout);
    $("toast").hidden=true;
    $("toast").textContent="";
    copyNotice=false;
  }
  clearDictation();
  if(state.id!==next.id)recentRecording=null;
  pendingRecording=null;
  draftClips.clear();
  stopSpeaking();
  toolActivity=new WeakMap();
  searchFailures=new WeakMap();
  replyBudgets=new WeakMap();
  researchRuns.clear();clearResearch();
  state=next;
  closePanel();
  sidebarIfNarrow();
  setTextFile();
  if(selectedImage)discardImage();
  historyOffset=60;
  restoredRoute=route;
  $("draft").value=draft;
  render();
}
async function freshChat(transient=false,demo=!!state.offlineDemo) {
  const current=beginNavigation(),leaving=await planDeparture(current);
  if(!leaving||!current())return;
  finishDeparture(newState(transient,demo),leaving);
  if(!narrow.matches)$("draft").focus();
}
async function startDemo() {
  if(platform.platform!=="android"||state.offlineDemo)return;
  if(navigationBusy())throw {error:"busy"};
  // Offer a new thread even with configured services. Never convert another
  // conversation, carry its history, or change its selected model.
  if(state.messages.length||selectedFile||selectedImage)return freshChat(state.temporary,true);
  switchThread(newState(state.temporary,true),$("draft").value);
}
async function endDemo() {
  if(!state.offlineDemo)return;
  const current=beginNavigation();
  if(!await planDeparture(current)||!current())return;
  const reset=index.items.some(x=>x.id===index.last&&x.offlineDemo);
  if(reset)index.last="";
  switchThread(newState());
  if(reset)await saveIndex();
}
async function openChat(id) {
  if(platform.platform==="android"&&index.items.some(item=>item.id===id&&item.calculator))return calculator(id);
  const current=beginNavigation();
  if(state.id===id){sidebarIfNarrow();closePanel();return;}
  const leaving=await planDeparture(current,id);
  if(!leaving||!current())return;
  const next=await readThread(id);
  if(!current())return;
  if(!Array.isArray(next?.messages)||!index.items.some(row=>row.id===id))throw {error:"vault"};
  finishDeparture(next,leaving);
  index.last=id;
  await saveIndex();
}
// The rendered text is one record. Keep offsets into it so an edit or
// retry cannot promote file contents to typed instructions. Never split
// on a translated label found inside the question or the file.
function attachmentParts(message,demo) {
  const start=demo?message.demoFileAt:message.fileAt;
  const end=demo?Math.max(0,start-2):message.typedEnd;
  if(!Number.isSafeInteger(start)||!Number.isSafeInteger(end)||end<0||start<end||
     start>=message.text.length)return null;
  const prefix=end?"\n\n":"",separator=message.text.slice(end,start);
  if(demo?separator!==prefix:!lexicon.attachment.some(label=>separator===prefix+label+"\n\n"))return null;
  return {draft:message.text.slice(0,end),file:message.text.slice(start)};
}
async function branch(position,edit=false,send=false) {
  if(navigationBusy())throw {error:"busy"};
  const current=beginNavigation(),source=state,edited=source.messages[position];
  if(!edited||edit&&edited.role!=="user")return;
  const attached=edit&&edited.hasAttachment;
  const parts=attached?attachmentParts(edited,source.offlineDemo):null;
  // Older routed records have no reliable split point. Keep the original
  // conversation and current draft intact instead of guessing what to send.
  if(attached&&!parts){notify(t("textReattach"));return;}
  if(transferText(parts?.file)){notify(t("transferWrongPicker"));return;}
  if(($("draft").value.trim()||selectedFile||selectedImage)&&
     !await ask(t("draftLost"),[],t("yes"),t("cancel"),false,{live:current}))return;
  if(!current())return;
  if(send&&source.localOnly&&!source.offlineDemo&&!service()?.localOnly)throw {error:"local_conversation"};
  const copy=newState(source.temporary,source.offlineDemo);
  if(source.localOnly)copy.localOnly=true;
  if(source.historyRoute)copy.historyRoute=source.historyRoute;
  // A retry of the first message has no saved rows yet. It still inherits
  // this device's exclusions before the very first preflight.
  if(permitsNotes(source)) {
    const excluded=chatExclusions(source);
    if(!excluded)throw {error:"vault"};
    if(excluded.size)copy.excludedNoteIds=[...excluded];
  }
  copy.messages=source.messages.slice(0,edit?position:position+1);
  // A branch inherits the source exclusion, never the private binding
  // or a reference to its parent's correction. Retain coarse note history.
  if(corrections(source).length||copy.messages.some(m=>m.initialContext?.notes?.some?.(n=>localNoteId(n?.id))))
    copy.messages=copy.messages.map(m=>{
      if(!m.initialContext?.notes?.some?.(n=>localNoteId(n?.id)))return m;
      const {initialContext,...visible}=m;
      return visible;
    });
  if(copy.excludedNoteIds&&!copy.messages.length)unsentNoteBranches.add(copy);
  if(copy.messages.length)copy.title=readableTitle(copy.messages[0].text);
  copy.branch=source.temporary?null:{id:source.id,position};
  switchThread(copy,parts?parts.draft:edit?edited.text:"");
  if(parts){setTextFile(parts.file);renderControls();}
  const active=beginNavigation();
  await persist(copy);
  if(!active())return;
  if(edit&&edited.photo)notify(t("imageReattach"));
  else if(send)await sendMessage();
  else $("draft").focus();
}
function markdown(thread) {
  return "# "+thread.title+"\n\n"+thread.messages.map(m=>"## "+(m.role==="user"?t("you"):m.model||"Vey")+
    "\n\n"+qualifiedText(m)+(m.failure?"\n\n["+reason(m.failure)+"]":"")).join("\n\n");
}
// A failed index write leaves the chat (and any in-memory draft) reachable.
// Concurrent saves of other chats keep their own order and selection.
async function removeChatIndex(id) {
  const slot=index.items.findIndex(row=>row.id===id),previous=index.items[slot],last=index.last===id;
  if(previous)index.items.splice(slot,1);
  if(last)index.last="";
  try {await saveIndex();}
  catch(error) {
    if(previous&&!index.items.some(row=>row.id===id))index.items.splice(slot,0,previous);
    if(last&&!index.last)index.last=id;
    renderHistory();
    throw error;
  }
  parkedDrafts.delete(id);
}
function chatMenu(entry) {
  const owner=state,scope=owner.temporary,{id,title}=entry,current=id===owner.id;
  const temporary=!!entry.temporary;
  const here=()=>chatMenu(entry);
  const options=[];
  // Only the latest choice in this particular menu owns a pending read.
  // A late native result must not close or notify a replacement panel.
  let choice=0;
  const withText=async op=>{
    const ticket=++choice;
    const live=()=>ticket===choice&&panel.open&&revision===panelRevision&&state===owner&&
      owner.temporary===scope&&entry.id===id&&entry.title===title&&(current?owner.id===id:index.items.includes(entry));
    if(!live())return;
    let thread;
    try {thread=current?owner:await readThread(id);}
    catch(error) {if(live())throw error;return;}
    if(!live()||(thread&&(thread.title!==title||!!thread.temporary!==temporary)))return;
    if(!await shareVisible(thread,op,live)||!live())return;
    if(op==="export")notify(t("exported"));
    closePanel();
  };
  if(!temporary) {
    options.push(item("new",t("rename"),()=>{
      const name=input(entry.title,"",{maxLength:150,required:true});
      page(t("rename"),[form([field(t("title"),name)],async()=>{
        if ((running||savingChatNotes)&&current)throw {error:"busy"};
        const thread=current?state:await readThread(entry.id);
        if(!thread)throw {error:"vault"};
        validation(name.value.trim());
        thread.title=name.value.trim();
        await persist(thread);
        closePanel();renderControls();
      })],here);
    }),item("pin",t(entry.pinned?"unpin":"pin"),async()=>{
      choice++;
      const saved=index.items.find(x=>x.id===entry.id);
      if(saved) saved.pinned=!saved.pinned;
      await saveIndex();closePanel();renderHistory();
    }));
  }
  if(platform.platform==="android") options.push(item("share",t("share"),()=>withText("share")));
  options.push(item("download",t("export"),()=>withText("export")));
  if (!temporary) options.push(item("trash",t("delete"),async()=>{
    if(current&&navigationBusy())throw {error:"busy"};
    const ticket=++choice,unchanged=beginNavigation();
    const live=()=>panel.open&&panelRevision===revision&&ticket===choice&&state===owner&&
      (current?unchanged():index.items.includes(entry));
    const text=$("draft").value;
    const draft=current?text||selectedFile||selectedImage||dictationReview:parkedDrafts.has(id);
    if(!await ask(title,[muted(draft?"deleteDraft":"deleteNote")],t("delete"),t("cancel"),true,{live})||!live())return;
    invalidateApprovals();
    await removeChatIndex(id);
    if(current&&state===owner) {
      const next=newState(false,!!owner.offlineDemo),retain=text!==$("draft").value;
      if(retain&&owner.localOnly)next.localOnly=true;
      switchThread(next,retain?$("draft").value:"",retain?restoredRoute:null);
    } else {if(panelRevision===revision)closePanel();renderHistory();}
    await recordRPC("erase",{record:"thread-"+entry.id});
  },"",false,"danger"));
  page(title,[group(...options)]);
  const revision=panelRevision;
}

// A calculator owns its own transcript in the panel. Never swap the active
// chat, borrow the composer, or include its draft, attachments or context.
function operands(raw) {
  const text=raw.replace(/[０-９＋－＊／．]/gu,c=>String.fromCharCode(c.charCodeAt(0)-0xfee0)).replace(/−/gu,"-");
  const pair=text.length<=96&&/^([+-]?(?:\d+(?:\.\d*)?|\.\d+))\s*([+\-*/×÷xX])\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+))$/u.exec(text);
  if(!pair)throw {error:"calculator_format"};
  const operation=({"+":"add","-":"subtract","*":"multiply","×":"multiply",x:"multiply",X:"multiply",
    "/":"divide","÷":"divide"})[pair[2]];
  const number=s=>{
    if(s.replace(/\D/g,"").replace(/^0+/,"").length>15)throw {error:"calculator_range"};
    return Number(s);
  };
  return {a:number(pair[1]),b:number(pair[3]),operation};
}

// Keep the last active chat and startup preference unchanged. Publish the
// index only after both encrypted records succeed, and undo a failed insert.
function saveCalculation(thread,item) {
  const task=pendingWrites.then(async()=>{
    const record="thread-"+thread.id;
    const next={...index,items:[{...item,calculator:true},...index.items.filter(x=>x.id!==thread.id)]};
    if(exceedsBytes(JSON.stringify(next),recordLimit)||exceedsBytes(JSON.stringify(thread),recordLimit))
      throw {error:"context_record"};
    const prior=await recordRPC("read",{record});
    if(prior&&(!prior.calculator||!prior.localOnly||prior.id!==thread.id))throw {error:"vault"};
    await recordRPC("write",{record,value:thread});
    try {await recordRPC("write",{record:"index",value:next});}
    catch(e) {
      if(prior)await recordRPC("write",{record,value:prior});
      else await rpc("erase",{record});
      throw e;
    }
    index=next;
    renderHistory();
  });
  pendingWrites=task.catch(()=>{});
  return task;
}

async function calculator(id="") {
  if(platform.platform!=="android"||navigationBusy())throw {error:"busy"};
  const source=state,current=beginNavigation();
  const fresh=()=>({...newState(!!source.temporary),calculator:true,localOnly:true});
  let thread=fresh(),limit=60,busy=false;
  if(id) {
    const saved=await readRecord("thread-"+id);
    if(!current())return;
    if(!saved?.calculator||!saved.localOnly||saved.id!==id||!Array.isArray(saved.messages))throw {error:"vault"};
    // Opening a saved calculation from temporary mode makes a private copy.
    thread=source.temporary?{...thread,title:saved.title,messages:saved.messages}:saved;
    sidebarIfNarrow();
  }
  const box=input("","18 × 24",{type:"text",dir:"ltr",autocapitalize:"off",enterKeyHint:"done"});
  const log=dom("section",{class:"calculator-log",role:"log","aria-live":"polite"});
  const live=()=>panel.open&&revision===panelRevision;
  async function commit(next) {
    if(!live())return;
    if(next.temporary&&exceedsBytes(JSON.stringify(next),recordLimit))throw {error:"context_record"};
    await persist(next);
    if(!live())return;
    thread=next;
    draw();
  }
  async function fork(position) {
    if(busy||!live())return;
    busy=true;
    try {
      const copy=fresh();
      copy.messages=thread.messages.slice(0,position+1);
      copy.title=readableTitle(t("calculatorBranch")+" · "+copy.messages[position-1].text);
      if(!copy.temporary)copy.branch={id:thread.id,position};
      await commit(copy);
      if(live()){notify(t("calculatorBranch"));box.focus();}
    } finally {busy=false;}
  }
  function draw(older=false) {
    const first=Math.max(0,thread.messages.length-limit),height=log.scrollHeight;
    const rows=thread.messages.slice(first).map((message,i)=>{
      const user=message.role==="user";
      return dom("article",{class:"turn "+(user?"user":"assistant")},
        user?null:dom("div",{class:"turn-label"},icon("calculator",16),t("local")),
        dom("div",{class:"prose",dir:"ltr"},message.text),
        user?null:dom("div",{class:"turn-actions"},
          ico("copy",t("copy"),()=>copy(message.text)),
          ico("branch",t("branch"),()=>fork(first+i))));
    });
    if(first)rows.unshift(action(t("loadOlder"),()=>{limit+=60;draw(true);},"secondary"));
    replace(log,...rows);
    log.hidden=!rows.length;
    log.scrollTop=older?log.scrollHeight-height:log.scrollHeight;
  }
  const keys=["+","−","×","÷"].map(symbol=>action(symbol,()=>{
    if(busy)return;
    const start=box.selectionStart??box.value.length,end=box.selectionEnd??start;
    box.value=box.value.slice(0,start)+symbol+box.value.slice(end);
    box.focus();box.setSelectionRange?.(start+1,start+1);
  },"secondary"));
  const editor=form([field(t("calculatorExpression"),box)],async()=>{
    if(busy||!live())return;
    const text=box.value.trim(),args=operands(text);
    busy=true;
    box.readOnly=true;
    try {
      const value=await rpc("calculate",args);
      if(!Number.isFinite(value)||(Number.isInteger(value)&&!Number.isSafeInteger(value)))throw {error:"calculator_range"};
      const result=String(Number.isInteger(value)?value:Number(value.toPrecision(15)));
      const pair=[{role:"user",text},{role:"assistant",text:result,model:t("calculator")}];
      await commit({...thread,title:thread.title||readableTitle(t("calculator")+" · "+text),
        messages:[...thread.messages,...pair]});
      if(live())box.value="";
    } finally {
      busy=false;
      box.readOnly=false;
      if(live())box.focus();
    }
  },keys,t("calculate"));
  page(t("calculator"),[muted("calculatorNote"),thread.temporary?muted("privateNote"):null,log,editor],null,"calculator");
  const revision=panelRevision;
  draw();
  box.focus();
}

function renderControls() {
  if(!initialized)return;
  if(textPrompt&&!textPrompt.live())textPrompt.cancel?.();
  if(recordingView&&(!ordinaryAudio()||recordingView.thread!==state))hideRecordings();
  if(!archiveAudio()||pendingRecording&&pendingRecording.thread!==state) {
    pendingRecording=null;
    draftClips.clear();
  }
  if(recentRecording&&(recentRecording.thread!==state.id||!archiveAudio()))recentRecording=null;
  if((listening||dictationReview)&&(localChat()||listening?.archive&&(!archiveAudio()||listening.thread!==state)))
    clearDictation();
  if(speaking&&(localChat()||platform.speech===false||speaking.thread!==state.id))stopSpeaking();
  const blank=!state.messages.length;
  const demo=!!state.offlineDemo;
  const active=demo?null:running?.destination||service();
  const options=chatCapabilities();
  const latest=$("latest");
  latest.title=t("latestMessage");
  latest.setAttribute("aria-label",latest.title);
  const selected=index.items.find(x=>x.id===state.id)||state;
  document.querySelector("main").classList.toggle("blank",blank);
  const menu=ico(media.matches?"menu":"panel",t("sidebar"),()=>sidebar(true),"expand");
  const barTitle=blank ? (media.matches || $("app").classList.contains("collapsed")?wordmark():null):
    dom("button",{type:"button",class:"heading",onclick:()=>chatMenu(selected)},label(state.title),icon("down",15));
  const right=dom("div",{class:"header-actions"});
  if(blank) right.append(ico("temporary",t(state.temporary?"normal":"temporary"),
    ()=>freshChat(!state.temporary),state.temporary?"current":""));
  else right.append(ico("more",t("more"),()=>chatMenu(selected)));
  if(!blank || media.matches)right.append(ico("new",t("newChat"),()=>freshChat()));
  if(!media.matches && $("app").classList.contains("collapsed"))right.append(ico("settings",t("settings"),settings));
  const stopReading=dom("button",{type:"button",class:"stop-reading",hidden:!speaking,
    title:t("stopSpeaking"),"aria-label":t("stopSpeaking"),onclick:stopSpeaking},
    dom("span",{},icon("talk",16),dom("span",{class:"full"},t("stopSpeaking")),dom("span",{class:"short"},t("stop"))));
  replace($("bar"),menu,barTitle,spacer(),stopReading,right);
  const welcome=$("welcome");
  if(blank&&demo)replace(welcome,dom("h1",{},t("offlineDemo")),muted("demoIntro"),
    state.temporary?muted("privateNote"):null,
    action(t("demoExample"),()=>paste(t("demoExampleText")),"secondary","new"));
  else if(blank) replace(welcome,dom("h1",{},t(state.temporary?"temporary":"greeting")),
    (!active || state.temporary)?muted(state.temporary?"privateNote":"setupNote"):null);
  else replace(welcome);
  if(blank&&platform.platform==="android")
    welcome.append(dom("div",{class:"offline-actions"},
      !demo?action(t("startDemo"),startDemo,"control demo-entry","new"):null,
      action(t("calculator"),()=>calculator(),"control calculator-entry","calculator")));
  const modes=[];
  const chip=(name,sym,fn)=>dom("button",{type:"button",class:"control",onclick:safe(fn)},icon(sym,15),
    label(name),icon("close",13));
  if(research) {
    const worker=currentWorkerMode();
    const title=t("researchPlan")+" · "+(researchTopics.length||t("auto"))+(worker==="standard"?"":" · "+t(workerLabels[worker]));
    modes.push(action(title,editResearch,"control","sliders"),
      chip(t("research"),"research",()=>{clearResearch();renderControls();}));
  }
  if(localChat())modes.push(dom("span",{class:"control local-tag"},icon("shield",15),t(demo?"offlineDemo":"local")));
  if(!research&&!running?.review&&(options.mcp||options.search||options.reader)) {
    // Report available routes. Only an explicit change in Manage tools can
    // persist a new choice. Opening the summary never runs a discovery.
    const labels=[options.search&&t("webSearch"),options.reader&&t("sourceReader"),options.mcp&&"MCP"]
      .filter(Boolean).join(" · ");
    modes.push(dom("button",{type:"button",class:"source-summary",title:t("viewSources"),
      "aria-label":t("viewSources")+" · "+labels,"aria-haspopup":"dialog",onclick:safe(()=>chatTools())},
      dom("span",{class:"available"},t("availableSources")),label(labels),icon("right",14)));
  }
  if(!blank&&state.temporary)modes.push(dom("span",{class:"control"},icon("temporary"),t("temporary")));
  if(androidArchive()&&archiveAudio()&&!listening&&!running)
    modes.push(dom("span",{class:"archive-label"},icon("mic",14),t("archiveLabel")));
  if(recentRecording&&!listening&&!running) {
    const current=recentRecording;
    modes.push(action(t("archiveRecent"),()=>{
      if(recentRecording===current&&current.thread===state.id)return openRecordings(null);
    },"control","mic"),ico("close",t("archiveHide"),()=>{
      if(recentRecording===current){recentRecording=pendingRecording=null;renderControls();}
    }));
  }
  replace($("modes"),...modes);
  $("attachment").hidden=!selectedFile&&!selectedImage&&!picking;
  replace($("attachment"),selectedFile?fileControls():null);
  if(selectedImage)$("attachment").append(photoPreview(selectedImage,true));
  if(picking)$("attachment").append(muted("loading"));
  const draft=$("draft");
  draft.placeholder=t(demo?"demoInput":"message");
  draft.setAttribute("aria-label",t(demo?"demoInput":"message"));
  const sustained=sustainedFor(service());
  const depthButton=action(t(preferences.depth),()=>depth(),"control depth"+
    (preferences.depth!=="auto"||sustained?" current":"")+(sustained?" sustained-active":""),
    sustained?"timer":"depth");
  if(sustained)depthButton.append(dom("span",{class:"token-limit"},sustainedTotal()));
  depthButton.title=[t("depth"),t(preferences.depth),...(sustained?[t("sustained"),sustainedSummary()]:[])].join(" · ");
  depthButton.setAttribute("aria-label",depthButton.title);
  depthButton.setAttribute("aria-haspopup","dialog");
  const toolButton=options.any?action(t("tools"),()=>chatTools(),"control chat-tools","toolbox"):null;
  if(toolButton) {
    toolButton.title=t("chatTools");
    toolButton.setAttribute("aria-label",t("chatTools"));
    toolButton.setAttribute("aria-haspopup","dialog");
  }
  const modelButton=action(active?active.name:t("setup"),selectModel,"control model"+(!active?" setup":""));
  modelButton.title=active?active.model:t("setup");
  modelButton.append(icon("down",14));
  const send=ico(running?"stop":"arrow",t(running?"stop":"send"),()=>running?stopRunning():sendMessage(),"send");
  send.id="send";
  const owner=listening,micThread=state;
  const mic=ico(listening?"stop":"mic",t(listening?"stop":archiveAudio()?"archiveMic":ordinaryAudio()?"clipSystem":"dictate"),
    ()=>{
      if(owner!==listening||state!==micThread)return;
      return owner?stopListening(false):startListening();
    },listening?"current":"");
  mic.disabled=!!running||!!listening?.finishing||!!(listening?.android&&listening.held);
  const extra=$("footnote");
  if(demo) {
    replace($("actions"),ico("plus",t("more"),addMenu,"outline"),ico("attach",t("attach"),attach),
      spacer(),action(t("endDemo"),endDemo,"control"),send);
    replace(extra,muted("demoSummary"));
    autoSize();
    return;
  }
  replace($("actions"),ico("plus",t("more"),addMenu,"outline"),depthButton,toolButton,spacer(),modelButton,
    canDictate()&&!localChat()?mic:null,send);
  if(blank && !active) replace(extra,action(t("services"),()=>services(null),"","settings"),"·",
    action(t("appearance"),()=>appearance(null),"","palette"));
  else if(blank)replace(extra,
    action(t("attach"),attach,"control","attach"),options.ready&&!selectedImage&&!research?
      action(t("research"),chooseResearch,"control","research"):null);
  else replace(extra);
  if(state.localOnly&&!active?.localOnly)extra.append(muted("localConversation"));
  if(active)extra.append(dom("button",{type:"button",class:"destination",title:t("sendPrivacy"),
      onclick:()=>privacy(null)},icon("shield",13),label(recipient(active)+" · "+proxyName(active.proxyId))));
  autoSize();
}
function render() {
  renderSidebar();
  renderControls();
  renderMessages();
}
async function copy(text,live=()=>true) {
  const revision=toastRevision;
  await rpc("copy",{text});
  if(!live())return false;
  if(revision===toastRevision)notify(t("copied"),"copy");
  return true;
}
// Protect code and link destinations before looking for paired emphasis.
// A pending delimiter is plain text until a same-line closer proves otherwise.
const inlineTokens=/\\[\\*~|\x60\[\]]|\x60\x60[^\n]{1,1024}?\x60\x60|\x60[^\x60\n]{1,1024}\x60|\[[^\]\n]{1,250}\]\(https:\/\/[^\s)\n]{1,2048}\)|\*{2,}|[|\x60\n]/g;
// Disambiguate x**2 + y**2 and 2**n from an emphasized quantity
// (今年**2026**年) or a closing label followed by an amount (**Total**2).
const quantity=/^[+\-−]?\.?\p{Nd}/u;
function power(text,index,open) {
  const left=text[index-1]||"",right=text.slice(index+2,index+6);
  const digit=/^\p{Nd}$/u.test(left);
  if(digit&&/^\p{Nd}/u.test(right))return true;
  if(open)return false;
  if(digit&&/^[a-z]/i.test(right))return true;
  if(!/^[\p{L}\p{Nd}_)\]]$/u.test(left)||!quantity.test(right))return false;
  const rest=text.slice(index+2,index+264);
  const close=rest.search(/[*\x60\r\n]/);
  return close<1||!rest.startsWith("**",close)||/[\s,，。;；:：、!?！？]/.test(rest[close-1])||
    quantity.test(rest.slice(close+2));
}
// Mark at most one unchanged literal, never a delimiter or URL. The
// original text node can then move into <strong> without losing its index.
function inlineLiteral(text,start,end,point) {
  const value=text.slice(start,end);
  if(!point||point.from<start||point.from+point.length>end)return value;
  point.start=point.from-start;
  point.node=document.createTextNode(value);
  return point.node;
}
function linked(text,point=null) {
  const parts=[];
  let start=0,open=null;
  for(const {0:part,index} of text.matchAll(inlineTokens)) {
    if(part==="|"||part==="\x60")continue;
    if(parts.length>4096)return dom("span",{},text);
    if(index>start)parts.push(inlineLiteral(text,start,index,point));
    start=index+part.length;
    if(part[0]==="\\")parts.push(part[1]);
    else if(part[0]==="[") {
      const pos=part.indexOf("]("),address=part.slice(pos+2,-1);
      parts.push(dom("button",{class:"link",type:"button",title:t("copyLink")+" · "+address,
        onclick:safe(()=>copy(address))},part.slice(1,pos)));
    } else if(part[0]==="\x60") {
      const edge=part[1]==="\x60"?2:1;
      parts.push(dom("code",{},part.slice(edge,-edge)));
    } else if(part==="**"&&!power(text,index,open)) {
      if(open&&index-open.start<=4096&&!/\s/.test(text[index-1])) {
        const content=parts.splice(open.position);
        parts.push(dom("strong",{},content.slice(1)));
        open=null;
      } else {
        open=start<text.length&&!/\s/.test(text[start])?{position:parts.length,start}:null;
        parts.push(part);
      }
    } else {
      if(part==="\n")open=null;
      parts.push(part);
    }
  }
  if(start<text.length)parts.push(inlineLiteral(text,start,text.length,point));
  return dom("span",{},parts);
}
// Only bare separators count. A literal pipe in a code sample or an escaped
// label must not split a cell or make the next column appear bold.
function tableFields(line) {
  if(!line||line.length>8192||!line.includes("|"))return null;
  const row=[],text=line.trim();
  let start=0;
  for(const {0:part,index} of text.matchAll(inlineTokens)) {
    if(part==="\x60")return null;
    if(part!=="|")continue;
    if(index)row.push(text.slice(start,index).trim());
    if(row.length>16)return null;
    start=index+1;
  }
  if(start<text.length)row.push(text.slice(start).trim());
  if(row.length===1)return text.startsWith("|")&&start===text.length?row:null;
  return row.length>=2&&row.length<=16?row:null;
}
// A column keeps its type when filtered. Parse dates without local time,
// and keep decimal digits intact even beyond the exact range of Number.
function tableDate(text) {
  if(!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(text))return false;
  const [year,month,day]=text.split("-").map(Number);
  const leap=year%4===0&&(year%100!==0||year%400===0);
  return year>0&&day>0&&day<=[0,31,leap?29:28,31,30,31,30,31,31,30,31,30,31][month];
}
const tableNumber=/^-?(0|[1-9][0-9]*)(\.[0-9]+)?$/;
function fitTableValue(value) {
  const plain=typeof value==="string",text=plain?value:value.textContent;
  if(text.length<6||(!tableNumber.test(text)&&!tableDate(text)))return value;
  const span=plain?dom("span",{},text):value;
  span.className="table-value";
  return span;
}
function tableDecimal(text) {
  const [whole,fraction=""]=text.replace(/^-/,"").split(".");
  let end=fraction.length;
  while(end&&fraction[end-1]==="0")end--;
  return {negative:text[0]==="-"&&(whole!=="0"||end>0),length:whole.length,digits:whole+fraction.slice(0,end)};
}
function scalarOrder(a,b) {
  for(let i=0;i<a.length&&i<b.length;) {
    const left=a.codePointAt(i),right=b.codePointAt(i);
    if(left!==right)return left-right;
    i+=left>65535?2:1;
  }
  return a.length-b.length;
}
function decimalOrder(a,b) {
  if(a.negative!==b.negative)return a.negative?-1:1;
  return (a.negative?-1:1)*(a.length-b.length||scalarOrder(a.digits,b.digits));
}
function tableIndex(rows) {
  const kinds=rows[0].map((_,column)=>{
    const values=rows.map(row=>row[column]).filter(Boolean);
    if(!values.length)return "text";
    if(values.every(v=>tableNumber.test(v)))return "number";
    return values.every(tableDate)?"date":"text";
  });
  const data=rows.map((row,index)=>({index,terms:row.map(v=>v.toLowerCase()),
    keys:row.map((v,i)=>!v?null:kinds[i]==="number"?tableDecimal(v):v)}));
  function order(column,descending,query) {
    const needle=query.trim().toLowerCase();
    const visible=data.filter(row=>!needle||row.terms.some(v=>v.includes(needle)));
    const compare=kinds[column]==="number"?decimalOrder:scalarOrder;
    if(kinds[column])visible.sort((left,right)=>{
      const a=left.keys[column],b=right.keys[column];
      const delta=a===null||b===null?(a===null)-(b===null):(descending?-1:1)*compare(a,b);
      return delta||left.index-right.index;
    });
    return visible.map(row=>row.index);
  }
  return {kinds,order};
}
// Read only the already rendered labels on demand. The original table,
// including its links and reading order, stays attached to the reply.
function showReplyTable(table) {
  const [head,...rows]=Array.from(table.children).flatMap(section=>
    Array.from(section.children,row=>Array.from(row.children,cell=>cell.textContent)));
  const {kinds,order}=tableIndex(rows);
  const filter=input("",t("tableFilter"),{type:"search",class:"text-field","aria-label":t("tableFilter")});
  const labels=head.map((v,i)=>v||t("tableColumn").replace("{n}",i+1));
  const column=select([["-1",t("tableOriginal")],...labels.map((v,i)=>[String(i),(i+1)+" · "+textPrefix(v,80)])],
    "-1",chooseColumn);
  const direction=select([["up",t("tableAscending")],["down",t("tableDescending")]],"up",draw);
  column.setAttribute("aria-label",t("tableSortBy"));
  direction.setAttribute("aria-label",t("tableDirection"));
  const reset=action(t("tableReset"),()=>chooseColumn("-1"),"table-reset");
  const status=dom("span",{role:"status"}),empty=muted("none");
  const headers=labels.map((v,i)=>dom("th",{scope:"col","data-kind":kinds[i]},dom("span",{dir:"auto"},v)));
  const body=dom("tbody"),lines=rows.map(row=>dom("tr",{},row.map((v,i)=>
    dom("td",{dir:"auto","data-kind":kinds[i]},kinds[i]==="date"?v:fitTableValue(v)))));
  const viewport=dom("div",{class:"table-scroll",tabIndex:0,role:"region","aria-label":t("viewTable")},
    dom("table",{},dom("thead",{},dom("tr",{},headers)),body),empty);
  function chooseColumn(value) {
    column.value=value;
    direction.value="up";
    draw();
    // Reveal a distant column without scrolling the underlying conversation.
    if(Number(value)<=0)viewport.scrollLeft=0;
    else if(viewport.clientWidth) {
      const left=headers[0].getBoundingClientRect().right,target=headers[value].getBoundingClientRect();
      if(target.left<left||target.right>viewport.getBoundingClientRect().right)
        viewport.scrollLeft+=target.left-left;
    }
  }
  function draw() {
    const key=Number(column.value),down=direction.value==="down";
    const visible=order(key,down,filter.value);
    direction.disabled=reset.hidden=key<0;
    headers.forEach((th,i)=>th.setAttribute("aria-sort",i!==key?"none":down?"descending":"ascending"));
    const label={number:"tableNumbers",date:"tableDates",text:"tableText"}[kinds[key]];
    status.textContent=t("tableRows").replace("{rows}",visible.length+" / "+rows.length)+(label?" · "+t(label):"");
    empty.hidden=!!visible.length;
    replace(body,...visible.map(i=>lines[i]));
    viewport.scrollTop=0;
    if(!visible.length)viewport.scrollLeft=0;
  }
  filter.addEventListener("input",draw);
  draw();
  page(t("viewTable"),[dom("div",{class:"table-tools"},filter,column,direction),
    dom("div",{class:"table-summary"},status,reset),viewport],null,"reply-table-view");
}
function markdownView(text,live=null,point=null) {
  const plain=()=>dom("div",{class:"prose"},dom("p",{},text));
  if(text.length>180000)return plain();
  const lines=text.split(/\r\n?|\n/);
  if(lines.length>8192)return plain();
  const root=dom("div",{class:"prose"});
  // Only the settling reply supplies a point. Resolve its exact source
  // line while the parser still knows which block owns it.
  const inline=(value,line,count=1,indent=0)=>{
    if(!point||point.line<line||point.line>=line+count)return linked(value);
    if(point.rich)return projectedLine(linked(value),point);
    if(!lines[point.line].startsWith(point.visible)||point.column<indent)return linked(value);
    point.from=point.column-indent;
    for(let i=line;i<point.line;i++)point.from+=lines[i].length+1;
    return linked(value,point);
  };
  const marker=/^( *)(?:(0|[1-9]\d{0,8})\.|[-*+])[ \t]+/;
  // A bare amount or arithmetic continuation needs its sign, including
  // immediately after a real list. Items with a description remain bullets.
  const amount=/^\s*[-*+]\s+(?:\p{Sc}\s*)?[.,]?\p{Nd}[\p{Nd}\p{Sc}.,%+\-*/×÷=()\s]*$/u;
  const listMarker=line=>amount.test(line)?null:marker.exec(line);
  // Keep each list inside its parent item. Count nesting levels, not
  // columns, since a two-space indent can be followed by a four-space one.
  const appendItem=(stack,match,line)=>{
    const [,spaces,number]=match,kind=number===undefined?"ul":"ol";
    const indent=spaces.length;
    while(stack.length&&stack.at(-1).indent>indent)stack.pop();
    let level=stack.at(-1);
    if(level?.indent===indent&&level.kind!==kind) {
      stack.pop();
      level=stack.at(-1);
    }
    if(!level||indent>level.indent) {
      if(level&&(stack.length>=3||indent-level.indent>4)) {
        level.item.append(dom("span",{class:"list-literal"},match.input.trimStart()));
        return;
      }
      const list=dom(kind);
      (level?.item||root).append(list);
      level={indent,kind,list,digits:0};
      stack.push(level);
    }
    if(number&&number.length>level.digits) {
      level.digits=number.length;
      if(level.digits>2)level.list.className=level.digits>4?"long-markers":"wide-markers";
    }
    level.item=dom("li",number===undefined?{}:{value:Number(number)},
      inline(match.input.slice(match[0].length),line,1,match[0].length));
    level.list.append(level.item);
  };
  let paragraph=[],firstLine=0,remainingCells=256;
  const flush=()=>{
    if(paragraph.length)root.append(dom("p",{},inline(paragraph.join("\n"),firstLine,paragraph.length)));
    paragraph=[];
  };
  for(let i=0; i<lines.length;) {
    const line=lines[i++];
    if(!line.trim()) {flush();continue;}
    const fence=/^ {0,3}(\x60{3,}|~{3,})(.*)$/.exec(line);
    if(fence&&!(fence[1][0]==="\x60"&&fence[2].includes("\x60"))) {
      flush();
      const code=[];
      while(i<lines.length) {
        const next=lines[i++],end=/^ {0,3}(\x60+|~+)\s*$/.exec(next);
        if(end&&end[1].startsWith(fence[1]))break;
        code.push(next);
      }
      const snippet=code.join("\n");
      root.append(dom("div",{class:"code"},
        dom("header",{},label(fence[2].trim()),ico("copy",t("copy"),()=>copy(snippet))),
        dom("pre",{},dom("code",{},snippet))));
      continue;
    }
    if(line.includes("|")&&lines[i]?.includes("---")) {
      const head=tableFields(line),rules=tableFields(lines[i]);
      if(head?.some(Boolean)&&rules?.length===head.length&&rules.every(v=>/^:?-{3,}:?$/.test(v))) {
        const rows=[];
        while(i+1+rows.length<lines.length) {
          const row=tableFields(lines[i+1+rows.length]);
          if(row?.length!==head.length)break;
          if((rows.length+2)*head.length>remainingCells)return plain();
          rows.push(row);
        }
        if(rows.length) {
          flush();
          remainingCells-=(rows.length+1)*head.length;
          i+=rows.length+1;
          const tr=(row,tag)=>dom("tr",{},row.map((value,j)=>dom(tag,{
            class:rules[j].endsWith(":")?(rules[j][0]===":"?"center":"end"):""
          },live&&tag==="td"?fitTableValue(linked(value)):linked(value))));
          const table=dom("table",{},dom("thead",{},tr(head,"th")),dom("tbody",{},rows.map(row=>tr(row,"td"))));
          const view=live&&rows.length>1?dom("button",{type:"button",class:"context-button table-open",
            "aria-haspopup":"dialog",onclick:safe(()=>{
              if(live()&&!listening&&!document.hidden&&!panel.open&&!confirmation.open)showReplyTable(table);
            })},icon("sliders",15),t("viewTable")):null;
          root.append(dom("div",{class:"table"},table,view));
          continue;
        }
      }
    }
    const heading=/^ {0,3}(#{1,6})[ \t]+(.+)$/.exec(line);
    if(heading) {
      flush();
      // Strip only a separated closing hash sequence. Keep C# and #tags.
      const title=heading[2].trim().replace(/[ \t]+#+$/,"").trimEnd();
      root.append(dom(title?(heading[1].length>=3?"h3":"h2"):"p",{},
        inline(title||line,i-1,1,title?line.length-heading[2].trimStart().length:0)));
      continue;
    }
    // A greater-than sign can express a comparison. Keep numeric
    // thresholds, currency, nested markers and unspaced operators literal.
    if(/^ {0,3}>[ \t]+$/.test(line)) {flush();continue;}
    const quote=/^ {0,3}>[ \t]+(\S.*)$/.exec(line)?.[1];
    if(quote&&!/^[>=+\-−.,#\p{Sc}]/u.test(quote)&&
       (!/^\p{N}/u.test(quote)||/^\d{4} *年.*[。！？]/.test(quote))) {
      flush();
      root.append(dom("blockquote",{},inline(quote,i-1,1,line.length-quote.length)));
      continue;
    }
    const first=listMarker(line);
    if(first&&first[1].length<=3) {
      flush();
      const stack=[];
      appendItem(stack,first,i-1);
      while(i<lines.length) {
        const gap=!lines[i].trim();
        const next=listMarker(lines[i+(gap?1:0)]||"");
        if(!next||(gap&&next[1].length<=stack[0].indent))break;
        i+=gap?2:1;
        appendItem(stack,next,i-1);
      }
      continue;
    }
    if(!paragraph.length)firstLine=i-1;
    paragraph.push(line);
  }
  flush();
  return root;
}

function details(message,inline=false) {
  const info=publicInfo(message.info,Number.isFinite(message.info?.ms)?message.info.ms:0,false);
  const refs=initialNotes(message);
  const depth=info.effort?t("effortSent")+" · "+t(effortLevels[info.effort.appliedEffort]):
    t("effortResolved")+" · "+t(info.depth);
  const values=[depth,(info.estimated||0)+" "+t("tokens"),(info.omitted||0)+" "+t("omitted"),
    (info.ms/1000).toFixed(1)+" "+t("seconds")];
  if(inline&&toolActivity.has(message))values.push(t("toolCallsStarted")+" · "+toolActivity.get(message).started);
  if(info.window)values.push(windowLabel({contextWindow:info.window}),t("inputBudget")+" "+tokenCount(info.inputBudget||0),
    t("contextReserve")+" "+tokenCount(info.reserve||0));
  if(info.switched)values.push(t("contextOnce"));
  if(info.attachmentOmitted)values.push(t("attachmentOmitted"));
  if(!state.temporary) {
    const later=!message.lookupContext&&validLookupCount(message.info?.lookupNotes);
    values.push(refs?t(later?"initialNoteCount":"notesSupplied")+" · "+refs.length:t("noNoteRecord"));
    if(later)values.push(t("lookupCount")+" · "+message.info.lookupNotes);
  }
  if(info.recovered&&!state.temporary)values.push(info.recovered+" "+t(info.recovered===1?"olderRecoveredOne":"olderRecovered"));
  return dom("div",{class:"stats"},...values.map(x=>dom("span",{},x)));
}
function turn(message,position,point=null) {
  const user=message.role==="user";
  const owner=state,source=message.text,{temporary,localOnly,offlineDemo}=owner;
  const live=()=>state===owner&&owner.messages[position]===message&&message.text===source&&
    owner.temporary===temporary&&owner.localOnly===localOnly&&owner.offlineDemo===offlineDemo;
  const content=dom("article",{class:"turn "+(user?"user":"assistant"),"data-position":position});
  if(!user) content.append(dom("div",{class:"turn-label"},brand(),label(message.model||"Vey"),
    contextButton(message),researchButton(message)));
  if(user && message.photo)content.append(dom("span",{class:"turn-image"},icon("image",16),
    message.photo.width+" × "+message.photo.height+" · "+t("imageOnce")));
  const issue=toolActivity.get(message)?.pageIssue;
  const excerpt=hasExcerptNotice(message);
  if(excerpt)content.append(dom("p",{class:"muted"},issue?pageIssueText(issue):t("searchExcerptsOnly")));
  const complete=message.role==="assistant"&&!message.failure&&!message.partial&&!message.incomplete&&!message.pending;
  if(source)content.append(user?dom("div",{class:"prose"},source):markdownView(source,complete?live:null,point));
  if(!user&&message.text) {
    const links=replyLinksButton(message);
    if(links)content.append(links);
  }
  if(message.failure) {
    const saved=searchFailures.get(message);
    if(saved&&message.role==="assistant"&&!message.text&&!state.temporary&&!state.private&&!state.privateMode&&
       !localChat()&&state.messages[position]===message&&saved.failure===message.failure&&
       message.failure.error==="http"&&message.failure.status===saved.status&&
       saved.model===service()?.id&&saved.revision===config.revision)
      content.append(muted("modelAfterSearch"));
    const unusable=saved?.unusable===true&&saved.failure===message.failure&&state.messages[position]===message&&
      message.failure.error==="web_failed"&&message.failure.status===0;
    const fetch404=saved?.fetch404===true&&saved.failure===message.failure&&state.messages[position]===message&&
      message.failure.error==="http"&&message.failure.status===404;
    const noRefs=saved?.noPageReferences===true&&saved.failure===message.failure&&message.role==="assistant"&&
      !message.text&&message.failure.error==="web_url"&&message.failure.status===0&&
      state.messages[position]===message&&position===state.messages.length-1&&
      !state.temporary&&!state.private&&!state.privateMode&&!localChat()&&service()&&saved.key===permissionKey(service());
    content.append(dom("div",{class:"failure"},fetch404?t("deepSeekFetch404"):
      noRefs?t("noPageReferences"):unusable?t("searchUnusable"):reason(message.failure)));
    const budget=replyBudgets.get(message);
    if(budget&&budget.failure===message.failure&&message.failure.error==="output_limit"&&!message.text&&
       state.messages[position]===message&&position===state.messages.length-1&&
       !state.temporary&&!state.private&&!state.privateMode&&!localChat()&&
       budgetSelection(service(),budget.key,budget.window))
      content.append(dom("p",{class:"muted"},t("replyBudgetAdvice").replace("{used}",tokenCount(budget.used))
        .replace("{higher}",tokenCount(budget.higher)).replace("{depth}",t(preferences.depth))));
  }
  if(message.unsaved===true)content.append(muted("contextUnsaved"));
  if(message.info?.switched===true)content.append(muted("contextOnce"));
  if(Number.isSafeInteger(message.info?.omitted)&&message.info.omitted>0&&!preferences.metrics)
    content.append(dom("p",{class:"muted"},tokenCount(message.info.omitted)+" "+t("omitted")+
      (message.info.attachmentOmitted===true?" · "+t("attachmentOmitted"):"")));
  if(known(compatibilityErrors,message.failure?.error))
    content.append(action(t("services"),()=>services(null),"secondary","sliders"));
  if(["provider_context","context"].includes(message.failure?.error))
    content.append(action(t("model"),selectModel,"secondary","model"));
  if(message.partial)content.append(muted(message.workerLimitFallback?"workerLimitFallback":"partial"));
  if(message.webPartial===true)content.append(muted("webPartial"));
  if(issue&&!excerpt)content.append(dom("p",{class:"muted"},pageIssueText(issue)));
  const controls=dom("div",{class:"turn-actions"});
  if(source)controls.append(ico("copy",t("copy"),()=>
    deliverText("copy",()=>source,live,offlineDemo)));
  if(user)controls.append(ico("new",t("edit"),()=>branch(position,true)));
  else if(message.text) {
    if(!localChat()&&platform.speech!==false)controls.append(readAloudButton(message));
    if(!state.temporary&&!state.localOnly)controls.append(ico("memory",t("saveNote"),()=>noteEditor({text:message.text},closePanel)));
  }
  if(!message.failure)controls.append(ico("branch",t("branch"),()=>branch(position)));
  if(!user && position>0)controls.append(ico("retry",t("retry"),()=>branch(position-1,true,true)));
  if(platform.platform==="android"&&source)controls.append(ico("share",t("share"),()=>
    deliverText("share",()=>qualifiedText(message),live,localOnly,owner.messages.some(hasPrivateContext))));
  if(platform.platform==="android"&&message.role==="assistant"&&message.text) {
    controls.classList.toggle("with-report",true);
    controls.append(ico("flag",t("reportAI"),reportAI));
  }
  if(message.info)controls.append(ico("code",t("diagnostics"),()=>page(t("diagnostics"),[
    details(message),replyTimingCard(message),toolActivityCard(message),effortCard(message.info.effort,message.info.depth),
    usageCard(message.info)
  ])));
  content.append(controls);
  if(message.info && preferences.metrics)content.append(details(message,true));
  return content;
}
// Keep the reading position local to this transcript. Only an explicit
// send, opening another thread or Jump to latest forces a detached view down.
let renderedThread=null;
const atTail=area=>area.scrollHeight-area.clientHeight-area.scrollTop<=4;
function followTail(area) {
  if(!atTail(area))return false;
  const selected=window.getSelection?.();
  return !selected||selected.isCollapsed||!area.contains(selected.anchorNode);
}
function updateLatest() {
  const button=$("latest"),hide=!state?.messages.length||atTail($("stream"));
  if(button.hidden!==hide)button.hidden=hide;
}
function jumpLatest() {
  const area=$("stream");
  area.scrollTop=area.scrollHeight;
  if(!$("latest").hidden)$("latest").hidden=true;
}
// Capture before removing the live region. Losing its height can clamp
// scrollTop synchronously. Row positions are indices in an unchanged prefix.
function captureReading() {
  const area=$("stream");
  if(!area.clientHeight||followTail(area))return null;
  const top=area.getBoundingClientRect().top;
  const rows=$("messages").children;
  let lo=0,hi=rows.length;
  while(lo<hi) {
    const mid=(lo+hi)>>1;
    if(rows[mid].getBoundingClientRect().bottom>top)hi=mid;
    else lo=mid+1;
  }
  const anchor=rows[lo]||$("output");
  return {scroll:area.scrollTop,position:anchor.dataset.position,
    offset:anchor.getBoundingClientRect().top-top,live:lo===rows.length};
}
// Live formatting removes inline delimiters, but keeps every line break.
// Take one reading sample only at settlement, before removing #output.
function captureLivePoint(mark,run) {
  const area=$("stream"),output=$("output"),selection=window.getSelection?.();
  if(!selection||!document.createRange||output.firstChild!==run.first||
     output.lastChild!==run.tail||output.childNodes.length!==run.count)return;
  const selected=!selection.isCollapsed;
  const top=area.getBoundingClientRect().top,height=area.clientHeight;
  let range;
  if(selected) {
    if(selection.rangeCount!==1||!output.contains(selection.anchorNode)||!output.contains(selection.focusNode))return;
    range=selection.getRangeAt(0);
  } else {
    if(!mark.live)return;
    // A blank separator has no counterpart. Try the adjacent visible
    // lines, always measuring the character we actually found.
    const x=output.getBoundingClientRect().left+5,y=top+height*.35;
    const line=parseFloat(getComputedStyle(output).lineHeight);
    for(const step of [0,1,-1]) {
      const at=y+step*line,caret=document.caretPositionFromPoint?.(x,at);
      const hit=caret?document.createRange():document.caretRangeFromPoint?.(x,at);
      if(caret)hit.setStart(caret.offsetNode,caret.offset);
      if(!hit||!output.contains(hit.startContainer))continue;
      const node=hit.startContainer,start=hit.startOffset;
      if(node.nodeType!==3||start>=node.length||/\s/.test(node.data[start]))continue;
      hit.setEnd(node,start+1);
      range=hit;
      break;
    }
    if(!range)return;
  }
  const node=range.startContainer;
  if(node.nodeType!==3||range.endContainer!==node)return;
  const length=range.endOffset-range.startOffset;
  if(!length||length>4096)return;
  const rect=range.getClientRects()[0];
  if(!rect||rect.bottom<=top||rect.top>=top+height)return;
  const before=document.createRange();
  before.selectNodeContents(output);
  before.setEnd(node,range.startOffset);
  const prefix=before.toString(),parts=prefix.split(/\r\n?|\n/,8193);
  if(parts.length>8192)return;
  const column=parts.at(-1).length;
  const visible=output.textContent.slice(prefix.length-column).split(/\r\n?|\n/,1)[0];
  if(column+length>visible.length)return;
  return {line:parts.length-1,column,length,visible,rich:node.parentNode!==output,
    offset:rect.top-top,selected,backward:selected&&selection.anchorOffset===range.endOffset};
}
// A preformatted heading or emphasized line has already lost its
// delimiters. Match its full projection before reusing the column.
function projectedLine(span,point) {
  if(span.textContent!==point.visible)return span;
  let offset=point.column;
  const walker=document.createTreeWalker(span,NodeFilter.SHOW_TEXT);
  for(let node=walker.nextNode();node;node=walker.nextNode()) {
    if(offset>=node.length){offset-=node.length;continue;}
    if(offset+point.length<=node.length&&!node.parentElement.closest("button")) {
      point.node=node;
      point.start=offset;
    }
    break;
  }
  return span;
}
function restoreReading(mark,reply=null) {
  if(!mark){jumpLatest();return;}
  const area=$("stream");
  const node=mark.live?(reply?.querySelector(".prose")||(!reply&&$("output"))):
    mark.position!==undefined?$("messages").querySelector('[data-position="'+mark.position+'"]'):null;
  const point=mark.point;
  if(point?.node&&reply?.contains(point.node)&&
     point.node.data.slice(point.start,point.start+point.length)===point.visible.slice(point.column,point.column+point.length)) {
    const {node,start,length,selected,backward}=point,end=start+length;
    const range=document.createRange();
    range.setStart(node,start);range.setEnd(node,end);
    const selection=window.getSelection?.(),active=document.activeElement;
    if(selected&&selection?.isCollapsed&&(!selection.anchorNode||$("output").contains(selection.anchorNode))&&
       !active?.isContentEditable&&!(active?.matches("textarea,input")&&active.value))
      selection.setBaseAndExtent?.(node,backward?end:start,node,backward?start:end);
    const rect=range.getClientRects()[0];
    if(mark.live&&rect) {
      area.scrollTop+=rect.top-area.getBoundingClientRect().top-point.offset;
      updateLatest();
      return;
    }
  }
  if(node)area.scrollTop+=node.getBoundingClientRect().top-area.getBoundingClientRect().top-mark.offset;
  else area.scrollTop=mark.scroll;
  updateLatest();
}
// Bind only rows in the active transcript. A detached row must not keep
// its conversation alive through the cache.
const rowBindings=new WeakMap();
function rowScope() {
  return JSON.stringify([locale,platform.platform,platform.speech,preferences.metrics,
    state.temporary,state.localOnly,state.offlineDemo,state.private,state.privateMode,
    localChat(),service()?.id,config.revision,approvalEpoch]);
}
function messageRow(message,position,scope,point=null) {
  const row=turn(message,position,point);
  rowBindings.set(row,{owner:state,message,position,scope,role:message.role,text:message.text});
  return row;
}
// A send appends exactly one pending question to an unchanged prefix.
// Verify the full visible range before touching any element. Keep the
// existing page limit, including rows explicitly loaded while streaming.
function appendQuestion(offset,scope) {
  const list=$("messages"),end=state.messages.length-1;
  const question=state.messages[end],previous=state.messages[end-1];
  if(!running||question?.role!=="user"||!question.pending||previous?.role!=="assistant"||
     !list.firstElementChild||offset>=end)return false;
  const older=list.firstElementChild.classList.contains("load-older");
  const start=end-list.childElementCount+Number(older);
  if(start<0||older!==(start>0)||start>offset||offset-start>2)return false;
  for(let i=start;i<end;i++) {
    const node=list.children[i-start+Number(older)],binding=rowBindings.get(node),message=state.messages[i];
    if(!binding||binding.owner!==state||binding.scope!==scope||binding.message!==message||
       binding.position!==i||node.dataset.position!==String(i)||binding.text!==message.text||binding.role!==message.role)
      return false;
  }
  if(older)list.firstElementChild.remove();
  for(let i=start;i<offset;i++)list.firstElementChild.remove();
  if(offset)list.prepend(olderButton(offset));
  // Last-reply source links and failure advice expire at the next send.
  const last=list.lastElementChild;
  if(previous.failure||last.querySelector(".reply-links"))last.replaceWith(messageRow(previous,end-1,scope));
  list.append(messageRow(question,end,scope));
  jumpLatest();
  return true;
}
function olderButton(offset) {
  const thread=state;
  const button=action(t("loadOlder"),()=>{
    if(thread!==state||button.parentNode!==$("messages"))return;
    const first=button.nextElementSibling;
    if(!first)return;
    const before=first.getBoundingClientRect().top;
    const start=Math.max(0,offset-60);
    const scope=rowScope();
    const prefix=thread.messages.slice(start,offset).map((m,i)=>messageRow(m,i+start,scope));
    if(start)prefix.unshift(olderButton(start));
    historyOffset=thread.messages.length-start;
    // Keep existing nodes, selection and focused descendants attached.
    button.replaceWith(...prefix);
    $("stream").scrollTop+=first.getBoundingClientRect().top-before;
    updateLatest();
  },"secondary load-older");
  return button;
}
function renderMessages(mode="refresh",saved=null) {
  const scope=rowScope();
  const offset=Math.max(0,state.messages.length-historyOffset);
  if(mode==="tail"&&renderedThread===state.id&&appendQuestion(offset,scope))return;
  if(mode==="reply"&&renderedThread===state.id) {
    const reply=state.messages[state.messages.length-1];
    const row=messageRow(reply,state.messages.length-1,scope,saved?.point);
    $("messages").append(row);
    // The research shelf has a bounded lifetime. Retire controls whose
    // session receipts have expired without replacing unaffected rows.
    if(researchRuns.has(reply)) {
      for(const button of $("messages").querySelectorAll?.(".research-button")||[]) {
        const article=button.closest("article");
        if(!researchRuns.has(state.messages[Number(article.dataset.position)]))button.remove();
      }
    }
    restoreReading(saved,row);
    return;
  }
  const mark=mode==="tail"||renderedThread!==state.id?null:captureReading();
  renderedThread=state.id;
  const rows=state.messages.slice(offset).map((m,i)=>messageRow(m,i+offset,scope));
  if(offset)rows.unshift(olderButton(offset));
  replace($("messages"),...rows);
  if(!running)$("partial").hidden=true;
  restoreReading(mark);
}

// This key detects changes while a confirmation or tool call is pending.
// It never authorizes another send. No "Allow once" choice is persisted.
let approvalEpoch=0;
function invalidateApprovals() { approvalEpoch++; }
function routeVersion(model) {
  if(!model)return -1;
  const proxy=model.proxyId&&config.proxies.find(p=>p.id===model.proxyId);
  if(model.proxyId&&!proxy)return -1;
  const values=[model.routeVersion??0,proxy?.routeVersion??0];
  return values.every(v=>Number.isSafeInteger(v)&&v>=0)?Math.max(...values):-1;
}
function selectDestination(name,item) {
  if(name==="model")stopSpeaking();
  if(name==="read")delete preferences.devicePage;
  preferences[name==="model"?"model":name+"Id"]=item?.id||"";
  preferences[name+"Version"]=item?routeVersion(item):0;
  if(name==="model"&&preferences.noteRoute&&!acceptsNotes(item))clearNoteRoute();
  invalidateApprovals();
}
function currentDestination(name,item) {
  if(item===deviceReader)return name==="read"&&webChoice("readId")===deviceReader;
  const version=routeVersion(item);
  return version>=0&&item.id===preferences[name==="model"?"model":name+"Id"]&&
    version===(preferences[name+"Version"]??0);
}
// Review credentials and contact data in the actual transcript. A topic word is
// not an action grant. External operations keep their own native permission gate.
function sensitiveText(text) {
  if(/\b(?:otp|pin|(?:verification|security|2fa)[ _-]?code)(?:\s+is)?\s*[:=：-]?\s*\d{3,}/i.test(text)||
     /\b(?:refresh|access|auth|id)[ _-]?token\b["']?\s*[:=]\s*\S/i.test(text))return true;
  return /(?:\b(?:password|passcode|credential|bearer|secret|private key|api[ _-]?key|authorization|access token|one[- ]time code|credit card|bank account)\b|密码|口令|私钥|密钥|验证码|银行卡|パスワード|秘密鍵|認証コード|カード番号|https?:\/\/[^\s]{0,1024}[?#@]|[\p{L}\p{N}.+_-]@[\p{L}\p{N}._-]{1,253}\.[\p{L}]{2,}|(?:\d[ -]?){12,}|(?:sk-|pk-|ghp_|AKIA)[\w-]{12,})/iu.test(text);
}
function sameHistoryDestination(model) {
  const version=routeVersion(model);
  return version>=0 && state.historyRoute?.id===model.id && state.historyRoute?.version===version;
}
const validLookupCount=n=>Number.isSafeInteger(n)&&n>=1&&n<=64;
const firstNoteHistory=m=>!!(m.info?.memoryCount||m.initialContext?.notes?.length||m.info?.memories?.length);
const lookupHistory=m=>!!(m?.info?.lookupNotes||m?.lookupContext);
const noteHistory=m=>firstNoteHistory(m)||lookupHistory(m);
function coveredNoteHistory(m) {
  if(firstNoteHistory(m)&&!initialNotes(m)?.length)return false;
  if(!lookupHistory(m))return true;
  return m.role==="assistant"&&!m.failure&&!m.importedHistory&&permitsNotes(m)&&
    (m.lookupContext===true?m.info?.lookupNotes===undefined:
      m.lookupContext===undefined&&validLookupCount(m.info?.lookupNotes));
}
// Legacy records may have a localized file separator but no trustworthy
// split point. Only restrict automatic excerpts. Never reconstruct a file.
function attachmentTurn(message) {
  if(message.hasAttachment||message.attachmentExcerpt||message.attachment||message.filename||
     message.file||message.attachments?.length)return true;
  if(message.role!=="user"||!message.text.includes("\n"))return false;
  const text=message.text.includes("\r\n")?message.text.replace(/\r\n/g,"\n"):message.text;
  return lexicon.attachment.some(label=>text.startsWith(label+"\n\n")||text.includes("\n\n"+label+"\n\n"));
}
function ordinaryText(model,context,replay,allowNotes=false) {
  if(preferences.confirmEvery!==false||!currentDestination("model",model)||!context.toolScope||
    state.temporary||state.private||state.privateMode||state.localOnly||state.offlineDemo||
    model.localOnly||model.fallback||selectedImage||selectedFile||
    context.toolScope.mcpId||(!context.toolScope.currentOnly&&sensitiveText(preferences.instructions))||
    context.switched||context.estimated>256000)return false;
  // Local truncation cannot change a previously reviewed recipient. The
  // checks below still cover the full eligible history, including older rows.
  if((context.needs_compaction||context.offset)&&!sameHistoryDestination(model))return false;
  for(const name of ["search","read"]) {
    const id=context.toolScope[name+"Id"];
    const item=id===deviceReader.id?deviceReader:id&&config.services.find(item=>item.id===id);
    if(id&&(!item||item.fallback||(item===model?webChoice(name+"Id")!==model:!currentDestination(name,item))))return false;
  }
  // A note permission covers valid note receipts only. Recovered excerpts,
  // malformed receipts, file text and sensitive content keep their own review.
  return !replay.some(m=>attachmentTurn(m)||m.info?.recovered||
    (noteHistory(m)&&(!allowNotes||!coveredNoteHistory(m)))||sensitiveText(m.text));
}
function permissionKey(model) {
  return JSON.stringify([model.id, config.revision||0, state.id, preferences.mcpId, preferences.searchId, preferences.readId,
    preferences.notes&&!!permitsNotes(state),preferences.olderEvidence&&!state.temporary,approvalEpoch,preferences.tools,
    preferences.model,preferences.budget,preferences.routeLonger,preferences.depth,preferences.description,
    preferences.confirmEvery,preferences.modelVersion,preferences.searchVersion,preferences.readVersion,preferences.devicePage,
    preferences.noteRoute?.id,preferences.noteRoute?.version,
    preferences.disabledChatTools,preferences.sustainedTokens,preferences.sustainedMinutes,preferences.sustainedRounds]);
}
function recipient(model) {
  return new URL(model.baseURL).host;
}
function describeImage(value) {
  return [t("image"),value.width+" × "+value.height,formatBytes(value.bytes)].join(" · ");
}
function photoPreview(value,remove=false) {
  const picture=dom("img",{src:"data:image/jpeg;base64,"+value.preview,alt:t("preview")});
  return dom("div",{class:"photo-receipt"},picture,
    dom("div",{},dom("strong",{},describeImage(value)),dom("p",{},t("cleanImage"))),spacer(),
    remove?ico("close",t("discardImage"),discardImage):null);
}
function contextReview(model,context) {
  if(!context)return [];
  const rows=[];
  if(context.switched) {
    const current=service();
    const previous=Number.isInteger(context.current_input_budget)?
      t("inputBudget")+" "+tokenCount(context.current_input_budget):windowLabel(current);
    rows.push(dom("strong",{},t("contextOnce")),
      dom("p",{},[displayWeb(current.name),previous].join(" · ")+" → "+displayWeb(model.name)));
  }
  rows.push(dom("p",{},[t("contextEstimate"),tokenCount(context.estimated)+" / "+tokenCount(context.input_budget)].join(" · ")));
  if(context.window)rows.push(dom("p",{},[windowLabel(model),
    t("contextReserve")+" "+tokenCount(context.reserve)].join(" · ")));
  if(context.offset)rows.push(dom("p",{class:"error"},tokenCount(context.offset)+" "+t("contextSkipped")));
  if(context.needs_compaction)rows.push(muted("contextCompact"));
  if(context.switched||context.estimated>256000)rows.push(muted("contextCost"));
  rows.push(muted("contextEstimateHint"));
  return [dom("section",{class:"card context-review"},...rows)];
}
function disclosure(model,plan=null,context=null,ordinary=false,correction=null) {
  // Only the main reply can inherit the ordinary connector choices.
  const scopeForTurn=context?.toolScope,online=!model.localOnly,options=chatCapabilities();
  const search=online&&(!scopeForTurn||scopeForTurn.searchId)&&options.search;
  const reader=online&&(!scopeForTurn||scopeForTurn.readId)&&options.reader;
  const mcp=online&&(scopeForTurn?.mcpId??options.mcp?.id);
  const routes=online?[model,...config.services.filter(s=>s!==model&&(s.id===mcp||s===search||s===reader))]:[model];
  const details=routes.map(s=>dom("div",{class:s===model&&scopeForTurn?.noteLookup===true?"recipient lookup-recipient":"recipient"},
    dom("strong",{dir:"ltr"},s.localOnly||(s===model&&context?.switched)?s.baseURL:recipient(s)),
    s===search||s===reader?dom("p",{},[s===search?t("webSearch"):"",s===reader?t("pageRead"):"",
      s.keyless?t("webTrial"):""].filter(Boolean).join(" · ")):null,
    dom("p",{},[s.name,s.model||formats[s.provider][0],proxyName(s.proxyId),serviceOrigin(s)].filter(Boolean).map(displayWeb).join(" · ")),
    s===model&&context?.proxyHost?dom("p",{dir:"ltr"},context.proxyHost):null,
    s.fallback?dom("p",{class:"error"},t("fallbackNote")):null));
  if(scopeForTurn?.noteLookup===true)
    details[0].append(dom("p",{class:"lookup-disclosure"},t("lookupDisclosure")));
  const scope=[t("sendQuestion")];
  if(!scopeForTurn?.currentOnly&&state.messages.some(m=>!m.failure))scope.push(t("sendContext"));
  if(!scopeForTurn?.currentOnly&&preferences.instructions.trim())scope.push(t("instructions"));
  if(!scopeForTurn?.noMemory&&!state.temporary&&preferences.notes&&eligibleNotes().length)scope.push(t("sendMemory"));
  if(!scopeForTurn?.noMemory&&!state.temporary&&preferences.olderEvidence&&state.messages.length)scope.push(t("olderEvidence"));
  if(selectedFile)scope.push(fileSummary());
  if((scopeForTurn?.tools??(options.calculate||options.clock))||routes.length>1||search||reader)scope.push(t("toolData"));
  // Keep the choice next to the recipients even when the keyboard
  // reduces the review height. Estimates and the scope stay available.
  return [muted(model.localOnly?"localRisk":"sendNotice"),...details,correction?.card,...contextReview(model,context),
    reader===deviceReader?muted("deviceReaderNote"):null,
    model.localOnly?muted("localBoundary"):null,
    model.localOnly&&model.baseURL.startsWith("http://")?muted("localPlain"):null,
    dom("p",{class:"scope"},scope.join(" · ")),
    selectedImage?photoPreview(selectedImage):null,selectedImage?muted("imageNotice"):null,
    ...(research?researchDisclosure(plan,scopeForTurn,ordinary):[]),mcp?muted("connectorConsent"):null,
    search===model||reader===model?muted("deepSeekWeb"):null,
    (scopeForTurn?.sustained||(!context&&sustainedFor(model)))?muted("sustainedNote"):null,
    search||reader?muted("webPrivacy"):null];
}
async function confirmationPolicy(active) {
  invalidateApprovals();
  // Tightening takes effect immediately. Relax only after a successful write.
  if(active) {
    stopSpeaking();
    preferences.confirmEvery=true;
    if(preferences.noteRoute)clearNoteRoute();
    if(running?.publicReads)await stopRunning();
  }
  await writeRecord("prefs",{...preferences,confirmEvery:active},active);
  preferences.confirmEvery=active;
}
function privacy(up=null) {
  const chosen=service();
  page(t("sendPrivacy"),[
    ...(chosen?disclosure(chosen):[muted("sendNotice")]),
    platform.platform==="android"?muted("contentCheck"):null,
    toggle("confirmEvery",preferences.confirmEvery,confirmationPolicy,"confirmEveryNote"),
    action(t("forgetApprovals"),async()=>{
      await confirmationPolicy(true);privacy(up);notify(t("clearedApprovals"));
    },"secondary stretch","shield")
  ],up);
}
let fileReviewEpoch=0;
// A local association can follow a receipt for either the original note
// or its correction. An earlier chat, fork or stale revision cannot opt in.
function fileCorrectionSource(model,thread) {
  if(!selectedFile||selectedImage||research||!preferences.notes||thread.localOnly||!savedNoteChat(thread)||
     model.localOnly||model.fallback||!currentDestination("model",model)||!sameHistoryDestination(model))return null;
  const reply=thread.messages.at(-1),refs=initialNotes(reply);
  if(!reply?.initialContext||reply.importedHistory||reply.pending||reply.incomplete||reply.partial||reply.unsaved||
     reply.complete===false||reply.info?.switched||reply.info?.memoryCount!==1||refs?.length!==1||
     refs[0].ambiguous||!Number.isSafeInteger(refs[0].updated)||
     (thread.branch&&thread.messages.length-1<=thread.branch.position))return null;
  return corrections(thread).find(row=>localCandidate(row)&&
    ((refs[0].id===row.id&&refs[0].updated===row.updated)||
     (refs[0].id===row.source&&refs[0].updated===row.sourceUpdated)))||null;
}
function reviewFileCorrection(model,row,slots,candidates,current,lookup) {
  if(!row||!Array.isArray(slots)||slots.length>4||new Set(slots).size!==slots.length||
     slots.some(i=>!Number.isSafeInteger(i)||i<0||i>=candidates.length))return null;
  const selected=candidates.find(i=>i.id===row.id),thread=state,previous=thread.messages.at(-1),epoch=fileReviewEpoch;
  if(!selected||!eligibleCandidate(selected))return null;
  const original=slots.map(i=>candidates[i]),already=original.includes(selected);
  const body=dom("div",{}),details=dom("details",{},dom("summary",{},t("reviewFileNotes")),body);
  const preview=note=>dom("p",{class:"note",dir:"auto",tabIndex:0},note.text);
  const valid=()=>epoch===fileReviewEpoch&&current()&&!document.hidden&&state===thread&&thread.messages.at(-1)===previous&&
    fileCorrectionSource(model,thread)===row&&eligibleCandidate(selected)&&original.every(eligibleCandidate);
  details.addEventListener("toggle",()=>{
    replace(body);
    if(!details.open||!confirmation.open||!valid())return;
    const others=original.filter(note=>note!==selected);
    replace(body,heading("currentFileCorrection"),preview(selected),
      others.length?heading("otherFileNotes"):null,...others.map(preview));
  });
  const choice={selected:false,valid,clear:()=>replace(body),approval:{
    id:row.id,updated:row.updated,position:thread.messages.length-1,version:routeVersion(model),slots}};
  const hint=lookup?"lookupCorrectionOff":"includeFileCorrectionNote";
  const control=already?muted("fileCorrectionPresent"):toggle("includeFileCorrection",false,value=>{
    choice.selected=value;
    if(lookup)control.querySelector("p").textContent=t(value?"includeFileCorrectionNote":hint);
  },hint);
  choice.card=dom("section",{class:"card file-correction"},control,details);
  return choice;
}
async function approveSend(model,plan,context,ordinary,reviewHistory,reviewDraft,correction=null) {
  if(ordinary&&((!research&&!plan)||(context.toolScope.researchPlan===true&&automaticMainOnly(plan))))return true;
  const key=permissionKey(model);
  // Only this freshly reviewed plan may use its main call after all workers hit length.
  const single=plan?.countOnly&&context.toolScope?.researchPlan===true&&!context.toolScope.sustained;
  const decision=await ask(t("sendToModel"),[...disclosure(model,plan,context,ordinary,correction),
    single?muted("researchCountLimit"):null,
    reviewHistory?muted("historyRouteReview"):reviewDraft?muted("draftRouteReview"):null,
    !currentDestination("model",model)?muted("routeReview"):null],t("send"));
  correction?.clear();
  if(!decision)return false;
  if(service()?.id!==context.source||permissionKey(model)!==key)throw {error:"consent"};
  if(single)plan.singleReplyApproved=true;
  return true;
}
function visionProvider(type) {
  return ["openai","openai-responses","anthropic","google"].includes(type);
}
function discardImage() {
  const photo=selectedImage;
  selectedImage=null;
  if(photo)void rpc("image.clear",{token:photo.token}).catch(report);
  if(initialized)renderControls();
}
async function attachImage() {
  if(picking||running||confirming)throw {error:"busy"};
  const model=service();
  if(!model) {selectModel();return;}
  if(localChat()) {notify(t("localBoundary"));return;}
  if(!usableChatModel(model)||!model.images||!visionProvider(model.provider)) {
    page(t("image"),[muted("imageDisabled"),
      visionProvider(model.provider)?action(t("edit"),()=>serviceEditor(model,closePanel),"primary stretch","settings"):null,
      action(t("model"),selectModel,"secondary stretch","model")],addMenu);
    return;
  }
  if(research) {notify(t("imageResearch"));return;}
  closePanel();
  const thread=state.id;
  picking=true;
  renderControls();
  try {
    const photograph=await rpc("image");
    if(thread!==state.id || model.id!==service()?.id){
      await rpc("image.clear",{token:photograph.token});
      throw {error:"consent"};
    }
    selectedImage=photograph;
  } finally {
    picking=false;
    renderControls();
  }
}

// Localized explanations of the same default assignments used on Apple.
// The unmodified English topics go to the SDK. Custom text is never saved.
const researchDefaults=["researchScope","researchAlternatives","researchFeasibility"];
const topicDefault=index=>lexicon[researchDefaults[index]][0];
const topicLabel=(text,index)=>text===topicDefault(index)?t(researchDefaults[index]):text;
let researchTopics=null,workerChoice=null,loadingWorkers=false;
const workerLabels={standard:"workerStandard",extended:"workerExtended",fast:"workerFast"};
const workerRestrictions={local:"workerLocal",custom:"workerCustom",endpoint:"workerEndpoint",
  unmapped:"workerUnmapped",standard:"workerSame"};
function clearResearch() {
  research=false;researchTopics=null;workerChoice=null;
}
function workerScope() {
  const model=service();
  return JSON.stringify([state.id,!!state.localOnly,model?.id,model?.provider,model?.model,model?.baseURL,
    config.revision||0,preferences.depth]);
}
function currentWorkerMode() {
  // Only reset the one-turn preset. Keep angles, local-only state and connector restrictions intact.
  if(workerChoice&&workerChoice.scope!==workerScope())workerChoice=null;
  return workerChoice?.mode||"standard";
}
async function workerOptions() {
  const model=service();
  if(!model)return null;
  if(state.localOnly&&!model.localOnly)throw {error:"local_conversation"};
  const raw=await rpc("effort.preview",{serviceId:model.id,revision:config.revision||0,
    researchWorker:true,depth:preferences.depth});
  const choices={};
  for(const mode of Object.keys(workerLabels)) {
    const data=raw?.[mode];
    if(!data||typeof data!=="object"||Array.isArray(data))continue;
    const settings=publicEffort(data,true)||{};
    if(["max_tokens","max_completion_tokens","max_output_tokens","generationConfig.maxOutputTokens"].includes(data.outputField)
      &&Number.isSafeInteger(data.outputLimit)&&data.outputLimit>0&&data.outputLimit<=16777216) {
      settings.outputField=data.outputField;
      settings.outputLimit=data.outputLimit;
    }
    if(mode!=="standard"&&(model.localOnly||model.baseURL!==formats[model.provider]?.[1]||
      !settings.effortField||!settings.outputField||
      settings.outputLimit!==(mode==="fast"?2048:8192)))continue;
    if(mode==="fast"&&(model.provider!=="deepseek"||!["deepseek-flash","deepseek-v4-flash"].includes(model.model)||
       settings.effortField!=="thinking.type"||settings.effortValue!=="disabled"))continue;
    choices[mode]={mode,settings};
  }
  if(!choices.standard)throw {error:"consent"};
  return {choices,restriction:known(workerRestrictions,raw.restriction)?workerRestrictions[raw.restriction]:null};
}
function workerCard({mode,settings}) {
  const fields=effortCode(settings);
  const cap=settings.outputField?settings.outputField+" = "+settings.outputLimit:t("effortDefault");
  return dom("section",{class:"card effort-summary research-worker"},
    dom("strong",{},t("workerMode")+" · "+t(workerLabels[mode])),
    dom("p",{},t("workerOutput")+" · "+cap),
    fields.length?dom("pre",{dir:"ltr"},fields.join("\n")):muted(settings.selected?"effortMissing":"workerUnknown"),
    mode==="extended"?muted("workerExtendedNote"):mode==="fast"?muted("workerFastNote"):null);
}
function currentResearchPlan(plan) {
  return !plan||(plan.scope===workerScope()&&plan.selection===researchTopics&&plan.worker.mode===currentWorkerMode()&&
    (!plan.search||researchSources().includes(plan.search)));
}
function automaticMainOnly(plan) {
  return research&&plan?.automatic===true&&!plan.jobs.length&&plan.parallelism===0&&
    plan.worker.count===0&&plan.worker.mode==="standard"&&!plan.search&&currentResearchPlan(plan);
}
function countOnlyResearch(topics,mode,options) {
  const model=service();
  return !!model&&!model.localOnly&&!model.fallback&&!sustainedFor(model)&&
    mode==="standard"&&options?.choices.standard&&options.restriction!=="workerCustom"&&
    topics.length>=2&&topics.every((name,i)=>name===topicDefault(i));
}
function validTopics(topics) {
  const encoder=new TextEncoder();
  return Array.isArray(topics)&&topics.length>=1&&topics.length<=3&&
    topics.every(s=>typeof s==="string"&&s.trim()&&!s.includes("\0")&&!transferText(s)&&encoder.encode(s).length<=512)&&
    new Set(topics.map(s=>s.trim().normalize("NFC").toLowerCase())).size===topics.length;
}
async function editResearch() {
  if(confirming||running||selectedImage||loadingWorkers)return;
  const scope=workerScope(),prior=researchTopics||[];
  const live=()=>scope===workerScope()&&!document.hidden&&!running&&!confirming&&!selectedImage;
  let options;
  loadingWorkers=true;
  try {options=await workerOptions();}
  finally {loadingWorkers=false;}
  if(!live())return;
  const count=select([["auto",t("auto")],...[1,2,3].map(n=>[String(n),String(n)])],String(prior.length||"auto"));
  const modes=Object.keys(options?.choices||{}),selected=currentWorkerMode();
  const mode=select(modes.map(key=>[key,t(workerLabels[key])]),modes.includes(selected)?selected:"standard");
  const preview=dom("div",{"aria-live":"polite"});
  let previewMode="";
  const inputs=researchDefaults.map((_,i)=>dom("textarea",{rows:2,maxLength:2048,autocomplete:"off",spellcheck:false,
      value:prior[i]&&prior[i]!==topicDefault(i)?prior[i]:"",placeholder:t("researchCustom")}));
  const rows=inputs.map((box,i)=>field((i+1)+" · "+t(researchDefaults[i]),box));
  const warning=dom("p",{class:"error",role:"alert"},t("researchPlanInvalid"));
  const estimate=dom("strong",{"aria-live":"polite"}),limitNote=muted("researchCountLimit");
  let proceed;
  // Explicit counts and custom angles are never replaced by the planner.
  const requested=()=>count.value==="auto"?
    inputs.reduce((n,box,i)=>box.value.trim()?i+1:n,!options||mode.value==="standard"?0:1):Number(count.value);
  const topics=()=>inputs.slice(0,requested()).map((box,i)=>box.value.trim()||topicDefault(i));
  const validPlan=()=>(count.value==="auto"&&!requested())||validTopics(topics());
  const refresh=()=>{
    const n=requested(),valid=validPlan();
    rows.forEach((row,i)=>{row.hidden=count.value!=="auto"&&i>=n;});
    estimate.textContent=t("researchPlannedCalls")+" · "+(n?n+1:"1–4");
    limitNote.hidden=!countOnlyResearch(topics(),mode.value,options);
    if(options&&mode.value!==previewMode&&modes.includes(mode.value)) {
      previewMode=mode.value;
      replace(preview,workerCard(options.choices[previewMode]));
    }
    warning.hidden=valid;
    if(proceed)proceed.disabled=!valid;
  };
  count.addEventListener("change",refresh);
  mode.addEventListener("change",refresh);
  for(const box of inputs)box.addEventListener("input",refresh);
  const reset=action(t("researchReset"),()=>{
    count.value="auto";mode.value="standard";inputs.forEach(box=>{box.value="";});refresh();
  });
  const editor=dom("div",{class:"research-editor"},
    field(t("researchCount"),count),estimate,muted("researchTerms"),limitNote,
    modes.length>1?field(t("workerMode"),mode,t("workerScope")):null,
    options?preview:null,options?.restriction?muted(options.restriction):null,...rows,warning,reset);
  const gate={live,install:button=>{proceed=button;refresh();}};
  if(!await ask(t("researchPlan"),[muted("researchNote"),editor],t("yes"),t("cancel"),false,gate))return;
  if(!gate.live()||!validPlan()||(options&&!modes.includes(mode.value)))return;
  workerChoice=options&&mode.value!=="standard"?{mode:mode.value,scope}:null;
  researchTopics=topics();
  research=true;
  renderControls();
  $("draft").focus();
}

// The local SDK plans before authorization. A new plan always starts without
// search permission and is discarded on cancel, completion or failure.
async function researchPlan(text,toolQuery) {
  if(new TextEncoder().encode(text).length>65536)throw {error:"researchLimit"};
  const selection=researchTopics,scope=workerScope(),mode=currentWorkerMode();
  const automatic=Array.isArray(selection)&&!selection.length&&mode==="standard";
  const topics=automatic?researchDefaults.map((_,i)=>topicDefault(i)):selection;
  if(!validTopics(topics))throw {error:"research_plan"};
  const result=await rpc("research",{query:text,toolQuery,topics:automatic?undefined:topics,automatic,parallelism:topics.length,
    serviceId:service().id,revision:config.revision||0,workerMode:mode,
    instructions:preferences.instructions,depth:preferences.depth,description:preferences.description,
    budget:preferences.budget,tools:preferences.tools});
  const {jobs,parallelism}=result,currentOnly=result.currentOnly===true;
  if(!Array.isArray(jobs)||!Number.isInteger(parallelism)||
     (currentOnly?jobs.length!==0:automatic?(result.automatic!==true||![0,2,3].includes(jobs.length)):jobs.length!==topics.length)||
     (jobs.length?parallelism<1||parallelism>jobs.length:parallelism!==0))throw {error:"research_plan"};
  const options=jobs.length?await workerOptions():null;
  const worker=jobs.length?options?.choices[mode]:{mode};
  if(!worker||scope!==workerScope())throw {error:"consent"};
  const countOnly=!automatic&&!currentOnly&&countOnlyResearch(topics,mode,options);
  return {jobs,automatic,currentOnly,parallelism,selection,countOnly,topics:topics.slice(0,jobs.length),query:text,search:null,scope,
    worker:{...worker,count:jobs.length}};
}
function researchDisclosure(plan,scope,ordinary=false) {
  const rows=[muted("researchNote")];
  if(!plan)return rows;
  if(!plan.jobs.length)return [...rows,dom("div",{class:"research-plan"},
    dom("strong",{},t("worker")+" · 0"),dom("strong",{},t("researchPlannedCalls")+" · 1")),
    muted("researchDirect")];
  rows.push(dom("div",{class:"research-plan"},
    dom("strong",{},t("worker")+" · "+plan.jobs.length),
    dom("span",{},t("researchParallel")+" · "+plan.parallelism),
    dom("strong",{},t("researchPlannedCalls")+" · "+(plan.jobs.length+1))),
    workerCard(plan.worker),muted("workerScope"),
    ...plan.topics.map((name,index)=>dom("p",{dir:"auto"},(index+1)+" · "+topicLabel(name,index))),
    muted("researchTerms"),muted("workerMergeLimit"),muted("researchBoundary"));
  if(localChat()||scope?.web===false)return rows;
  const sources=researchSources();
  if(!sources.length)return [...rows,muted("researchNoSearch")];
  // Same-recipient public searches share the reviewed worker budget.
  // The plan still lets the user turn off search for those workers.
  if(ordinary&&sources[0]===service()&&scope?.searchId===sources[0].id) {
    const model=sources[0];
    plan.search=model;
    rows.push(field(t("researchSource"),select([["",t("offline")],[model.id,webLabel(model)]],model.id,
      id=>{plan.search=id===model.id?model:null;})));
    return rows;
  }
  // Other services start off. Changing service discards the consent
  // for the previous destination, even when both use the same provider.
  const details=dom("div",{"aria-live":"polite"},muted("researchNoSearch"));
  const selectSource=select([["",t("offline")],...sources.map(s=>[s.id,webLabel(s)])],"",id=>{
    plan.search=null;
    const s=sources.find(item=>item.id===id);
    if(!s)return replace(details,muted("researchNoSearch"));
    const off=muted("researchNoSearch");
    const allow=toggle("researchSearch",false,on=>{
      if(selectSource.value!==s.id)return;
      plan.search=on?s:null;
      off.hidden=on;
    },"researchSearchNote");
    replace(details,dom("div",{class:"recipient"},
      dom("strong",{},webLabel(s)),dom("p",{dir:"ltr"},s.baseURL),
      dom("p",{},displayWeb(proxyName(s.proxyId))),
      s.fallback?dom("p",{class:"error"},t("fallbackNote")):null,allow,off));
  });
  rows.push(field(t("researchSource"),selectSource),details);
  return rows;
}

// Nothing in this event summary is stored with the thread. In particular,
// source links, raw queries, worker text and model output are never copied
// to diagnostics, transfer or history. Only provider events can add a URL.
const researchRuns=new Map();
function researchStage() {
  return {status:"researchAwaiting",model:0,search:0,declined:0,results:0,reported:0,usage:{},sources:[],labels:[]};
}
function researchRun(plan,temporary) {
  return {workers:plan.jobs.map(researchStage),parallelism:plan.parallelism,worker:plan.worker,
    merge:researchStage(),final:researchStage(),temporary,allowed:!!plan.search,
    source:plan.search?webLabel(plan.search):"",
    topics:temporary?[]:plan.topics,materials:new Map(),unmatched:new Set()};
}
function safeSource(value) {
  if(typeof value!=="string"||value.length>512||!/^https:\/\/[a-z0-9.-]+\.[a-z]{2,}(?:\/[a-z0-9._~/-]*)?$/i.test(value)||
     /\/\.\.|[a-z0-9]{32}|token|password|secret|api_key|apikey|signature|session|credential|oauth/i.test(value))return false;
  try {
    const url=new URL(value);
    return !/(\.local|\.internal|\.localhost|\.lan|\.home)$/i.test(url.hostname)&&
      !url.hostname.includes("..")&&!url.hostname.startsWith(".");
  } catch {return false;}
}
function researchEvent(run,stage,event,value) {
  if(event==="requestAttempt"&&(value==="model"||value==="search"))stage[value]++;
  if(event==="searchDeclined"&&value===true)stage.declined++;
  if(event==="searchResults"&&run.allowed&&stage!==run.final) {
    if(Number.isInteger(value?.count)&&value.count>=0&&value.count<=5)stage.results+=value.count;
    if(!run.temporary&&Array.isArray(value?.sources))for(const url of value.sources.slice(0,5))
      if(stage.sources.length<16&&safeSource(url)&&!stage.sources.includes(url))stage.sources.push(url);
  }
  if(event==="modelUsage") {
    const data=publicUsage(value);
    if(Object.keys(data).length)stage.reported++;
    for(const [key,count] of Object.entries(data)) {
      const sum=(stage.usage[key]||0)+count;
      if(Number.isSafeInteger(sum))stage.usage[key]=sum;
    }
  }
}
function failStage(stage,error) {
  stage.status=error?.error==="cancelled"?"stopped":"researchFailed";
  if(stage.status==="researchFailed")stage.error=known(errorMap,error?.error)?error.error:"internal";
  if(unusableSearch(error))stage.searchUnusable=true;
  if(deepSeekFetch404(error))stage.fetch404=true;
}
// The native worker returns only links/excerpts carried by a completed model
// round. Preserve exact labels. Never promote text from an answer into a source.
function acceptMaterials(run,index,result) {
  if(!run.allowed||run.temporary||!Array.isArray(result.researchMaterials))return;
  const stage=run.workers[index],encoder=new TextEncoder();
  for(const row of result.researchMaterials.slice(0,12)) {
    if(typeof row?.id!=="string"||!/^S(?:[1-9]|1[0-2])$/.test(row.id)||
      (Number(row.id.slice(1))-1)%run.workers.length!==index||!stage.sources.includes(row.address)||
      !safeSource(row.address)||typeof row.text!=="string"||!row.text.trim()||row.text.length>1320||
      encoder.encode(row.text).length>1320||transferText(row.text)||run.materials.has(row.id))continue;
    run.materials.set(row.id,{address:row.address,text:row.text});
    stage.labels.push("["+row.id+"]");
    if(row.shortened===true)run.reduced=true;
  }
  if(result.materialsReduced===true||stage.labels.length!==result.researchMaterials.length)run.reduced=true;
}
function keepResearch(message,run) {
  if(!run.temporary) {
    let count=0;
    for(const match of message.text.matchAll(/\[(S[0-9]{1,6})\]/g)) {
      if(++count>512){run.limited=true;break;}
      const id=match[1],material=run.materials.get(id);
      if(material)material.matched=true;
      else if(run.unmatched.size<12)run.unmatched.add(id);
      else if(!run.unmatched.has(id))run.limited=true;
    }
  }
  researchRuns.set(message,run);
  if(researchRuns.size>3)researchRuns.delete(researchRuns.keys().next().value);
}
function researchMaterials(message,run) {
  if(run.temporary)return [];
  const rows=[heading("researchMaterials")];
  if(run.unmatched.size)rows.push(dom("p",{class:"error"},t("researchUnmatched")+" · "+
    [...run.unmatched].map(id=>"["+id+"]").join(", ")));
  if(run.limited)rows.push(muted("researchPartialScan"));
  if(run.reduced)rows.push(muted("researchReduced"));
  if(!run.materials.size)rows.push(muted("researchNoExcerpts"));
  const ordered=[...run.materials].sort(([a],[b])=>Number(a.slice(1))-Number(b.slice(1)));
  for(const [id,material] of ordered) {
    const view=dom("details",{class:"card material-preview"},
      dom("summary",{dir:"ltr"},"["+id+"] "+material.address));
    const body=dom("div");
    view.append(body);
    view.addEventListener("toggle",()=>{
      if(!view.open||researchRuns.get(message)!==run||!panel.open)return replace(body);
      replace(body,material.matched?muted("researchCited"):null,
        dom("pre",{class:"note",tabIndex:0,dir:"auto"},material.text));
    });
    rows.push(view);
  }
  return rows;
}

function showResearch(message) {
  const run=researchRuns.get(message);
  if(!run||!state.messages.includes(message))return;
  const row=(label,stage,index=-1)=>{
    const metrics=[];
    const add=(key,value)=>metrics.push(dom("span",{},t(key)+" · "+value));
    if(stage!==run.merge) {
      add("researchAttempts",stage.model);
      if(stage.search)add("researchQueries",stage.search);
      if(stage.declined)add("researchDeclined",stage.declined);
      if(stage.results)add("researchResults",stage.results);
      if(stage.reported)add("researchReported",stage.reported);
      for(const [field,key] of [["inputTokens","researchTokensIn"],["outputTokens","researchTokensOut"],
          ["totalTokens","researchTokens"],["cachedTokens","researchHits"],["cacheMissTokens","researchMisses"]])
        if(field in stage.usage)add(key,stage.usage[field]);
    }
    const sources=stage.sources.map(address=>dom("button",{type:"button",class:"source-link",
      "aria-label":t("copyLink")+" · "+address,onclick:safe(()=>copy(address))},
      icon("copy",16),dom("span",{dir:"ltr"},address)));
    return dom("section",{class:"card research-stage"},
      dom("h3",{},label+" · "+t(stage.status)),
      run.topics[index]?dom("p",{dir:"auto"},topicLabel(run.topics[index],index)):null,
      stage.error?dom("p",{class:"error"},stage.fetch404?t("deepSeekFetch404"):
        stage.searchUnusable?t("searchUnusable"):reason({error:stage.error})):null,
      stage.shortened?muted("workerShortened"):null,
      metrics.length?dom("div",{class:"research-stats"},...metrics):null,
      sources.length?heading("researchSources"):null,...sources);
  };
  const all=[...run.workers,run.final];
  const count=key=>all.reduce((sum,r)=>sum+r[key],0);
  const summary=[t("researchAttempts")+" · "+count("model"),t("researchQueries")+" · "+count("search")];
  page(t("researchDetails"),[dom("strong",{},summary.join("  /  ")),muted("researchQuota"),
    workerCard(run.worker),
    run.source?dom("p",{},t("researchSource")+" · "+run.source):null,
    muted("researchSession"),run.temporary?muted("researchPrivate"):run.allowed?muted("researchSourceNote"):null,
    ...run.workers.map((stage,i)=>row(t("researchReview")+" "+(i+1),stage,i)),
    row(t("researchMerge"),run.merge),row(t("researchSynthesis"),run.final),
    ...researchMaterials(message,run)],null,"research-context");
}
function researchButton(message) {
  const run=researchRuns.get(message);
  if(!run)return null;
  const done=run.workers.filter(r=>r.status==="researchComplete").length;
  const title=t("researchDetails")+" · "+done+" / "+run.workers.length;
  return dom("button",{type:"button",class:"context-button research-button","aria-haspopup":"dialog",
    "aria-label":title,onclick:safe(()=>showResearch(message))},icon("research",15),dom("span",{},title));
}

async function chooseResearch() {
  if(state.offlineDemo)throw {error:"local_conversation"};
  if(confirming||running) {notify(t("errorBusy"));return;}
  if(selectedImage) {notify(t("imageResearch"));return;}
  closePanel();
  if(research){clearResearch();renderControls();}
  else await editResearch();
}
function addMenu() {
  if(state.offlineDemo) {
    page(t("more"),[group(item("attach",t("attach"),attach),
      item("temporary",t(state.temporary?"normal":"temporary"),()=>freshChat(!state.temporary)),
      item("flag",t("reportAI"),reportAI),item("shield",t("privacyPolicy"),privacyPolicy),
      item("new",t("endDemo"),endDemo))]);
    return;
  }
  const model=service(),options=chatCapabilities();
  const image=options.ready&&!localChat()&&!research&&!running&&!picking&&model.images&&visionProvider(model.provider);
  const list=[image?item("image",t("attachImage"),attachImage):null,item("attach",t("attach"),attach),
    options.ready&&!selectedImage&&!running?item("research",t("research"),chooseResearch,"",research):null,
    options.any?item("toolbox",t("chatTools"),()=>chatTools(addMenu)):null,
    ordinaryAudio()?item("mic",t(archiveAudio()?"archiveTitle":"clipTitle"),()=>openRecordings(addMenu)):null,
    archiveAudio()&&platform.dictation?item("mic",t("clipSystem"),()=>{
      if(!archiveAudio()||document.hidden||navigationBusy())return;
      closePanel();
      return startListening(false,0,true);
    }):null,
    item("memory",t("memory"),()=>memories(addMenu)),
    platform.platform==="android"?item("shield",t("startDemo"),startDemo):null,
    item("temporary",t(state.temporary?"normal":"temporary"),()=>freshChat(!state.temporary)),
    item("settings",t("settings"),settings)];
  page(t("more"),[group(...list)]);
}
// selectedFile is the entire attachment visible to the send path. Only a
// pending excerpt has a separate, short-lived source to restore or reselect.
let fileRevision=0,fileRequest=null,fileSource=null,fileCharacters=0;
function setTextFile(text="",source=null) {
  fileRevision++;
  fileRequest=null;
  fileSource=source;
  selectedFile=text;
  fileCharacters=0;
  for(const _ of text)fileCharacters++;
}
function fileSummary() {
  return t(fileSource?"attachmentExcerpt":"attachment")+" · "+tokenCount(fileCharacters)+" "+t("characters");
}
function fileControls() {
  const revision=fileRevision,summary=fileSummary();
  return dom("div",{class:"text-attachment"},
    dom("button",{type:"button",class:"control",title:t("reviewAttachment"),"aria-label":t("reviewAttachment"),
      "aria-description":summary,"aria-haspopup":"dialog",onclick:safe(()=>{
        if(revision===fileRevision&&!fileRequest&&!confirming&&!listening&&!panel.open&&!confirmation.open)
          reviewFile();
      })},icon("attach",15),label(summary),icon("right",14)),
    ico("close",t("removeAttachment"),()=>{
      if(revision!==fileRevision||confirming||confirmation.open)return;
      if(panel.open&&panel.classList.contains("file-review"))closePanel();
      setTextFile();renderControls();
    }));
}
async function attach() {
  if(confirming||picking)throw {error:"busy"};
  closePanel();
  navigationRevision++;
  const thread=state,ticket=fileRequest={};
  const current=()=>ticket===fileRequest&&thread===state;
  autoSize();
  try {
    const text=await rpc("open",thread.offlineDemo?{offlineDemo:true}:{}).catch(error=>{
      if(current())throw error;
    });
    if(!current()||!text)return;
    if(transferText(text))throw {error:"transferWrongPicker"};
    if(typeof text!=="string"||/[\0\ud800-\udfff]/u.test(text))throw {error:"file"};
    if(exceedsBytes(text,256*1024))throw {error:"large"};
    setTextFile(text);
    renderControls();
    $("draft").focus();
  } finally {
    if(ticket===fileRequest){fileRequest=null;autoSize();}
  }
}
function clearFileReview() {
  if(!panel.classList.contains("file-review"))return;
  for(const tag of ["textarea","input"]) {
    const field=panel.querySelector(tag);
    if(field)field.value="";
  }
}
// Textarea offsets are UTF-16 with LF newlines. Convert only on acceptance,
// retaining every original CRLF, lone CR, space and supplementary character.
function fileSlice(text,start,end) {
  for(let at=text.indexOf("\r\n");at>=0&&at<end;at=text.indexOf("\r\n",at+2)) {
    if(at<start)start++;
    end++;
  }
  // Avoid retaining the full backing string through a short, saved slice.
  return new TextDecoder("utf-8",{ignoreBOM:true}).decode(new TextEncoder().encode(text.slice(start,end)));
}
function fileCharacterBoundary(text) {
  const segments=typeof Intl.Segmenter==="function"&&new Intl.Segmenter().segment(text);
  const boundary=i=>{
    if(!i||i===text.length)return true;
    if(segments?.containing)return segments.containing(i)?.index===i;
    // Older WebViews have no grapheme iterator. Never split UTF-16 pairs,
    // combining marks, emoji modifiers, flags or a joined emoji.
    if(/^\p{Regional_Indicator}/u.test(text.slice(i,i+2))) {
      let count=0;
      for(let j=i-2;j>=0&&/^\p{Regional_Indicator}$/u.test(text.slice(j,j+2));j-=2)count++;
      if(count%2)return false;
    }
    return text[i-1]!=="\u200d"&&!/^[\udc00-\udfff\u200d\p{M}\p{Emoji_Modifier}\u{e0020}-\u{e007f}]/u.test(text.slice(i,i+2));
  };
  return boundary;
}
function wholeFileCharacters(text,start,end) {
  const boundary=fileCharacterBoundary(text);
  return boundary(start)&&boundary(end);
}
// Native ranges are UTF-16 positions in the reviewed string. WebView text
// controls use LF. Trim a cut grapheme inward without crossing the selection.
function attachmentMatches(value,ranges,start,end) {
  if(!Array.isArray(ranges)||ranges.length>3||start<0||end>value.length||end<=start)return [];
  const result=[],boundary=fileCharacterBoundary(value);
  for(const item of ranges) {
    if(!Number.isSafeInteger(item?.start)||!Number.isSafeInteger(item?.end)||item.start<0||
       item.end<=item.start||item.end>end-start||item.end-item.start>1024)return [];
    if(!Number.isSafeInteger(item.matchStart)||!Number.isSafeInteger(item.matchEnd)||
       item.matchStart<item.start||item.matchStart>=item.matchEnd||item.matchEnd>item.end)return [];
    let a=start+item.start,b=start+item.end;
    // Very long combining sequences can make a whole snippet unusable.
    // Never extend the candidate into text the user did not attach.
    for(let i=0;i<32&&a<b&&!boundary(a);i++)a++;
    for(let i=0;i<32&&a<b&&!boundary(b);i++)b--;
    if(a>=b||!boundary(a)||!boundary(b)||!value.slice(a,b).trim())continue;
    if(result.some(([left,right])=>a<right&&left<b))return [];
    let focus=Math.max(a,start+item.matchStart);
    if(focus>=b||start+item.matchEnd<=a)continue;
    for(let i=0;i<32&&focus>a&&!boundary(focus);i++)focus--;
    if(boundary(focus))result.push([a,b,focus]);
  }
  return result;
}
function reviewFile() {
  const version=fileRevision,original=()=>fileSource?.text??selectedFile;
  const live=()=>panel.open&&revision===panelRevision&&version===fileRevision&&!fileRequest&&!confirming;
  const area=dom("textarea",{class:"file-text",readOnly:true,spellcheck:false,autocomplete:"off",dir:"auto",
    value:original().replace(/\r\n?/g,"\n"),"aria-label":t("reviewAttachment")});
  const find=input("",t("findAttachment"),{type:"search",class:"text-field",maxLength:512,"aria-label":t("findAttachment")});
  const status=dom("span",{role:"status",class:"file-status"});
  const commit=(text,source)=>{
    if(!live())return;
    if(transferText(text))throw {error:"transferWrongPicker"};
    setTextFile(text,source);
    closePanel();renderControls();
  };
  const apply=action(t("useSelection"),()=>{
    if(!live())return;
    const {value,selectionStart:start,selectionEnd:end}=area;
    if(!(end>start)||!value.slice(start,end).trim()||!wholeFileCharacters(value,start,end)){
      status.textContent=t("fileWholeCharacter");return;
    }
    const text=original();
    if(value!==text.replace(/\r\n?/g,"\n"))throw {error:"consent"};
    if(!start&&end===value.length)return commit(text);
    const at=suggestions?.[index]?.[2];
    const focus=at>=start&&at<end?at:start;
    commit(fileSlice(text,start,end),{text,start,end,focus});
  },"primary");
  const restore=fileSource?action(t("restoreFullText"),()=>commit(original()),"secondary"):null;
  const changed=()=>{apply.disabled=area.selectionStart>=area.selectionEnd;};
  for(const event of ["select","selectionchange","keyup","pointerup"])area.addEventListener(event,changed);
  const select=(start,end,focus=start)=>{
    // Reveal the hit first. A contextual passage can be taller than the
    // viewport, especially in documents with many short lines.
    if(document.activeElement===area)area.blur();
    area.setSelectionRange(focus,focus);
    area.focus();
    area.setSelectionRange(start,end);
    changed();
  };
  let hits=null,cursor=-1;
  let suggestions=null,index=-1,request=0;
  const thread=state,initialDraft=$("draft").value,editor=navigationRevision;
  const question=initialDraft.trim();
  const validDraft=()=>live()&&thread===state&&editor===navigationRevision&&
    initialDraft===$("draft").value&&!listening&&!document.hidden;
  const locate=question?action(t("findFromQuestion"),async()=>{
    if(!validDraft()||locate.disabled)return;
    if(suggestions?.length){jump(1);return;}
    if(exceedsBytes(question,1024)||/[\0\ud800-\udfff]/u.test(question)||transferText(question)) {
      status.textContent=t("fileShorterQuery");return;
    }
    const text=selectedFile.replace(/\r\n?/g,"\n");
    const base=fileSource?.start??0,end=fileSource?.end??area.value.length;
    if(!text||area.value.slice(base,end)!==text)throw {error:"consent"};
    const ticket=++request,left=area.selectionStart,right=area.selectionEnd,term=find.value;
    const current=()=>ticket===request&&validDraft()&&find.value===term&&
      left===area.selectionStart&&right===area.selectionEnd&&area.value.slice(base,end)===text;
    locate.disabled=true;
    try {
      const ranges=await rpc("attachment.locate",{text,query:question});
      if(!current())return;
      const matches=attachmentMatches(area.value,ranges,base,end);
      if(!matches.length){status.textContent=t("noSuggestedPassage");return;}
      find.value="";hits=null;cursor=-1;
      suggestions=matches;index=-1;
      previous.disabled=next.disabled=matches.length<2;
      jump(1);
    } catch(error) {if(current())throw error;}
    finally {if(live())locate.disabled=false;}
  },"secondary file-locate","search"):null;
  const hint=dom("div",{class:"file-suggestion",hidden:true},t("checkSuggestedPassage"));
  const scopeHint=locate&&fileSource?dom("div",{class:"file-suggestion"},t("fileSuggestionScope")):null;
  for(const event of ["pointerdown","keydown","beforeinput"])area.addEventListener(event,()=>{request++;});
  function jump(step) {
    if(!live())return;
    if(suggestions?.length&&!find.value) {
      if(!validDraft())return;
      index=index<0?(step>0?0:suggestions.length-1):(index+step+suggestions.length)%suggestions.length;
      hint.hidden=false;
      if(scopeHint)scopeHint.hidden=true;
      status.textContent=t("suggestedPassage")+" · "+tokenCount(index+1)+" / "+tokenCount(suggestions.length);
      select(...suggestions[index]);
      return;
    }
    if(!find.value||find.value.length>512)return;
    if(!hits) {
      const pattern=new RegExp(find.value.replace(/[.*+?^$(){}|[\]\\]/g,"\\$&"),"giu");
      const value=area.value,offsets=new Uint32Array(Math.floor(value.length/find.value.length));
      let count=0,match;
      while((match=pattern.exec(value)))offsets[count++]=match.index;
      hits=offsets.subarray(0,count);
    }
    if(!hits.length){status.textContent=t("none");return;}
    cursor=cursor<0?(step>0?0:hits.length-1):(cursor+step+hits.length)%hits.length;
    status.textContent=tokenCount(cursor+1)+" / "+tokenCount(hits.length);
    select(hits[cursor],hits[cursor]+find.value.length);
  }
  const previous=ico("back",t("filePrevious"),()=>jump(-1)),next=ico("right",t("fileNext"),()=>jump(1));
  previous.disabled=next.disabled=true;
  find.addEventListener("input",()=>{
    request++;suggestions=null;index=-1;hint.hidden=true;
    if(scopeHint)scopeHint.hidden=!!find.value;
    cursor=-1;hits=null;status.textContent="";
    area.setSelectionRange(0,0);changed();
    previous.disabled=next.disabled=!find.value;
  });
  find.addEventListener("keydown",e=>{
    if(e.key==="Enter"&&!e.isComposing){e.preventDefault();jump(e.shiftKey?-1:1);}
  });
  page(t("reviewAttachment"),[dom("div",{class:"file-find"},find,previous,next),
    dom("div",{class:"file-meta"},dom("span",{},fileSummary()),locate,status),scopeHint,hint,area,
    dom("div",{class:"file-use"},restore,apply)],null,"file-review");
  const revision=panelRevision;
  if(fileSource)select(fileSource.start,fileSource.end,fileSource.focus);
  else {area.setSelectionRange(0,0);changed();}
}
// Track only ranges in this draft, never transcripts in recording metadata.
// Edits invalidate them. A reviewed retry can replace its own insertion.
const draftClips=new Map();
async function paste(text,focus=true,clip=null) {
  if(!initialized){initialShare=text;return;}
  if(typeof text!=="string" || !text)return;
  if(transferText(text)){notify(t("transferWrongPicker"));return;}
  const existing=$("draft").value,range=clip&&draftClips.get(clip);
  if(clip)text=text.replace(/\r\n?/g,"\n");
  const before=range?existing.slice(0,range.start):existing?existing+"\n":"";
  const next=before+text+(range?existing.slice(range.end):"");
  if(exceedsBytes(JSON.stringify(next),contextByteLimit)){notify(t("contextMessage"));return;}
  $("draft").value=next;
  if(clip) {
    if(range)for(const other of draftClips.values())if(other.start>=range.end) {
      other.start+=next.length-existing.length;
      other.end+=next.length-existing.length;
    }
    draftClips.set(clip,{start:before.length,end:before.length+text.length});
  }
  autoSize();
  if(focus)$("draft").focus();
  return true;
}
// A history view alone never opts a recognizer into recording. Only a
// versioned host can receive an explicit ordinary-chat archive request.
let recordingView=null,recentRecording=null,pendingRecording=null;
const androidArchive=()=>platform.platform==="android"&&platform.archiveDictation===1;
const androidClip=value=>typeof value?.clip==="string"&&typeof value.partial==="boolean"&&
  /^take_[1-9][0-9]{0,15}_[1-9][0-9]{0,5}_[01]_[0-9a-f]{32}$/.test(value.clip)&&
  Number(value.clip.split("_")[2])<=960000&&value.partial===(value.clip.split("_")[3]==="1");
const windowsArchive=()=>platform.platform==="windows"&&platform.archiveDictation===1;
const ordinaryAudio=()=>(platform.platform==="android"||windowsArchive())&&platform.recordings===true&&state&&
  !state.temporary&&!state.private&&!state.privateMode&&!state.calculator&&!localChat();
const archiveAudio=()=>(windowsArchive()||androidArchive())&&ordinaryAudio();
const canDictate=()=>platform.dictation===true||!!(androidArchive()&&archiveAudio());
function leaveRecordings() {
  const current=recordingView;
  if(!current)return;
  recordingView=null;
  current.prompt?.cancel?.();
  void rpc("recordings",{action:"close",view:current.view}).catch(()=>{});
}
function hideRecordings() {
  if(recordingView)closePanel();
}
async function openRecordings(up) {
  if(!ordinaryAudio()||document.hidden||navigationBusy()||confirmation.open||recordingView)return;
  stopSpeaking();
  const container=dom("div",{class:"recording-list"},muted("loading"));
  page(t(archiveAudio()?"archiveTitle":"clipTitle"),[container],up,"recordings");
  const ctx=recordingView={view:uuid(),thread:state,revision:panelRevision};
  let generation=0,offset=0,busy=false;
  const live=()=>recordingView===ctx&&panel.open&&ctx.revision===panelRevision&&
    state===ctx.thread&&ordinaryAudio()&&!document.hidden;
  const request=(action,fields={},events=null,tracker=null)=>{
    if(!live())throw {error:"cancelled"};
    return rpc("recordings",{view:ctx.view,temporary:false,private:false,localOnly:false,
      ...fields,action},events,tracker);
  };
  const show=items=>{
    generation++;
    replace(container,...items);
    panel.querySelector(".panel-body").scrollTop=0;
  };
  const stamp=row=>new Date(row.saved).toLocaleString(locales[locale]);
  const duration=count=>(count/16000).toFixed(1)+" s";
  const message=e=>known(voiceErrors,e?.error)?t(voiceErrors[e.error]):reason(e);
  const confirm=async(title,body,yes)=>{
    const prompt=ctx.prompt={live};
    try{return await ask(t(title),body,t(yes),t("cancel"),true,prompt)&&live();}
    finally{ctx.prompt=null;}
  };
  const button=(key,fn,style="secondary",symbol="")=>{
    const target=generation+1;
    return action(t(key),()=>{if(live()&&!busy&&generation===target)return fn();},style,symbol);
  };
  async function run(op,row) {
    if(!live()||busy)return;
    busy=true;
    const record=op==="record",tracker=new Set();
    const status=dom("strong",{role:"status"},t(record?"voiceStarting":op==="play"?"clipPlaying":"voiceProcessing"));
    const clock=dom("span",{},row?duration(row.samples):"");
    let ending=false;
    async function end(cancel) {
      const target=[...tracker][0];
      if(!live()||ending||!target)return;
      ending=true;
      stop.disabled=save.disabled=true;
      status.textContent=t(record&&!cancel?"clipSaving":"stop");
      try {await request("end",{target,cancel});}
      catch(e) {if(live()&&tracker.size){hideRecordings();report(e);}}
    }
    const stop=action(t(record?"cancel":"stop"),()=>end(true));
    const save=action(t("clipFinish"),()=>end(false),"primary");
    save.disabled=true;
    show([row?dom("p",{},stamp(row)):null,dom("div",{class:"card"},status,clock,
      dom("div",{class:"button-row"},stop,record?save:null)),record?muted("clipWhileRecording"):null]);
    let text=null,notice="";
    try {
      const value=await request(op,row?{clip:row.clip}:{},({event,value})=>{
        if(!live()||!record)return;
        if(event==="voicePermission"){status.textContent=t("errorPermission");return;}
        if(event==="saveFailed")ending=false;
        if(ending||!Number.isSafeInteger(value)||value<1||value>960000)return;
        const labels={samples:"clipRecording",limit:"clipLimit",interrupted:"clipInterrupted",saveFailed:"clipSaveFailed"};
        if(!known(labels,event))return;
        clock.textContent=duration(value);
        status.textContent=t(labels[event]);
        stop.disabled=save.disabled=false;
      },tracker);
      if(record&&value===true)notice=t("clipSaved");
      if(op==="retry"&&typeof value==="string"&&value.trim()&&value.length<=16384&&!transferText(value))text=value;
    } catch(e) {
      if(e?.error!=="cancelled")notice=e?.error==="dictation_granted"?t("clipGranted"):message(e);
      // The permission sheet can close the view. A grant never starts capture.
      if(!live()&&record&&!recordingView&&state===ctx.thread&&ordinaryAudio()&&!document.hidden&&
          ["dictation_granted","permission"].includes(e?.error))notify(notice);
    }
    if(!live())return;
    busy=false;
    if(text) {
      const editor=dom("textarea",{value:text,rows:5,maxLength:16384,dir:"auto"});
      const clip=androidArchive()?row.clip:null,range=clip&&draftClips.get(clip);
      show([field(t("clipText"),editor),muted(range?"archiveReplaceNote":"clipDraftNote"),dom("div",{class:"button-row"},
        button("cancel",()=>load()),button(range?"archiveReplace":"clipUse",async()=>{
          if(navigationBusy()||!editor.value.trim()||editor.value.length>16384)return;
          if(clip&&draftClips.get(clip)!==range)return load();
          busy=true;
          try {if(await paste(editor.value,false,clip)&&live())closePanel();}
          finally {busy=false;}
        },"primary"))]);
    } else await load(record?0:offset,false,notice);
  }
  function editPeriod(minutes) {
    const scale=minutes%1440===0?1440:minutes%60===0?60:1;
    const number=input(String(minutes/scale||1),"",{type:"text",inputMode:"numeric",maxLength:10});
    const unit=select([["1",t("clipMinutes")],["60",t("clipHours")],["1440",t("clipDays")]],String(scale));
    const fields=dom("div",{hidden:!minutes},field(t("clipAmount"),number),field(t("clipUnit"),unit));
    let enabled=minutes>0;
    const automatic=toggle("clipAuto",enabled,v=>{enabled=v;fields.hidden=!v;});
    show([automatic,fields,muted("clipExpiry"),dom("div",{class:"button-row"},
      button("cancel",()=>load()),button("save",async()=>{
        const amount=number.value.trim(),next=enabled?Number(amount)*Number(unit.value):0;
        if(enabled&&(!/^[1-9][0-9]{0,9}$/.test(amount)||!Number.isSafeInteger(next)||next>2147483647||
          !["1","60","1440"].includes(unit.value))) {notify(t("clipInvalid"));return;}
        const tighter=next>0&&(!minutes||next<minutes);
        busy=true;
        try {
          if(tighter&&!await confirm("clipApplyTitle",[dom("p",{},amount+" "+
            t(unit.value==="1"?"clipMinutes":unit.value==="60"?"clipHours":"clipDays")),muted("clipApplyNote")],"clipApply"))return;
          await request("period",{minutes:next,previous:minutes,confirm:tighter});
        } finally {busy=false;}
        if(live())await load(0);
      },"primary"))]);
  }
  async function remove(row) {
    busy=true;
    try {
      if(!await confirm("clipDeleteTitle",[dom("p",{},stamp(row)+" · "+duration(row.samples)),muted("clipDeleteNote")],"delete"))return;
      await request("delete",{clip:row.clip,confirm:true});
      draftClips.delete(row.clip);
      if(recentRecording?.clip===row.clip){recentRecording=null;renderControls();}
    } finally {busy=false;}
    if(live())await load();
  }
  async function load(start=offset,opening=false,notice="") {
    if(!live()||busy)return;
    busy=true;
    try {
      const data=await request(opening?"open":"list",opening?{locale:locales[locale]}:{offset:start});
      if(!live())return;
      offset=data.offset;
      if(recentRecording&&!offset&&!data.more&&!data.rows.some(row=>row.clip===recentRecording.clip)){
        recentRecording=null;renderControls();
      }
      const minutes=data.minutes;
      const period=minutes?minutes%1440===0?(minutes/1440)+" "+t("clipDays"):
        minutes%60===0?(minutes/60)+" "+t("clipHours"):minutes+" "+t("clipMinutes"):t("clipForever");
      const rows=data.rows.map(row=>dom("div",{class:"card"},dom("strong",{},stamp(row)),
        dom("span",{},duration(row.samples)+(row.partial?" · "+t("clipPartial"):"")),
        dom("div",{class:"button-row"},button("clipListen",()=>run("play",row),"secondary","talk"),
          data.retry===true?button("clipRetry",()=>run("retry",row)):null,
          button("delete",()=>remove(row),"secondary danger"))));
      const edit=button("clipKeep",()=>editPeriod(minutes),"secondary stretch","time");
      show([notice?dom("p",{role:"status"},notice):null,muted(archiveAudio()?"archiveGuide":"clipNote"),
        windowsArchive()?(data.retry===true?null:muted("archivePack")):muted(data.retry===true?"clipAvailable":"clipUnsupported"),
        windowsArchive()?null:button("clipStart",()=>run("record"),"primary stretch","mic"),edit,
        dom("span",{class:"muted"},period),heading("clipHistory"),...rows,rows.length?null:muted("clipEmpty"),
        dom("div",{class:"button-row"},offset?button("clipNewer",()=>load(Math.max(0,offset-40))):null,
          data.more?button("clipOlder",()=>load(offset+40)):null)]);
    } catch(e) {if(live()){hideRecordings();report(e);}}
    finally {busy=false;}
  }
  ctx.refresh=()=>{if(!busy&&container.querySelector(".card"))void load();};
  await load(0,true);
}

// A live system recognizer can supply real interim text. A finite stream can only return finals.
const voiceErrors={
  permission:"errorPermission",dictation_granted:"voiceGranted",dictation_audio:"voiceInput",
  dictation_language:"voiceLanguage",dictation_silent:"voiceSilent",dictation_unmatched:"voiceUnclear",
  dictation:"errorDictation",busy:"errorBusy",dictation_service:"voiceService",recording_io:"clipStorage",
  recording_unsupported:"clipUnsupported"
};
let dictationReview=null,composingDraft=false;
function clearDictation() {
  if(listening)void stopListening(true,false);
  if(!dictationReview)return;
  dictationReview=null;
  $("dictation").hidden=true;
  replace($("dictation"));
}
function reviewDictation(session,message) {
  const box=$("dictation");
  const review=dictationReview={thread:state,text:session.partial};
  box.className="review";
  replace(box,dom("strong",{role:"status"},message),dom("div",{class:"voice-preview",dir:"auto"},review.text),
    dom("div",{class:"button-row"},action(t("close"),()=>{
      if(dictationReview===review)clearDictation();
    }),action(t("voiceUse"),async()=>{
      if(dictationReview!==review||state!==review.thread||localChat()||navigationBusy()||document.hidden)return;
      if(await paste(review.text)&&dictationReview===review)clearDictation();
    },"primary")));
  box.hidden=false;
}
function dictationTime(session) {
  if(session.android) {
    if(!session.samples)return;
    const tenths=Math.floor(session.samples/1600);
    session.clock.textContent=Math.floor(tenths/600)+":"+String(Math.floor(tenths/10)%60).padStart(2,"0")+"."+tenths%10;
    return;
  }
  if(session.started===undefined)return;
  const seconds=Math.floor(((session.ended??performance.now())-session.started)/1000);
  session.clock.textContent=Math.floor(seconds/60)+":"+String(seconds%60).padStart(2,"0");
}
function paintDictation(session) {
  const {title,hint,preview,armed,held}=session;
  $("dictation").classList.toggle("cancelling",armed);
  const label=armed?t("voiceCancel"):session.releaseNotice||session.failure||t(session.text?"voiceReady":session.finishing?
    session.android?(session.saveFailed?"archiveLost":session.saved?"archiveTranscribing":"clipSaving"):
    "voiceProcessing":session.heard?"voiceHeard":session.started===undefined?"voiceStarting":"listening");
  if(title.textContent!==label)title.textContent=label;
  hint.textContent=held?t(armed?"voiceResume":session.archive?"archiveRelease":"voiceRelease"):session.archive&&!session.finishing?
    t(session.android?"archiveTap":"archiveStop"):session.locale;
  if(session.android) {
    $("dictation").classList.toggle("retry-save",!!session.saveFailed);
    session.actions.hidden=held||session.awaitingPermission;
    session.discard.hidden=!!session.saved;
    session.retry.hidden=!session.saveFailed;
    session.skip.hidden=!session.saved;
  }
  const words=session.text||session.partial||(held?session.locale:"");
  if(preview.textContent!==words) {
    preview.textContent=words;
    preview.scrollLeft=preview.scrollWidth;
  }
  dictationTime(session);
}
function stopClock(session) {
  if(session.ended===undefined)session.ended=performance.now();
  clearTimeout(session.tick);
  clearTimeout(session.fade);
  session.level.textContent="";
  session.finishing=true;
}
function voiceEvent(session,{event,value}) {
  if(session!==listening||localChat()||session.done||document.hidden&&!session.android)return;
  if(session.archive) {
    if(!archiveAudio()||state!==session.thread)return;
    if(session.android) {
      if(["voiceSamples","voiceEnd","voiceSaveFailed"].includes(event)&&Number.isSafeInteger(value)&&
         value>0&&value<=960000&&value>=(session.samples||0))session.samples=value;
      if(event==="voiceSamples"){dictationTime(session);return;}
      if(event==="voiceExpired"){session.expired=true;session.saved=null;return;}
      if(event==="voiceSaveFailed"&&!session.saved) {
        clearTimeout(session.timeout);
        stopClock(session);
        session.saveFailed=true;
        paintDictation(session);
        renderControls();
        return;
      }
      if(event==="voiceEnd") {
        stopClock(session);
        paintDictation(session);
        renderControls();
      }
    }
    if(event==="voiceStored"&&(session.android?androidClip(value):
       typeof value?.clip==="string"&&/^voice1_[0-9a-f_]{1,73}$/.test(value.clip))) {
      session.saved=value.clip;
      session.partialAudio=value.partial===true;
      if(session.android) {
        stopClock(session);
        session.saveFailed=false;
        clearTimeout(session.timeout);
        session.timeout=setTimeout(()=>expireDictation(session),110000);
        paintDictation(session);
      }
      return;
    }
    if(event==="voiceUnsaved"){session.unsaved=true;return;}
    if(event==="voiceLimit"&&session.held) {
      clearTimeout(session.timeout);
      session.releaseNotice=t(value===true?"archiveInterrupted":"archiveLimit");
      stopClock(session);
      paintDictation(session);
      return;
    }
    if(event==="voiceEnd") {
      clearTimeout(session.timeout);
      session.timeout=setTimeout(()=>expireDictation(session),82000);
    }
    if(event==="dictating")return;
  }
  if(event==="voicePermission") {
    session.title.textContent=t("errorPermission");
    session.awaitingPermission=true;
    if(session.android)session.actions.hidden=true;
    return;
  }
  if(event==="dictating") {
    if(typeof value!=="string"||!value.trim()||value.length>16384||transferText(value))return;
    session.partial=value;
    session.heard=true;
  } else if(session.finishing)return;
  else if(event==="voiceEnd")stopClock(session);
  else if(event==="voiceSpeech")session.heard=true;
  else if(event==="voiceLevel"&&Number.isFinite(value)) {
    session.level.textContent=Math.round(value)+(platform.platform==="android"&&!session.android?" dB":"%");
    clearTimeout(session.fade);
    session.fade=setTimeout(()=>session.level.textContent="",550);
  } else if(event!=="voiceReady")return;
  if(!session.finishing&&session.started===undefined) {
    session.started=performance.now();
    const tick=()=>{
      if(session!==listening||session.finishing)return;
      dictationTime(session);
      session.tick=setTimeout(tick,250);
    };
    if(!session.android)tick();
  }
  paintDictation(session);
}
function completeDictation(session,cancel=false) {
  if(session!==listening)return;
  stopClock(session);
  clearTimeout(session.timeout);
  listening=null;
  const box=$("dictation");
  box.hidden=true;
  replace(box);
  const same=state===session.thread&&!localChat()&&(!session.archive||archiveAudio());
  const current=!cancel&&same&&!document.hidden&&(!session.android||!panel.open&&!confirmation.open);
  if(session.android&&same&&!session.discarded&&!session.expired) {
    if(session.saved)recentRecording={thread:state.id,clip:session.saved};
    else if(cancel&&session.target&&!session.awaitingPermission)
      pendingRecording={thread:state,id:session.target};
  } else if(current&&session.saved)recentRecording={thread:state.id,clip:session.saved};
  renderControls();
  if(!current)return;
  if(session.text)void paste(session.text,!session.fromHold,session.android?session.saved:null).catch(report);
  if(session.unsaved)notify(t("archiveLost"));
  else if(session.saved&&session.failure)notify(session.partialAudio?t("archiveIncomplete"):
    session.failure+" "+t("archiveSaved"));
  else if(!session.text&&session.partial)reviewDictation(session,session.failure);
  else if(session.failure)notify(session.failure);
}
async function startListening(held=false,anchorY=0,textOnly=false) {
  if(navigationBusy()||document.hidden||composingDraft||panel.open||confirmation.open)return;
  if(localChat()){notify(t("localBoundary"));return;}
  if(textOnly?!platform.dictation:!canDictate()) {notify(t("errorDictation"));return;}
  navigationRevision++;
  clearDictation();
  stopSpeaking();
  const box=$("dictation"),session={held,fromHold:held,thread:state,locale:locales[locale],requests:new Set(),
    armed:false,partial:"",title:dom("span",{role:"status"}),level:dom("span",{class:"voice-level","aria-hidden":true}),
    clock:dom("time"),preview:dom("div",{class:"voice-preview",dir:"auto"}),
    hint:dom("div",{class:"voice-hint"})};
  session.archive=!textOnly&&!!archiveAudio();
  session.android=session.archive&&androidArchive();
  listening=session;
  box.className=session.android?"saved-voice":"";
  if(session.android) {
    pendingRecording=null;
    const choice=(key,fn,style)=>action(t(key),()=>{
      if(session===listening&&!session.held&&!document.hidden)return fn();
    },style);
    session.discard=choice("archiveDiscard",()=>stopListening(true),"secondary danger");
    session.retry=choice("archiveRetrySave",()=>session.saveFailed&&stopListening(false),"primary");
    session.skip=choice("archiveSkip",()=>session.saved&&stopListening(true,false));
    session.actions=dom("div",{class:"button-row"},session.discard,session.retry,session.skip);
  }
  // Reserve the upward cancellation distance above the initial touch even after IME dismissal.
  box.style.setProperty("--voice-anchor",held?Math.max(0,Math.round(anchorY)-96)+"px":"100vh");
  replace(box,dom("div",{class:"voice-status"},icon("mic",18),session.title,spacer(),session.level,session.clock),
    session.preview,session.hint,session.actions||null);
  paintDictation(session);
  box.hidden=false;
  renderControls();
  // A broken host must not leave the composer blocked indefinitely.
  session.timeout=setTimeout(()=>expireDictation(session),75000);
  try {
    const request=session.archive?{locale:session.locale,held,archive:true,temporary:false,private:false,localOnly:false}:
      {locale:session.locale};
    const result=rpc("listen",request,e=>voiceEvent(session,e),session.requests);
    session.target=[...session.requests][0];
    const text=await result;
    if(typeof text==="string"&&text.trim()&&(!session.archive||text.length<=16384&&!transferText(text))&&
        (!session.android||session.saved&&!session.partialAudio&&!session.expired))session.text=text;
    else session.failure=t("voiceUnclear");
  } catch(e) {
    if(e?.error==="cancelled")return completeDictation(session,true);
    session.failure=t(known(voiceErrors,e?.error)?voiceErrors[e.error]:"voiceService");
    if(e?.error==="dictation_language")session.failure+=" "+session.locale;
  }
  if(listening!==session)return;
  // The OS may finalize a phrase before pointer-up. The user can still cancel.
  session.done=true;
  stopClock(session);
  if(session.held)paintDictation(session);
  else completeDictation(session);
}
function expireDictation(session) {
  if(listening!==session)return;
  if(session.done||session.awaitingPermission)return completeDictation(session,true);
  if(session.android) {
    const saved=session.saved;
    void stopListening(true,false);
    notify(saved?t("voiceUnclear")+" "+t("archiveSaved"):t("archiveLost"));
    return;
  }
  for(const target of session.requests) {
    receive({data:{id:target,ok:false,error:"dictation_service"}});
    void rpc("finishListening",{target,cancel:true}).catch(()=>{});
  }
}
async function stopListening(cancel,discard=cancel) {
  const session=listening;
  if(!session)return;
  session.held=false;
  session.armed=false;
  if(cancel) {
    session.discarded=!!discard;
    completeDictation(session,true);
    const targets=session.android&&session.target?[session.target]:session.requests;
    for(const target of targets) {
      receive({data:{id:target,ok:false,error:"cancelled"}});
      void rpc("finishListening",{target,cancel:true,...(session.archive?{discard:!!discard}:{})}).catch(report);
    }
    return;
  }
  if(session.done)return completeDictation(session);
  if(session.finishing&&!session.releaseNotice&&!session.saveFailed||session.awaitingPermission)return;
  session.releaseNotice="";
  session.saveFailed=false;
  stopClock(session);
  paintDictation(session);
  renderControls();
  clearTimeout(session.timeout);
  session.timeout=setTimeout(()=>expireDictation(session),session.archive?82000:10000);
  for(const target of session.requests) {
    try {await rpc("finishListening",{target,cancel:false});}
    catch {expireDictation(session);}
  }
}
function readAloudSettings() {
  const row=toggle("readAloud",preferences.readAloud===true,async enabled=>{
    if(savingReading)return;
    savingReading=true;
    const input=row.querySelector("input");
    input.disabled=true;
    readingRevision++;
    if(!enabled) {
      preferences.readAloud=false;
      if(speaking?.automatic)stopSpeaking();
    }
    try {
      // Automatic playback must never start after an unsuccessful opt-in.
      await writeRecord("prefs",{...preferences,readAloud:enabled});
      preferences.readAloud=enabled;
    } finally {
      savingReading=false;
      const current=panel.querySelector(".read-aloud-setting")?.querySelector("input");
      for(const box of [input,current])if(box) {
        box.disabled=false;
        box.checked=preferences.readAloud===true;
      }
    }
  },platform.platform==="windows"?"readAloudWindows":"readAloudNote");
  row.className+=" read-aloud-setting";
  row.querySelector("input").disabled=savingReading;
  return row;
}
function paintReadButton(button,active) {
  if(!button)return;
  const title=t(active?"stopSpeaking":"speak");
  button.className="ico read-aloud"+(active?" current":"");
  button.setAttribute("aria-label",title);
  button.title=platform.platform==="windows"&&!active?title+" · "+t("windowsVoice"):title;
  replace(button,icon(active?"stop":"talk"));
}
function readAloudButton(message) {
  const owner=state.id;
  const button=ico("talk",t("speak"),()=>{
    if(state.id!==owner)return;
    if(speaking?.message===message)stopSpeaking();
    else beginReading(message,button,false);
  });
  const active=speaking?.message===message;
  if(active)speaking.button=button;
  paintReadButton(button,active);
  return button;
}
function refreshReadingControls() {
  // A wrapped composer chip would move the tapped speaker and the transcript.
  // Keep the header height fixed and leave the draft and its controls attached.
  $("bar").querySelector(".stop-reading").hidden=!speaking;
}
function mayReadAutomatically() {
  return !savingReading&&preferences.readAloud===true&&platform.speech===true&&
    !state.temporary&&!localChat()&&!listening&&!document.hidden;
}
// Reuse markdownView's existing blocks. textContent includes off-screen
// cells and link labels without forcing layout or reading link destinations.
function spokenReply(button) {
  const prose=button?.closest("article")?.querySelector(".prose");
  const lines=[];
  const add=(text,prefix="")=>{if(text?.trim())lines.push(prefix+text);};
  const visit=block=>{
    if(block.localName==="ol"||block.localName==="ul") {
      for(const item of block.children) {
        // The first span is the label. Reading the whole li here would
        // also speak each descendant again, without its explicit number.
        add(item.children[0].textContent,block.localName==="ol"?item.value+". ":"");
        for(let i=1;i<item.children.length;i++)visit(item.children[i]);
      }
    } else if(block.classList.contains("code")) {
      // Exclude the fence language and the copy control.
      add(block.querySelector("pre")?.textContent);
    } else if(block.classList.contains("table")) {
      for(const group of block.querySelector("table").children)
        for(const row of group.children)add(Array.from(row.children,cell=>cell.textContent).join("\t"));
    } else add(block.textContent);
  };
  for(const block of prose?.children||[])visit(block);
  return lines.join("\n");
}
function beginReading(message,button,automatic) {
  if(!state.messages.includes(message)||!message.text?.trim()||localChat()||listening||document.hidden||
    platform.speech===false||(automatic&&(!mayReadAutomatically()||speaking)))return;
  const text=qualifiedText(message,spokenReply(button));
  if(!text.trim())return;
  stopSpeaking();
  const job={message,button,automatic,thread:state.id,requests:new Set()};
  speaking=job;
  paintReadButton(button,true);
  refreshReadingControls();
  const finish=error=>{
    if(speaking!==job)return;
    speaking=null;
    paintReadButton(job.button,false);
    refreshReadingControls();
    if(error)report(error);
  };
  // A successful speak receipt means the last chunk finished. Stop remains
  // available while the engine initializes and while it is producing sound.
  void rpc("speak",{text,locale:locales[locale],automatic,
    temporary:!!state.temporary},null,job.requests).then(()=>finish(),finish);
}
function stopSpeaking() {
  readingRevision++;
  const job=speaking;
  if(!job)return;
  speaking=null;
  paintReadButton(job.button,false);
  for(const target of job.requests) {
    // A stopped or destroyed host may never post its terminal receipt.
    // Retire only this exact RPC so no stale event owns the next button.
    receive({data:{id:target,ok:false,error:"cancelled"}});
    void rpc("stopSpeaking",{target}).catch(report);
  }
  refreshReadingControls();
}
function autoSize() {
  const draft=$("draft");
  if(!listening) {
    draft.style.height="auto";
    draft.style.height=draft.scrollHeight+"px";
  }
  const send=$("send");
  if(send)send.disabled=!running&&(!!listening||picking||!!fileRequest||confirming||savingChatNotes||(!draft.value.trim()&&!selectedFile&&!selectedImage));
}
function setupInput() {
  const latest=$("latest");
  latest.append(icon("arrow",19));
  latest.addEventListener("click",jumpLatest);
  $("stream").addEventListener("scroll",updateLatest,{passive:true});
  window.addEventListener("resize",updateLatest);
  const draft=$("draft");
  draft.addEventListener("input",()=>{
    // A taller composer shrinks the transcript before the next stream frame.
    // Remember whether the user was following before that geometry changes.
    const height=draft.style.height,follow=state.messages.length&&followTail($("stream"));
    navigationRevision++;
    if(!draft.value)restoredRoute=null;
    clearDictation();
    pendingRecording=null;
    draftClips.clear();
    if(recentRecording){recentRecording=null;renderControls();}
    autoSize();
    if(follow&&height!==draft.style.height)jumpLatest();
  });
  draft.addEventListener("paste",e=>{
    if(transferText(e.clipboardData?.getData("text/plain"))) {
      e.preventDefault();
      notify(t("transferWrongPicker"));
    }
  });
  draft.addEventListener("keydown",e=>{
    if(e.key==="Enter" && !e.shiftKey && !e.isComposing &&
      (platform.platform==="windows" || e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      if(!running)void sendMessage().catch(report);
    }
  });
  // Never intercept a drag on the transcript, a selection, or a control.
  const blank=e=>document.activeElement===draft&&!listening&&!panel.open&&!confirmation.open&&
    e.target.matches?.("main,#stream,#welcome,#messages,#bar,footer,#footnote,#composer,#modes,#actions,#attachment,.offline-actions,.header-actions,main .spacer")&&
    window.getSelection?.()?.isCollapsed!==false;
  document.addEventListener("mousedown",e=>{
    if(!preferences.dismissKeyboard&&e.button===0&&blank(e))e.preventDefault();
  });
  document.addEventListener("click",e=>{
    if(!e.defaultPrevented&&preferences.dismissKeyboard&&blank(e))draft.blur();
  });
  let hold=null,swallowTouch=false;
  function release(e,cancel) {
    if(!hold||(e&&hold.id!==e.pointerId))return;
    const item=hold;
    clearTimeout(item.timer);
    hold=null;
    if(!item.active||listening!==item.session)return;
    const discard=!!(e&&!cancel&&item.start-e.screenY>56);
    void stopListening(cancel||discard,discard).catch(report);
  }
  draft.addEventListener("compositionstart",()=>{navigationRevision++;composingDraft=true;release(null,true);clearDictation();});
  draft.addEventListener("compositionend",()=>composingDraft=false);
  draft.addEventListener("beforeinput",()=>{release(null,true);clearDictation();});
  draft.addEventListener("pointerdown",e=>{
    if(!e.isPrimary){release(null,true);return;}
    swallowTouch=false;
    if(!canDictate()||localChat()||!preferences.hold||navigationBusy()||composingDraft||
       e.button!==0||draft.selectionStart!==draft.selectionEnd)return;
    const item=hold={start:e.screenY,x:e.screenX,id:e.pointerId,thread:state};
    item.timer=setTimeout(()=>{
      if(hold!==item||state!==item.thread||!preferences.hold||navigationBusy()||localChat()||
         document.hidden||composingDraft||draft.selectionStart!==draft.selectionEnd)return;
      void startListening(true,e.clientY).catch(report);
      if(!listening)return;
      item.session=listening;
      item.active=true;
      swallowTouch=e.pointerType==="touch";
      try {draft.setPointerCapture(item.id);} catch {}
      if(preferences.lowerKeyboard&&document.activeElement===draft) {
        // Use the system IME transition. Smooth a single-step resize on older WebViews.
        const composer=draft.closest?.("#composer"),top=composer?.getBoundingClientRect().top;
        draft.blur();
        if(composer?.animate&&!matchMedia("(prefers-reduced-motion: reduce)").matches) {
          const settle=()=>{
            const delta=top-composer.getBoundingClientRect().top;
            if(delta < -70&&listening===item.session)
              composer.animate([{transform:"translateY("+delta+"px)"},{transform:"none"}],
                {duration:190,easing:"ease-out"});
          };
          window.addEventListener("resize",settle,{once:true});
          setTimeout(()=>window.removeEventListener("resize",settle),500);
        }
      }
    },460);
  });
  // Screen coordinates stay anchored to the finger when the IME resizes the WebView.
  document.addEventListener("pointermove",e=>{
    if(!hold||hold.id!==e.pointerId)return;
    const diff=hold.start-e.screenY;
    if(!hold.active) {
      if(Math.hypot(diff,hold.x-e.screenX)>10)release(e,true);
    } else if(hold.session===listening&&listening.armed!==(diff>56)) {
      listening.armed=diff>56;
      paintDictation(listening);
    }
  });
  document.addEventListener("pointerup",e=>release(e,false));
  document.addEventListener("pointercancel",e=>release(e,true));
  draft.addEventListener("lostpointercapture",e=>release(e,true));
  // Leave touch scrolling enabled until the hold is actually recognized.
  draft.addEventListener("touchmove",e=>{
    if(hold?.active&&e.cancelable)e.preventDefault();
  },{passive:false});
  draft.addEventListener("touchend",e=>{
    if(swallowTouch&&e.cancelable)e.preventDefault();
    swallowTouch=false;
  },{passive:false});
  draft.addEventListener("contextmenu",e=>{if(hold?.active)e.preventDefault();});
  window.addEventListener("blur",()=>release(null,!listening?.awaitingPermission));
  $("scrim").addEventListener("click",()=>sidebar(false));
  media.addEventListener("change",()=>{sidebar(!media.matches);renderSidebar();renderControls();});
  night.addEventListener("change",()=>applySettings());
  document.addEventListener("keydown",e=>{
    if(panel.open||confirmation.open)return;
    if(e.key==="Escape") {if(running)void stopRunning();else if(listening)void stopListening(true);else stopSpeaking();return;}
    if((e.ctrlKey||e.metaKey)&&!e.altKey){
      if(e.key.toLowerCase()==="n"){e.preventDefault();void freshChat().catch(report);}
      if(e.key.toLowerCase()==="k"){e.preventDefault();sidebar(true);$("sidebar").querySelector("input").focus();}
      if(e.key===","){e.preventDefault();settings();}
    }
  });
}
async function stopRunning() {
  if(!running)return;
  running.cancelled=true;
  retireTextWait(running);
  $("progress").textContent=t("stopped");
  for(const target of [...running.requests]) {
    inbox.get(target)?.prompt?.cancel?.();
    rpc("cancel",{target}).catch(report);
  }
}
// The native host names both recipients, including their separate routes.
// Escape directional formatting controls so the review cannot hide a suffix.
function webPermission(value) {
  const {service,model}=value.web,read=value.tool==="page_read";
  const device=read&&service.provider==="device-page";
  const card=(s,label)=>dom("div",{class:"recipient"},
    dom("strong",{},t(label)),dom("p",{dir:"ltr"},s.baseURL),
    device&&s===service?null:dom("p",{},[displayWeb(s.name),displayWeb(s.model||formats[s.provider]?.[0]||""),s===service?webAccess(s):""]
      .filter(Boolean).join(" · ")),
    dom("p",{},s.proxyHost?[t("proxy"),displayWeb(s.proxyName),s.proxyHost].join(" · "):t("direct")),
    s.fallback?dom("p",{class:"error"},t("fallbackNote")):null);
  return [card(service,device?"deviceReader":read?"pageRead":"webSearch"),
    dom("pre",{dir:"ltr",class:"web-arguments"},displayWeb(JSON.stringify(value.arguments,null,2))),
    read?muted(device?"deviceReaderNote":"webReadNote"):null,service.provider==="brave"?muted("webBraveNote"):null,
    card(model,"webReturn"),muted("webPrivacy")];
}
function clearStreamText(task) {
  task.partialText="";
  task.unpainted="";
  task.outputRun=null;
  replace($("output"));
}
let streamClusters;
function startTextRun(node,suffix) {
  if(node.length<1024||!suffix)return false;
  // The split only affects text nodes. Never insert a newline or HTML.
  // Keep joined emoji, combining marks and CRLF in the same run.
  const left=node.data.slice(-64);
  if(typeof Intl!=="undefined"&&typeof Intl.Segmenter==="function") {
    if(!streamClusters)streamClusters=new Intl.Segmenter(undefined,{granularity:"grapheme"});
    const pieces=streamClusters.segment(left+suffix.slice(0,64));
    if(typeof pieces.containing==="function")return pieces.containing(left.length)?.index===left.length;
  }
  return /[\n\t ]$/.test(left)&&/^[\x20-\x7e\u3400-\u9fff]/.test(suffix);
}
// Format only settled, single-line paragraphs in the active text node.
// A link, inline code or table affects just that paragraph. After a possible
// fence, leave the remaining stream literal until a reset or final rendering.
function finishLiveParagraphs(output,run,more,follow) {
  if(!run||run.defer||run.count>127||!run.tail.deleteData)return;
  if(more.length>4096){run.defer=true;return;}
  if(run.edge||/[\x60~]/.test(more)) {
    const chunk=(run.edge||"")+more;
    if(/\x60{3}|~{3}/.test(chunk)){run.defer=true;return;}
    run.edge=/[\x60~]$/.test(chunk)?chunk.slice(-2):"";
  }
  if(!more.includes("\n"))return;
  let tail=run.tail.data;
  if(tail.length>4096){run.from=-1;return;}
  const blank=/\r?\n\r?\n/g;
  for(let pass=0;pass<6&&run.count+2<=129;pass++) {
    const start=run.from??0;
    blank.lastIndex=Math.max(0,start);
    const gap=blank.exec(tail);
    if(!gap)return;
    const end=gap.index;
    run.from=blank.lastIndex;
    // A negative offset means the start was in another Text node.
    if(!follow||start<0||end-start>2048)continue;
    const raw=tail.slice(start,end);
    if(/[\n\r\x60\[|]/.test(raw)||!/(?:^#{1,6}\s|\*\*)/.test(raw))continue;
    const node=markdownView(raw).firstElementChild;
    if(!node||!["h2","h3","p"].includes(node.localName)||
       (node.localName==="p"&&!node.querySelector("strong")))continue;
    // Retain the old prefix and its selection. Offsets count raw source units.
    run.tail.deleteData(start,tail.length-start);
    tail=tail.slice(end);
    output.append(node,tail);
    run.prefix+=end;
    run.count+=2;
    run.tail=output.lastChild;
    run.from=gap[0].length;
  }
  // Leave other completed paragraphs untouched. Keep the source offsets
  // even if a provider split a CRLF pair across two frames.
  run.from=Math.max(tail.lastIndexOf("\n\n")+2,tail.lastIndexOf("\n\r\n")+3);
}
function paintStreamText(task,follow) {
  const output=$("output"),run=task.outputRun,more=task.unpainted;
  // Retain previous selectable text. A reset or detached view needs
  // a fresh snapshot, even if its replacement has the same length.
  if(run&&output.firstChild===run.first&&output.lastChild===run.tail&&
      output.childNodes.length===run.count&&run.prefix+run.tail.length+more.length===task.partialText.length) {
    if(startTextRun(run.tail,more)) {
      run.prefix+=run.tail.length;
      output.append(more);
      run.tail=output.lastChild;
      run.count++;
      run.from=-1;
    } else run.tail.appendData(more);
  } else {
    output.textContent=task.partialText;
    const node=output.firstChild;
    task.outputRun=node?.nodeType===3?{first:node,tail:node,prefix:0,count:1,defer:!!run}:null;
  }
  finishLiveParagraphs(output,task.outputRun,more,follow);
  task.unpainted="";
}
function retireTextWait(task) {
  const wait=task.textWait;
  if(!wait)return;
  task.textWait=null;
  if(wait.timer!==undefined)clearTimeout(wait.timer);
}
// Retain just the latest observation while hidden. Returning to the same
// request must neither replay an announcement nor replace a newer phase.
function showTextWait(wait) {
  const task=running;
  if(!wait?.label||wait.timer!==undefined||wait.shown===wait.label||document.hidden||
     task?.textWait!==wait||task.cancelled||task.revoked||!task.requests.has(wait.id))return;
  wait.shown=wait.label;
  wait.status(wait.prefix+t(wait.label));
}
function streamEvent(task,worker=false,stage=null) {
  let webOutcome="",showing=true;
  const status=(text,notice=false)=>{
    showing=!!text&&!notice;
    const progress=$("progress");
    if(progress.textContent===text&&progress.classList.contains("excerpt")===notice)return;
    // A wrapping status can change the extent before the next text frame.
    const mark=captureReading();
    progress.classList.toggle("excerpt",notice);
    progress.textContent=text;
    restoreReading(mark);
  };
  return ({id,event,value})=>{
    if(task!==running||task.cancelled)return;
    if(!worker&&(event==="step"||event==="tool"||event==="permission"||event==="review"||
       event==="webStatus"||event==="reset"))
      retireTextWait(task);
    if(stage)researchEvent(task.review,stage,event,value);
    if(event==="prepared"&&!worker&&!task.noteLookup&&value?.memoryCount===0)task.usesNotes=false;
    if(event==="webPartial"&&value===true)task.webPartial=true;
    if(event==="permission") {
      const current=()=>!value.web||(service()&&task.authorized===permissionKey(task.destination));
      if(!current()){void stopRunning();return;}
      if(value.web&&!worker)status(t("awaitingWebApproval"));
      const review=value.web?webPermission(value):[muted("confirmNote"),
        dom("strong",{},value.service+" · "+value.tool),dom("pre",{},JSON.stringify(value.arguments,null,2))];
      const slot=inbox.get(id);
      const prompt={live:()=>inbox.get(id)?.prompt===prompt&&task===running&&!task.cancelled};
      slot.prompt=prompt;
      void ask(t("confirmation"),review,t("allow"),t("deny"),false,prompt).then(allow=>{
        if(!prompt.live())return;
        slot.prompt=null;
        if(!current())return stopRunning();
        return rpc("answer",{target:id,challenge:value.challenge,allow});
      }).catch(report);
      return;
    }
    if(event==="fallback") {
      notify(t("routedDirect"));
      task.direct=true;
      return;
    }
    if(worker)return;
    if(event==="step") {
      task.timing?.step(value);
      const prefix=value==="continue"&&webOutcome?webOutcome+" · ":"";
      status(prefix?prefix+t("requesting"):
        t(value==="request"?"requesting":value==="tools"?"loadingTools":value==="continue"?"continuing":"preparing"));
      if(task.timing&&!task.partialText&&(value==="request"||value==="continue"))task.textWait={id,prefix,status};
      webOutcome="";
    }
    if((event==="responseData"||event==="responseDataMore")&&value===true) {
      const wait=task.textWait;
      if(!wait||wait.id!==id)return;
      if(event==="responseDataMore") {
        // Native has observed a later read. A delayed bridge can deliver
        // both events together, so keep the original fast-reply guard.
        if(wait.label!=="waitingText")return;
        wait.label="waitingMore";
        showTextWait(wait);
      } else if(!wait.label) {
        wait.label="waitingText";
        wait.timer=setTimeout(()=>{
          wait.timer=undefined;
          showTextWait(wait);
        },600);
      }
      return;
    }
    if(event==="tool") {
      if(value==="memory_search"&&task.noteLookup)task.lookupStarted=true;
      task.timing?.proposal(value);
      webOutcome="";
      // A web tool can still be declined or blocked. Wait for the native
      // operation status. Never echo a connector's own name in this line.
      if(value!=="web_search"&&value!=="page_read")
        status(t(value==="calculate"?"calculator":value==="local_time"?"checkingTime":
          value==="memory_search"&&task.noteLookup?"lookupProgress":"tools"));
    }
    if(event==="webStatus") {
      const {stage:operation,count}=value||{};
      const valid=Number.isInteger(count)&&count>=0&&count<=5;
      let text="";
      if(operation==="searching")text=t("searchingWeb");
      if(operation==="reading") {
        if(count===undefined)text=t("readingPage");
        else if(valid&&count>0)text=t(count===1?"readingResult":"readingOneResult").replace("{n}",count);
      }
      if(operation==="results"&&valid)text=t(count===0?"searchEmpty":count===1?"searchOne":"searchCount").replace("{n}",count);
      if(operation==="pageReceived"||operation==="pageSkipped"||operation==="searchSkipped"||
         operation==="searchUnusable")text=t(operation);
      if(operation==="pageReceived")task.pageIssue=null;
      if(operation==="pageSkipped") {
        task.pageIssue=null;
        if(known(pageErrors,value.reason)&&(value.reason!=="reader_deepseek_404"||task.fetchFinish)) {
          const issue={reason:value.reason};
          if(issue.reason==="page_http"&&Number.isInteger(value.status)&&value.status>=300&&value.status<=599)
            issue.status=value.status;
          task.pageIssue=issue;
          text=pageIssueText(issue);
        }
      }
      if(!text)return;
      webOutcome=operation==="searching"||operation==="reading"?"":text;
      status(text);
    }
    if(event==="reset") {
      task.timing?.reset(value);
      clearStreamText(task);
    }
    if(event==="delta") {
      if(typeof value!=="string"||!value)return;
      task.partialText+=value;
      task.unpainted+=value;
      // An earlier text frame can run after a tool starts or the user stops.
      // Clear the status in event order, never in that delayed frame.
      if(showing&&/\S/u.test(value)) {
        retireTextWait(task);
        task.timing?.visible(value);
        // Keep the evidence limit above a streaming answer. Update the line
        // once on the first visible delta, never on each token or text frame.
        if(interruptedReader(task.pageIssue?.reason))status(pageIssueText(task.pageIssue),true);
        else status("");
      }
      if(task.frame)return;
      task.frame=requestAnimationFrame(()=>{
        task.frame=0;
        if(task!==running||task.cancelled||!task.unpainted)return;
        const area=$("stream");
        const follow=followTail(area);
        paintStreamText(task,follow);
        if(follow)jumpLatest();
        else if($("latest").hidden)updateLatest();
      });
    }
  };
}
// Only select from the currently open thread. A draft or interrupted pair
// does not authorize replay of the abandoned question on a later turn.
function visibleTurns(items,replay) {
  const visible=[];
  const eligible=m=>typeof m?.text==="string"&&m.text.trim()&&!transferText(m.text)&&
    !m.failure&&!m.partial&&!m.incomplete&&!m.pending&&!m.streaming&&!m.cancelled&&!m.declined&&
    !m.refused&&!m.truncated&&!m.exclude_from_recall&&m.complete!==false&&
    !m.calls&&!m.tool_calls&&!m.tool_call_id;
  // The final item is the active draft. Older questions require a completed
  // adjacent answer, including on legacy threads without a pending flag.
  for(let i=0;i<items.length;i++) {
    const user=items[i];
    if(user?.role!=="user"||!eligible(user))continue;
    const answer=items[i+1];
    if(i!==items.length-1&&(answer?.role!=="assistant"||!eligible(answer)))continue;
    replay?.push(user);
    visible.push({role:"user",content:user.text});
    if(answer) {
      replay?.push(answer);
      visible.push({role:"assistant",content:answer.text});
      i++;
    }
  }
  return visible;
}

function historyQuery(raw) {
  const skip=/^(?:answer|respond|reply|print|say|return|output|if |otherwise|只答|只回复|只输出|仅答|若|如果|不明|情報が|出力|回答)/i;
  const end=raw.length>2048&&/[\udc00-\udfff]/.test(raw[2048])?2047:2048;
  return raw.slice(0,end).split(/[.?!。？！；;\n]/u).filter((part,n)=>
    !n || !skip.test(part.trim()) || !/(?:only|unknown|format|word|character|json|csv|只答|只输出|数字|回复|以内|不明|文字|回答)/i.test(part)
  ).join(" ");
}

function historyTerms(raw) {
  const skip=new Set(("a about all an and are as at be by can could do for from give have how i if in is it me my of "+
    "on or our please should show that the their there these this to use want was we what when where which will "+
    "with would you your tell answer reply did chosen choose only 这个 那个 我们 之前 请问 什么 如何 です ます さい えて").split(" "));
  const words=new Set();
  const chunks=raw.toLowerCase().match(/[a-z0-9]+(?:[-_][a-z0-9]+)*|[\u3040-\u30ff\u3400-\u9fff]+/gu)||[];
  for(const chunk of chunks) {
    if(/^[a-z0-9]/.test(chunk)) {
      if(chunk.length>=2&&chunk.length<=80&&!skip.has(chunk))words.add(chunk);
    } else {
      for(let i=1;i<chunk.length;i++) {
        const token=chunk.slice(i-1,i+1);
        if(!skip.has(token))words.add(token);
      }
    }
    if(words.size>48)break;
  }
  return [...words];
}

function historyAnchors(query,words) {
  const ids=words.filter(s=>/^[a-z0-9]/.test(s)&&/[a-z]/.test(s)&&/[0-9]/.test(s));
  if(ids.length)return ids;
  const proper=(query.match(/\b[A-Z][a-zA-Z]{2,}\b/g)||[])
    .map(s=>s.toLowerCase()).filter(s=>words.includes(s)&&!["update","review","record","check","compare"].includes(s));
  if(proper.length)return [...new Set(proper)];
  // A leading Han name before a longer Japanese/Chinese subject helps reject
  // a different named project that shares the whole generic description.
  const han=query.trim().match(/^([\u3400-\u9fff]{2})[\u3040-\u30ff\u3400-\u9fff]{2,}/);
  return han&&words.includes(han[1])&&!/^(?:今天|昨天|明天|本日|昨日|明日|现在|上次|关于|今日|前回|最新|能否|告诉)/.test(han[1])
    ?[han[1]]:[];
}

function historyPosition(lower,word) {
  if(!word)return -1;
  const isolated=/^[a-z0-9]/.test(word);
  let from=lower.length;
  while(from>=0) {
    const start=lower.lastIndexOf(word,from);
    if(start<0)return -1;
    const end=start+word.length;
    if(!isolated||(!/[a-z0-9]/.test(lower[start-1]||"")&&!/[a-z0-9]/.test(lower[end]||"")))return start;
    from=start-1;
  }
  return -1;
}

function historyWindow(text,focus,width,limit=text.length,fileAt=0) {
  if(text.length<=width&&limit===text.length)return text;
  let start=Math.max(0,Math.min(text.length-width,focus-Math.floor(width/4)));
  let end=Math.min(limit,start+width);
  // Only trade leading ASCII padding for the last few letters of a word.
  // Preserve a contiguous source range and the original byte allowance.
  if(fileAt&&start>=fileAt&&text[start]===" "&&/[A-Za-z]/.test(text[end-1])) {
    const rest=/^[A-Za-z]{1,8}[.!?](?=$|\s|[A-Z])/.exec(text.slice(end,end+10))?.[0];
    if(rest) {
      const pad=/^ */.exec(text.slice(start,start+rest.length))[0].length;
      if(pad>=rest.length-1){start+=pad;end+=pad;}
    }
  }
  if(start && /[\udc00-\udfff]/.test(text[start]))start--;
  if(end<text.length&&/[\udc00-\udfff]/.test(text[end]))end--;
  return (start?"…":"")+text.slice(start,end)+(end<text.length?"…":"");
}

function historyMatches(messages,raw,budget,replay) {
  // Match the original eligible record and verify its saved offsets.
  // A translated label alone does not establish a file boundary.
  const fileAt=i=>{
    const m=replay?.[i];
    return m?.hasAttachment===true&&!m.importedHistory&&m.role==="user"&&m.text===messages[i].content&&
      attachmentParts(m,false)?m.fileAt:0;
  };
  const query=historyQuery(raw);
  const words=historyTerms(query);
  if(!words.length||words.length>48)return [];
  const ids=historyAnchors(query,words);
  if(ids.length>2)return [];
  const subjects=ids.length?ids:[""];
  const cues=words.filter(word=>!ids.includes(word));
  const relative=text=>(/yesterday|昨天|昨日/i.test(text)?1:0)|(/today|今天|今日|本日/i.test(text)?2:0)|
    (/tomorrow|明天|明日/i.test(text)?4:0);
  const day=relative(query);
  const best=new Map();
  const width=Math.min(280,Math.max(64,Math.floor(budget/(subjects.length*10))));
  for(let i=messages.length-2;i>=0;i--) {
    if(messages[i].role!=="user") continue;
    const user=messages[i].content;
    const assistant=messages[i+1]?.role==="assistant"?messages[i+1].content:"";
    const left=user.toLowerCase(),right=assistant.toLowerCase();
    for(const subject of subjects) {
      if(subject&&best.has(subject))continue;
      const a=historyPosition(left,subject),b=historyPosition(right,subject);
      if(subject&&a<0&&b<0)continue;
      let hits=0,uf=a,af=b,last=a;
      for(const cue of cues) {
        const p=historyPosition(left,cue),q=historyPosition(right,cue);
        if(p===-1&&q===-1)continue;
        hits++;
        if(p>last)last=p;
        if(uf<0)uf=p;
        if(af<0)af=q;
      }
      if(subject?(cues.length&&!hits):hits<2)continue;
      if(hits+1<=(best.get(subject)?.score||0))continue;
      const at=fileAt(i),size=Math.min(width,180);
      const reply=historyWindow(assistant,af,width);
      if(day) {
        const when=relative(historyWindow(user,uf,size)+" "+reply);
        if(when&&!(day&when))continue;
      }
      // The match is in lowercase text. Some letters expand when folded.
      // Compare offsets in that same string, then cut the original record.
      const boundary=at&&left.length!==user.length ? user.slice(0,at).toLowerCase().length : at;
      const hideFile=at>0&&last<boundary;
      const fileHit=at>0&&uf>=at&&left.length===user.length;
      const before=hideFile ? historyWindow(user,Math.min(uf,at-2),size,at-2)
        : historyWindow(user,uf,size,user.length,fileHit?at:0);
      best.set(subject,{index:i,user:before,assistant:reply,score:hits+1});
    }
    if(ids.length&&best.size===subjects.length)break;
  }
  const unique=new Map();
  for (const row of best.values())unique.set(row.index,row);
  if(!unique.size&&!ids.length&&words.length<=2&&messages.length>1&&!fileAt(0))
    unique.set(0,{index:0,user:historyWindow(messages[0].content,0,140),assistant:""});
  return [...unique.values()].map(({index,user,assistant})=>({index,user,assistant}));
}

const contextByteLimit=4*1024*1024;
function boundedHistory(items,query,budget,recover,replay) {
  const messages=visibleTurns(items,replay);
  if(!messages.length||messages[messages.length-1].role!=="user")throw {error:"invalid"};
  // Measure a recent suffix only. Never stringify the discarded transcript.
  // Reserve room for the notes envelope, SDK fields and UTF-8 expansion.
  // Leave a full MiB for envelopes and instructions alongside at most
  // 3 MiB of ranked records in the agents SDK's 8 MiB command.
  const limit=Math.min(contextByteLimit,Math.max(48*1024,budget*6));
  const encoder=new TextEncoder();
  let bytes=0,start=messages.length-1;
  // Reserve room for tool continuations below the 16,384-message codec ceiling.
  for(let i=messages.length-1;i>=0 && messages.length-i<=16320;i--) {
    const text=messages[i].content;
    if(i===messages.length-1&&text.length>contextByteLimit)throw {error:"context_message"};
    if(i<messages.length-1 && text.length>limit-bytes)break;
    const encoded=encoder.encode(JSON.stringify(text)).length+48;
    if(i===messages.length-1&&encoded>contextByteLimit)throw {error:"context_message"};
    if(i<messages.length-1&&bytes+encoded>limit)break;
    bytes+=encoded;
    if(messages[i].role==="user")start=i;
  }
  const candidates=recover&&(start>0||bytes>budget) ? historyMatches(messages,query,budget,replay):[];
  return {messages:messages.slice(start),historyOffset:start,historyEvidence:candidates,
    recoverHistory:!!recover};
}

// Large note sets are ranked locally in bounded batches before a final SDK
// ranking. No service receives whole note collections from this helper.
async function boundedNotes(records,query,preview=false) {
  if(!records.length)return [];
  const cap=3*1024*1024;
  const encoder=new TextEncoder(),groups=[];
  let batch=[],size=0;
  for(const note of records) {
    const bytes=encoder.encode(JSON.stringify(note)).length+1;
    // Large collections require a separate retrieval pass. Wait for the
    // typed instruction check before starting it.
    if(preview&&size+bytes>cap)return null;
    if(bytes>cap)throw {error:"large"};
    if(size+bytes>cap){groups.push(batch);size=0;batch=[];}
    size+=bytes;batch.push(note);
  }
  if(!groups.length)return batch;
  groups.push(batch);
  const shortlist=[];
  for(const memories of groups) {
    const result=await rpc("retrieve",{query:historyQuery(query),memories,memory_limit:16,...localScope(memories)});
    // A ranking result may select only the already filtered records from
    // this exact batch. Never let a late or malformed result add a note.
    const eligible=new Map(memories.map(n=>[n.id,n]));
    for(const row of result.records) {
      const note=eligible.get(row?.id);
      if(note) {shortlist.push(note);eligible.delete(note.id);}
    }
  }
  if(exceedsBytes(JSON.stringify(shortlist),cap))throw {error:"context_bytes"};
  return shortlist;
}

async function runResearch(task,request,plan) {
  const {jobs,parallelism,query}=plan,searchId=plan.search?.id||"",run=task.review;
  const reports=new Array(jobs.length);
  let cursor=0,done=0;
  const update=()=>{if(!task.cancelled)$("progress").textContent=t("worker")+" · "+done+" / "+jobs.length;};
  update();
  // The plan is ordered. A slow review never changes the merge order.
  async function lane() {
    while(!task.cancelled&&cursor<jobs.length) {
      const i=cursor++,job=jobs[i],stage=run.workers[i];
      const worker={...request,memories:[],researchWorker:true,mcpId:"",readId:"",approvedMainTools:undefined,
        sustainedTokens:undefined,sustainedMinutes:undefined,sustainedRounds:undefined,
        searchId,approvedResearchSearch:searchId,
        workerMode:plan.worker.mode,approvedWorker:plan.worker,
        reviewPosition:i+1,reviewCount:jobs.length,instructions:job.system,messages:job.messages,
        historyOffset:0,attachmentTurns:undefined,historyEvidence:[],recoverHistory:false,retrievalQuery:""};
      try {
        const result=await rpc("chat",worker,streamEvent(task,true,stage),task.requests);
        if(task.cancelled)throw {error:"cancelled"};
        if(result?.refused)throw {error:"worker_refused"};
        if(result?.truncated||result?.incomplete)throw {error:"truncated"};
        if(typeof result?.text!=="string"||!result.text.trim())throw {error:"empty"};
        acceptMaterials(run,i,result);
        reports[i]={id:job.id,text:result.text,sources:stage.labels.length?stage.labels:stage.sources};
        stage.status="researchComplete";
      } catch(e) {
        if(e?.error==="cancelled"&&!task.cancelled&&running===task)await stopRunning();
        reports[i]={id:job.id,failed:true};
        failStage(stage,task.cancelled?{error:"cancelled"}:e);
      }
      done++;update();
    }
  }
  await Promise.all(Array.from({length:parallelism},lane));
  if(task.cancelled)throw {error:"cancelled"};
  if(reports.every(r=>r.failed)) {
    for(const error of ["restricted_request","restricted_reply","worker_refused"])
      if(run.workers.some(r=>r.error===error))throw {error};
    if(run.workers.every(r=>r.error==="worker_length")) {
      const single=plan.singleReplyApproved===true&&!task.webPartial&&!task.direct&&
        run.workers.every(r=>r.model===1&&!r.search);
      if((!plan.automatic&&!single)||run.workers.filter(r=>r.model>0).length<2||run.workers.some(r=>r.declined))
        throw {error:"research_output_limit"};
      if(single)request.countOnlyReply=true;
      // The primary request is already approved. Keep its original question,
      // permissions and budget. Do not merge any truncated worker material.
      run.merge.status="researchSkipped";
      task.workerLimitFallback=true;
      task.partial=true;
      return;
    }
    const first=run.workers[0].error;
    const same=(known(compatibilityErrors,first)||["provider_context","context","context_bytes"].includes(first))&&
      run.workers.every(r=>r.error===first);
    throw {error:same?first:"provider"};
  }
  $("progress").textContent=t("merging");
  try {
    const merged=await rpc("merge",{query,reports});
    if(task.cancelled)throw {error:"cancelled"};
    for(const i of merged.shortened||[])run.workers[i].shortened=true;
    task.partial=merged.failed.length!==0;
    // Only native source labels accepted by the renderer and successfully
    // merged can authorize a same-turn read. No URL is copied from prose.
    if(request.webTurn&&request.publicReads&&request.readId===request.serviceId&&Array.isArray(merged.source_ids))
      request.committedSources=[...run.materials.keys()].filter(id=>merged.source_ids.includes("["+id+"]"));
    if(!request.approvedMainTools?.noMemory)request.retrievalQuery=historyQuery(query);
    const cite=run.materials.size?"Cite only listed [S#] source labels. Never invent labels.":"";
    request.instructions=[request.instructions,merged.system,cite].filter(Boolean).join("\n");
    request.messages=[...request.messages.slice(0,-1),...merged.messages];
    run.merge.status="researchComplete";
  } catch(e) {failStage(run.merge,e);throw e;}
}
// Offline examples only accept the visible draft, a local text selection and
// counts from completed replies in this thread. No endpoint or service ID.
async function sendDemo() {
  const thread=state,content=$("draft").value,file=selectedFile,version=fileRevision,lang=languages[locale];
  if(platform.platform!=="android"||!thread.localOnly||selectedImage||research)throw {error:"local_conversation"};
  const text=content,counts=thread.messages.flatMap(m=>
    m.role==="assistant"&&!m.failure&&Number.isSafeInteger(m.demoCount)?[m.demoCount]:[]);
  const request={lang,text,file,counts};
  const prefix=file&&text?text+"\n\n":"";
  const message={role:"user",text:file?prefix+file:text};
  if(file)Object.assign(message,{hasAttachment:true,demoFileAt:prefix.length});
  const title=thread.title||readableTitle(text||t("attachment"));
  if(!thread.temporary&&exceedsBytes(JSON.stringify({...thread,title,
    messages:[...thread.messages,{...message,pending:true}]}),recordLimit))throw {error:"context_record"};
  const current=()=>state===thread&&thread.offlineDemo&&thread.localOnly&&languages[locale]===lang&&
    $("draft").value===content&&fileRevision===version&&!selectedImage&&!research;
  confirming=true;
  autoSize();
  try {
    const info=await rpc("demo.preview",request);
    if(!current())throw {error:"consent"};
    const source=info.kind==="total"?"demoTotal":file?"demoAttachment":"demoText";
    const details=dom("section",{class:"card"},dom("strong",{},t(source)),
      dom("p",{},tokenCount(info.characters)+" "+t("characters")),
      muted(thread.temporary?"privateNote":"demoSaved"));
    if(!await ask(t("offlineDemo"),[muted("demoPrivacy"),details],t("demoRun")))return;
    if(!current())throw {error:"consent"};
    request.approved=info;
  } finally {confirming=false;autoSize();}
  return runTurn({request,model:{name:t("offlineDemo"),localOnly:true},message,title,demo:true});
}
async function sendMessage() {
  const question=$("draft").value.trim()||(!selectedFile&&selectedImage?t("imagePrompt"):"");
  if(navigationBusy()||fileRequest||(panel.open&&panel.classList.contains("file-review"))||(!question&&!selectedFile))return;
  if(transferText(question)||transferText(selectedFile)||(!state.offlineDemo&&transferText(preferences.instructions))) {
    notify(t("transferWrongPicker"));return;
  }
  navigationRevision++;
  if(state.offlineDemo)return sendDemo();
  const primary=service();
  if(!primary){selectModel();return;}
  if(state.localOnly&&!primary.localOnly)throw {error:"local_conversation"};
  if(selectedImage&&(!usableChatModel(primary)||primary.localOnly||!primary.images||!visionProvider(primary.provider)))
    throw {error:"unsupported_image"};
  if(selectedImage&&research){notify(t("imageResearch"));return;}
  const thread=state,content=$("draft").value,file=selectedFile,version=fileRevision,image=selectedImage;
  const text=[question,file?t("attachment")+"\n\n"+file:""].filter(Boolean).join("\n\n");
  const mode=research,scope=permissionKey(primary),reviewEpoch=fileReviewEpoch;
  const finishStamp=preferences.finishFromSearch===true?finishRevocations:-1;
  // The last plain user message already carries the full question. Avoid
  // duplicating large drafts on the bridge. Files and worker reports must
  // always have a separate, typed-only value for tool controls.
  const toolQuery=!mode&&!file&&question.length>16384?undefined:question||t("attachment");
  const message={role:"user",text};
  if(file)Object.assign(message,{hasAttachment:true,typedEnd:question.length,fileAt:text.length-file.length});
  if(image)message.photo={width:image.width,height:image.height,bytes:image.bytes};
  const revision=config.revision||0;
  const current=()=>state===thread&&research===mode&&service()?.id===primary.id&&permissionKey(primary)===scope&&
    $("draft").value===content&&fileRevision===version&&selectedImage===image;
  const title=state.title||readableTitle(question||t("attachment"));
  let model=primary,plan=null,request,skipNotes=false,bindHistory=true,firstAttachment=-1;
  confirming=true;
  autoSize();
  try {
    await pendingWrites;
    if(mode)plan=await researchPlan(text,toolQuery);
    if(!current()||!currentResearchPlan(plan))throw {error:"consent"};
    const items=[...state.messages,message],replay=[];
    // Keep the full globally eligible suffix for routing. Excerpts use
    // the selected route's smaller input allowance after local preflight.
    const history=boundedHistory(items,question||text,preferences.budget,false,replay);
    // Replay contains eligible user/assistant pairs followed by this draft.
    // Bind only old file turns in the exact suffix sent to the native planner.
    // Keep the first original position locally to count even a clipped prefix.
    const attachmentTurns=[];
    for(let i=0;i<replay.length-1;i+=2)if(attachmentTurn(replay[i])) {
      if(firstAttachment<0)firstAttachment=i;
      if(i>=history.historyOffset)attachmentTurns.push(i-history.historyOffset);
    }
    // Persist an explicit in-flight marker until the final pair is stored.
    // If a crash or a full record interrupts that second write, this question
    // remains visible but cannot become input to a later model request.
    if(!state.temporary&&exceedsBytes(JSON.stringify({...state,title,
      messages:[...state.messages,{...message,pending:true}],...(primary.localOnly?{localOnly:true}:{})}),threadBudget(state)))
      throw {error:"context_record"};
    const options=chatCapabilities(),parallel=!!plan?.jobs.length;
    // Reuse the earlier typed text already present in the approved history.
    // A file, interrupted exchange or older conversation cannot carry a cue.
    const prior=items[items.length-3];
    const priorPlain=!!(history.messages.length>=3&&prior?.role==="user"&&
      replay[replay.length-3]===prior&&replay[replay.length-2]===items[items.length-2]&&
      !prior.importedHistory&&!items[items.length-2]?.importedHistory&&
      !prior.photo&&prior.text.length<=4096&&!attachmentTurn(prior));
    const watchRead=!mode&&finishStamp>=0&&!!options.search&&options.search===options.reader;
    const preview={serviceId:primary.id,revision,depth:preferences.depth,description:preferences.description,toolQuery,priorPlain,
      ...(watchRead?{checkSearchFinish:true}:{}),
      instructions:preferences.instructions,budget:preferences.budget,tools:!!(options.calculate||options.clock),
      imageToken:image?.token||"",mcpId:options.mcp?.id||"",
      disabledChatTools:preferences.disabledChatTools,
      ...sustainedOptions(primary),
      searchId:options.search?.id||"",readId:options.reader?.id||"",
      temporary:!!state.temporary,research:parallel,researchPlan:!!plan,routeLonger:!mode&&preferences.routeLonger===true,
      messages:history.messages,historyOffset:history.historyOffset,
      attachmentTurns:attachmentTurns.length?attachmentTurns:undefined};
    // The local planner checks the same ranked notes and budget as dispatch. No
    // note content or IDs are returned in the disclosure or stored in approvals.
    const mainOnly=automaticMainOnly(plan);
    const corrected=file&&question&&!history.historyOffset&&replay.at(-2)===thread.messages.at(-1)
      ?fileCorrectionSource(primary,thread):null;
    const lookupRoute=lookupAvailable(primary)?{owner:thread.id,version:routeVersion(primary)}:null;
    const checkNotes=(!mode||mainOnly)&&!state.temporary&&preferences.notes&&
      (preferences.confirmEvery===false||!!corrected||!!lookupRoute);
    const revisionAtPreview=memoryRevision;
    const notesForCheck=checkNotes?eligibleNotes(!!lookupRoute):[];
    let candidates=notesForCheck.length?await boundedNotes(notesForCheck,question||text,true):[];
    const noteAccess=!mode&&checkNotes&&permitsNotes(state)&&acceptsNotes(primary);
    let lookup=null;
    const inspect=(offer=true)=>{
      lookup=null;
      if(!candidates?.length)return rpc("context.preview",preview);
      // Sensitive bodies can still participate in a reviewed initial
      // selection, never in a new lookup initiated by the model.
      if(noteAccess||lookupRoute)for(const n of candidates)if(sensitiveText(n.text))n.review=true;
      if(offer&&lookupRoute&&candidates.some(n=>!n.review&&!n.lookupExcluded))lookup=lookupRoute;
      return rpc("context.preview",{...preview,checkNoteUse:true,reviewFileNotes:!!corrected||undefined,
        checkNoteReview:noteAccess||undefined,
        ...(lookup?{noteLookup:lookup,memoryRevision:revisionAtPreview}:{}),
        memories:candidates,...localScope(candidates)});
    };
    let decision=await inspect();
    if(candidates===null&&!decision?.toolScope?.noMemory) {
      if(!current()||memoryRevision!==revisionAtPreview)throw {error:"consent"};
      candidates=await boundedNotes(notesForCheck,question||text);
      decision=await inspect();
    }
    if(lookup&&decision?.switched) {
      if(!current()||memoryRevision!==revisionAtPreview)throw {error:"consent"};
      decision=await inspect(false);
    }
    if(decision?.toolScope?.noteLookup!==true)lookup=null;
    else if(!lookup||decision?.toolScope?.noMemory||decision?.toolScope?.currentOnly||
            !Number.isSafeInteger(decision.toolScope.capabilityRevision))throw {error:"consent"};
    const {usesNotes,reviewNotes,noteSlots,searchFinishRevision,...context}=decision||{};
    delete preview.checkSearchFinish;
    model=models().find(s=>s.id===context?.id);
    if(!current()||!currentResearchPlan(plan)||!model||context.source!==primary.id||
      !!model.localOnly!==!!primary.localOnly||context.switched!==(primary.id!==model.id)||
      (context.switched&&(!preview.routeLonger||model.routeEligible===false||!primary.contextWindow||
        !(model.contextWindow>primary.contextWindow)))||
      (model.proxyId&&!config.proxies.some(p=>p.id===model.proxyId)))throw {error:"consent"};
    const access=context.toolScope;
    if(preview.readId===deviceReader.id&&(!access||(context.switched&&access.readId)))
      throw {error:"consent"};
    const currentOnly=access?.currentOnly===true,noMemory=access?.noMemory===true;
    if((plan&&plan.currentOnly!==currentOnly)||(noMemory&&usesNotes===true))throw {error:"consent"};
    if(currentOnly) {
      if(!noMemory||access.noRecord!==true||access.web!==false||access.mcpId||access.searchId||access.readId||
         parallel||context.switched||context.offset)throw {error:"consent"};
      history.messages=history.messages.slice(-1);
      history.historyOffset=0;
      delete preview.attachmentTurns;
      firstAttachment=-1;
      preview.instructions="";
      preview.routeLonger=false;
    }
    history.recoverHistory=!noMemory&&!state.temporary&&preferences.olderEvidence;
    if(access) {
      if(Number.isSafeInteger(access.capabilityRevision))preview.capabilityRevision=access.capabilityRevision;
      if(typeof access.tools!=="boolean"||(access.tools&&!preview.tools))throw {error:"consent"};
      for(const key of ["mcpId","searchId","readId"]) {
        if(access[key]!==""&&access[key]!==preview[key])throw {error:"consent"};
        preview[key]=access[key];
      }
      preview.tools=access.tools;
    }
    // An explicit global selection in another conversation cannot authorize
    // the replay of this thread. Legacy and imported histories have no route.
    const changedRecipient=!model.localOnly&&!state.temporary&&(replay.length>1||!!state.branch)&&
      !sameHistoryDestination(model);
    // A branch may be resending an old question as its active draft.
    const reviewHistory=changedRecipient&&(!currentOnly||!!state.branch);
    // A send that deliberately omits old history cannot approve its future
    // replay to a different recipient.
    bindHistory=!changedRecipient||!currentOnly;
    // Reports, selected notes and later MCP discovery can also displace
    // history. Native preparation checks the actual cutoff before reuse.
    if(history.recoverHistory&&(context.needs_compaction||context.offset||plan||preview.mcpId||
        (preferences.notes&&context.estimated*5>=context.input_budget*4))&&
        (context.input_budget!==preferences.budget||!history.historyEvidence.length)) {
      const visible=history.historyOffset?visibleTurns(items):history.messages;
      history.historyEvidence=historyMatches(visible,question||text,context.input_budget,replay);
    }
    const visible=currentOnly?[message]:replay;
    const noteTurn=usesNotes===true||visible.some(noteHistory);
    const covered=noteAccess&&noteTurn&&!noMemory&&!reviewHistory&&model===primary&&
      Number.isSafeInteger(access?.capabilityRevision)&&!history.historyEvidence.length&&
      (!candidates?.length||(typeof usesNotes==="boolean"&&reviewNotes===false));
    const reviewDraft=restoredRoute&&(restoredRoute.id!==model.id||restoredRoute.version!==routeVersion(model));
    const ordinary=(!lookup||noteAccess)&&!reviewHistory&&!reviewDraft&&ordinaryText(model,context,visible,covered)&&
      (covered||noMemory||((!candidates?.length||usesNotes===false)&&!(mode&&!mainOnly&&preferences.notes&&eligibleNotes().length)));
    const correction=corrected&&!ordinary&&!reviewHistory&&!reviewDraft&&!access?.noRecord&&!noMemory&&
      !context.switched&&!context.needs_compaction&&!access?.sustained&&!preview.mcpId&&!history.historyEvidence.length&&
      model===primary&&candidates?.length?reviewFileCorrection(model,corrected,noteSlots,candidates,
        ()=>current()&&revisionAtPreview===memoryRevision,!!lookup):null;
    if(lookup&&!ordinary&&(document.hidden||reviewEpoch!==fileReviewEpoch))throw {error:"consent"};
    if(!await approveSend(model,plan,context,ordinary,reviewHistory,reviewDraft,correction))return;
    if(correction&&!correction.valid())throw {error:"memory_revoked"};
    if(!current()||!currentResearchPlan(plan)||(checkNotes&&memoryRevision!==revisionAtPreview))throw {error:"consent"};
    const automaticNotes=ordinary&&covered;
    // Keep a negative preflight empty. Reuse the inspected shortlist on a
    // positive automatic send, including the exact bounded batch ranking.
    const directPlan=ordinary&&mainOnly&&access.researchPlan===true;
    skipNotes=!!lookup||noMemory||(ordinary&&!mode)||directPlan||(!mode&&usesNotes===false);
    if(directPlan||automaticNotes)history.recoverHistory=false;
    request={...preview,...history,sourceService:primary.id,serviceId:model.id,approvedService:model.id,
      interactiveChat:model.provider==="anthropic"&&!mode&&!image&&!file&&!state.temporary&&!context.switched
        ?true:undefined,
      approvedRevision:revision,approvedLocal:!!model.localOnly,approvedImage:image?.token||"",
      approvedContext:parallel?undefined:context,approvedMainTools:parallel?access:undefined,
      publicReads:ordinary&&!noteTurn&&!!(preview.searchId||preview.readId||plan?.search),
      ...(ordinary&&!noteTurn&&!plan&&!image&&!file&&!mode&&!context.switched&&(preview.searchId||preview.readId)
        ?{reviewWebSources:true}:{}),
      ...(watchRead&&Number.isSafeInteger(searchFinishRevision)&&searchFinishRevision>=0
        ?{searchFinishRevision}:{finishFromSearch:false}),
      ...(automaticNotes?{automaticNotes:true,memoryRevision:revisionAtPreview}:{}),
      ...(lookup?{noteLookup:lookup,lookupConsent:ordinary&&noteAccess?"saved":"reviewed",
        memoryRevision:revisionAtPreview,...localScope(candidates)}:{}),
      incremental:preferences.incremental,memories:(lookup||automaticNotes&&usesNotes)?candidates:[]};
    if((correction||lookup&&!ordinary)&&!correction?.selected) {
      // The optional fit pass below checks the native generation only
      // on inclusion. Recheck a normal review before clearing its draft.
      const saved=await rpc("read",{record:"prefs",withRevision:true});
      if(saved?.revision!==revisionAtPreview||saved.value?.notes!==true||(correction&&!correction.valid())||
         (lookup&&(saved.value.model!==model.id||saved.value.modelVersion!==lookup.version||
                   saved.value.disabledChatTools?.includes("memory_search"))))throw {error:"memory_revoked"};
    }
    if(correction?.selected) {
      Object.assign(request,{memories:candidates,...localScope(candidates),replyCorrection:correction.approval});
      // No draft or history is committed until the exact approved plan fits.
      const fit={...request};
      delete fit.lookupConsent;
      const {correctionIncluded,...checked}=await rpc("context.preview",fit);
      if(correctionIncluded!==true||!correction.valid()||JSON.stringify(checked)!==JSON.stringify(context))
        throw {error:"consent"};
      request.approvedContext.correctionIncluded=true;
    }
    if(lookup&&(!current()||!lookupValid(request,model)||
       (!ordinary&&(document.hidden||reviewEpoch!==fileReviewEpoch))))throw {error:"memory_revoked"};
  } catch(error) {
    // A rejected preflight leaves the original draft intact. Point to the
    // local selection control without opening the file or starting another turn.
    if(error?.error==="context"&&file&&current())throw {...error,reviewDraftFile:true};
    throw error;
  } finally {confirming=false;autoSize();}
  return runTurn({request,model,message,title,plan,question,text,skipNotes,bindHistory,finishStamp,firstAttachment});
}
async function runTurn({request,model,message,title,plan,question,text,skipNotes=false,bindHistory=true,
                        demo=false,finishStamp=-1,firstAttachment=-1}) {
  const thread=state;
  if(!!thread.offlineDemo!==demo)throw {error:"consent"};
  const authorized=demo?null:permissionKey(model);
  const version=routeVersion(model);
  // Only a matching pre-existing route can cover rows omitted from this
  // send. Neither stale receipts nor a one-off approval may grant that scope.
  const preserveRoute=bindHistory&&sameHistoryDestination(model);
  const entireWindow=!request.historyOffset&&!request.approvedContext?.needs_compaction;
  const historyRoute=bindHistory&&!demo&&!thread.temporary&&!model.localOnly&&!model.fallback&&version>=0&&
    request.sourceService===model.id&&(preserveRoute||entireWindow)?{id:model.id,version}:null;
  const photo=selectedImage;
  selectedImage=null;
  const task={authorized,destination:model,publicReads:!!request.publicReads,automaticNotes:!!request.automaticNotes,
    usesNotes:!!(request.automaticNotes||request.noteLookup),noteLookup:!!request.noteLookup,requests:new Set(),cancelled:false,partialText:"",partial:false,direct:false,frame:0,
    outputRun:null,unpainted:"",
    review:plan?.jobs.length?researchRun(plan,!!thread.temporary):null};
  stopSpeaking();
  const readAt=mayReadAutomatically()?readingRevision:-1;
  let readReady=false;
  running=task;
  const started=performance.now();
  if(!plan&&canKeepActivity(request))task.timing=replyClock(started);
  if(model.localOnly)thread.localOnly=true;
  message.pending=true;
  const previous=toolActivity.get(thread.messages.at(-1));
  if(previous)delete previous.citations;
  thread.messages.push(message);
  thread.title=title;
  clearDictation();
  draftClips.clear();
  restoredRoute=null;
  $("draft").value="";
  setTextFile();
  const allowedNotes=!demo&&!skipNotes&&preferences.notes&&!thread.temporary?eligibleNotes():[];
  const noteRevision=memoryRevision;
  clearResearch();
  let reply={role:"assistant",model:model.name,text:""},modelAfterSearch=false,searchUnusable=false,budgetAdvice=null;
  let fetch404=false,noPageReferences=false;
  $("partial").hidden=false;
  $("output").textContent="";
  $("progress").textContent=t("preparing");
  renderControls();
  renderMessages("tail");
  if(!narrow.matches)$("draft").focus();
  try {
    await persist(thread);
    if(task.cancelled)throw {error:"cancelled"};
    if(demo) {
      const result=await rpc("demo.chat",request,streamEvent(task),task.requests);
      if(task.cancelled)throw {error:"cancelled"};
      reply.text=result.text;
      if(result.summary.kind!=="total")reply.demoCount=result.summary.characters;
      return;
    }
    if(!request.automaticNotes&&!request.replyCorrection&&!request.noteLookup)
      request.memories=await boundedNotes(allowedNotes,question||text);
    if(task.cancelled)throw {error:"cancelled"};
    if(permissionKey(model)!==authorized)throw {error:"consent"};
    if(request.searchId===model.id||request.readId===model.id) {
      request.webTurn=await rpc("web.begin",{serviceId:model.id,revision:request.approvedRevision,
        search:request.searchId===model.id,read:request.readId===model.id,workers:plan?.search===model});
      if(task.cancelled)throw {error:"cancelled"};
      if(!Number.isSafeInteger(request.webTurn)||request.webTurn<=0||permissionKey(model)!==authorized)
        throw {error:"consent"};
    }
    if(task.review)await runResearch(task,request,plan);
    if(task.cancelled)throw {error:"cancelled"};
    // A note may have expired, been disabled or been edited while research ran.
    // Check the current approval and eligibility before the first model request.
    await pendingWrites;
    if(task.cancelled)throw {error:"cancelled"};
    if(permissionKey(model)!==authorized)throw {error:"consent"};
    if(request.noteLookup&&!lookupValid(request,model))throw {error:"memory_revoked"};
    if(request.automaticNotes&&(!acceptsNotes(model)||memoryRevision!==request.memoryRevision||
        request.memories.some(n=>!eligibleCandidate(n))))throw {error:"memory_revoked"};
    if(request.replyCorrection&&(memoryRevision!==request.memoryRevision||request.memories.some(n=>!eligibleCandidate(n))))
      throw {error:"memory_revoked"};
    request.memories=request.memories.filter(eligibleCandidate);
    if(request.memories.length) {
      Object.assign(request,localScope(request.memories));
      request.memoryRevision=noteRevision;
      task.usesNotes=true;
    }
    let result;
    try {
      // This is the approved recipient of a committed send. A network
      // error does not undo that decision. Keep it in the local thread only.
      if(historyRoute)thread.historyRoute=historyRoute;
      // An Off click during any earlier await also covers this send, even
      // when storage failed or the user subsequently enabled future turns.
      if(finishStamp!==finishRevocations||preferences.finishFromSearch!==true)request.finishFromSearch=false;
      task.fetchFinish=fetchFinishRoute(request,model);
      result=await rpc("chat",request,streamEvent(task,false,task.review?.final),task.requests);
      if(task.cancelled)throw {error:"cancelled"};
      if(task.review)task.review.final.status="researchComplete";
    } catch(e) {
      // Trust only this chat RPC's terminal native receipt. A progress line
      // can be delayed, interrupted or superseded by another tool.
      fetch404=deepSeekFetch404(e)&&officialDeepSeek(model)&&request.readId===model.id&&
        running===task&&state===thread&&service()===model&&permissionKey(model)===authorized;
      searchUnusable=unusableSearch(e)&&officialDeepSeek(model)&&request.searchId===model.id&&
        running===task&&state===thread&&service()===model&&permissionKey(model)===authorized;
      noPageReferences=e?.ok===false&&e.error==="web_url"&&e.status===0&&e.noPageReferences===true&&
        !plan&&!task.cancelled&&!task.revoked&&!task.direct&&!task.partialText&&canKeepActivity(request)&&
        running===task&&state===thread&&thread.messages.at(-1)===message&&request.publicReads===true&&
        !request.mcpId&&!request.approvedContext?.switched&&request.sourceService===model.id&&
        request.searchId===model.id&&request.readId===model.id&&deepSeekWeb()===model&&permissionKey(model)===authorized;
      modelAfterSearch=e?.modelAfterSearch===true&&e.ok===false&&e.error==="http"&&
        Number.isInteger(e.status)&&e.status>=500&&e.status<=599&&!plan&&!task.cancelled&&!task.revoked&&
        !task.direct&&!task.pageIssue&&!task.partialText&&running===task&&state===thread&&canKeepActivity(request)&&
        service()===model&&permissionKey(model)===authorized&&request.sourceService===model.id&&
        !request.approvedContext?.switched&&!!request.searchId&&request.approvedContext?.toolScope?.searchId===request.searchId;
      const cap=e?.replyBudget,context=request.approvedContext;
      if(e?.ok===false&&e.error==="output_limit"&&e.status===0&&cap&&
         Number.isSafeInteger(cap.used)&&cap.used>0&&cap.used===context?.reserve&&
         Number.isSafeInteger(cap.higher)&&cap.higher>cap.used&&cap.higher<=context.window/4&&
         context.estimated<=context.window-cap.higher&&!context.needs_compaction&&!context.switched&&
         !plan&&!photo&&!message.photo&&!message.hasAttachment&&!request.imageToken&&
         !task.cancelled&&!task.revoked&&!task.direct&&!task.partial&&!task.partialText&&
         running===task&&state===thread&&thread.messages.at(-1)===message&&canKeepActivity(request)&&
         request.sourceService===model.id&&service()===model&&budgetSelection(model,authorized,context.window))
        budgetAdvice={used:cap.used,higher:cap.higher,key:authorized,window:context.window};
      if(task.review)failStage(task.review.final,task.cancelled?{error:"cancelled"}:e);
      throw e;
    }
    reply.text=result.text;
    readReady=!result.truncated&&!result.incomplete&&!result.partial&&!result.refused;
    reply.partial=task.partial;
    if(task.workerLimitFallback)reply.workerLimitFallback=true;
    if(task.webPartial)reply.webPartial=true;
    const elapsed=performance.now()-started;
    reply.info=publicInfo(result.info,elapsed,task.direct);
    if(firstAttachment>=0&&reply.info.omitted>firstAttachment)reply.info.attachmentOmitted=true;
    attachReceipt(reply,result,request);
    if(readReady&&!plan&&state===thread&&running===task) {
      const completed=!task.revoked&&!result.failure&&!result.cancelled&&!result.declined&&result.complete!==false;
      keepToolActivity(reply,result,request,task.pageIssue,completed&&task.fetchFinish&&!task.direct&&
        fetchFinishRoute(request,model)&&permissionKey(model)===authorized);
      const counts=toolActivity.get(reply);
      if(completed&&!task.direct&&!message.hasAttachment&&!photo&&!hasPrivateContext(reply)&&
         !request.approvedContext?.switched&&request.sourceService===model.id&&service()===model&&
         permissionKey(model)===authorized&&(result.webLinks||result.publicWebResults))
        keepReplyLinks(reply,counts,authorized,result.webLinks,
          request.publicReads&&request.reviewWebSources?result.publicWebResults:undefined,result.webLinksLimited);
      if(completed&&result.finalToolResults===true&&counts?.started>0&&counts.offered===reply.info.toolCount&&
         counts.started<=reply.info.calls&&reply.info.calls<=counts.proposed&&
         reply.info.rounds>=2&&reply.info.rounds<=counts.proposed+1&&!task.direct&&
         !request.approvedContext?.switched&&request.sourceService===model.id&&service()===model&&
         officialDeepSeek(model)&&!model.proxyId&&!model.fallback&&!model.binding&&currentDestination("model",model)&&
         permissionKey(model)===authorized)counts.finalToolResults=true;
      if(completed&&!reply.webPartial)task.timing?.keep(reply,task.partialText,elapsed);
    }
    if(!historyRoute||task.direct||(result.info?.omitted>0&&!preserveRoute))delete thread.historyRoute;
  } catch(e) {
    const revoked=task.revoked||e?.error==="memory_revoked";
    const blocked=platform.platform==="android"&&["restricted_request","restricted_reply","model_refused"].includes(e?.error);
    reply.text=revoked||blocked?"":task.partialText;
    // A retained fragment may quote a note even without a terminal
    // receipt. Warn before sharing without claiming a hit or adding metrics.
    if(task.lookupStarted&&reply.text.trim())reply.lookupContext=true;
    const failure=known(errorMap,e?.error)?e.error:"internal";
    reply.failure={error:revoked?"memory_revoked":task.cancelled?"cancelled":failure,
      status:Number.isInteger(e?.status)&&e.status>=100&&e.status<600?e.status:0};
    if(budgetAdvice&&reply.failure.error==="output_limit"&&!reply.text)
      replyBudgets.set(reply,{...budgetAdvice,failure:reply.failure});
    if(fetch404&&reply.failure.error==="http"&&reply.failure.status===404)
      searchFailures.set(reply,{failure:reply.failure,fetch404:true});
    if(noPageReferences&&reply.failure.error==="web_url")
      searchFailures.set(reply,{failure:reply.failure,noPageReferences:true,key:authorized});
    if(searchUnusable&&reply.failure.error==="web_failed")
      searchFailures.set(reply,{failure:reply.failure,unusable:true});
    if(modelAfterSearch)searchFailures.set(reply,{failure:reply.failure,status:reply.failure.status,
      model:model.id,revision:config.revision});
    if(["output_limit","truncated","sustained_limit","sustained_usage"].includes(reply.failure.error))reply.incomplete=true;
  } finally {
    if(request.webTurn)void rpc("web.end",{webTurn:request.webTurn}).catch(report);
    retireTextWait(task);
    if (task.frame)cancelAnimationFrame(task.frame);
    if(photo)void rpc("image.clear",{token:photo.token}).catch(report);
    if(task.review)keepResearch(reply,task.review);
    const mark=captureReading();
    if(mark&&state===thread&&running===task&&typeof reply.text==="string"&&reply.text.length<=180000&&
       task.outputRun&&reply.text.startsWith(task.partialText))
      mark.point=captureLivePoint(mark,task.outputRun);
    delete message.pending;
    thread.messages.push(reply);
    running=null;
    clearStreamText(task);
    $("progress").classList.toggle("excerpt",false);
    $("progress").textContent="";
    $("partial").hidden=true;
    renderControls();
    renderMessages("reply",mark);
    try {
      await persist(thread);
      if(readReady&&readAt===readingRevision&&!task.cancelled&&!task.revoked&&!reply.failure&&!reply.partial&&
        !reply.incomplete&&!reply.webPartial&&!reply.workerLimitFallback&&state.messages[state.messages.length-1]===reply) {
        const rows=$("messages").children;
        beginReading(reply,rows[rows.length-1]?.querySelector(".read-aloud"),true);
      }
    } catch(e) {
      if(["large","context_bridge"].includes(e?.error)) {
        reply.unsaved=true;
        if(state.messages.includes(reply))renderMessages();
        notify(t("contextUnsaved"));
      } else notify(reason(e));
    }
  }
}
})();
