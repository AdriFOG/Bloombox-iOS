/* BloomBox Installer: assisted four-stage route. The original nine-step guide remains available. */
(function () {
  'use strict';
  const byId = id => document.getElementById(id);
  const quick = document.createElement('div');
  quick.id = 'quick-flow';
  quick.hidden = true;
  quick.setAttribute('aria-label','BloomBox quick installer');
  byId('wizard').after(quick);
  const KEY='bloombox-quick-flow-v1';
  const initial={stage:0,mode:'new',shell:false,vpn:false,developer:false,paired:false,finished:false,opened:false};
  let q={...initial};
  try {
    const stored=JSON.parse(localStorage.getItem(KEY)||'null');
    if(stored && typeof stored==='object') {
      q.stage=Number.isInteger(stored.stage)&&stored.stage>=0&&stored.stage<=3?stored.stage:0;
      q.mode=stored.mode==='existing'?'existing':'new';
      for(const k of ['shell','vpn','developer','paired','finished','opened'])q[k]=stored[k]===true;
    }
  } catch {}
  let pendingConsent=null,fetching=false,loaded=false,loadFailed=false,copyStatus='';
  const textMap={
    es:{
      title:'Instala BloomBox', subtitle:'Sin computadora · Paso a paso', before:'Inicio',prep:'Preparar',install:'Instalar',finish:'Finalizar',
      new:'Primera instalación', newHint:'Todavía no tengo las herramientas.',existing:'Ya tengo BloomBox o SideStore',existingHint:'Quiero instalar o actualizar sin empezar de cero.',
      start:'Continuar',back:'Atrás',home:'Volver al inicio',advanced:'Ver guía detallada de 9 pasos',manually:'Las confirmaciones son manuales; Safari no puede comprobar tus apps.',
      stage0:'¿Cómo quieres empezar?',stage0hint:'Solo veremos los pasos que necesitas.',stage1:'Prepara tu iPhone',stage1hint:'Instala cada herramienta con un toque. Si ya la tienes, marca la casilla.',
      ashell:'a-Shell mini',ashellDesc:'Abre la terminal al menos una vez y permite la red local si iOS lo solicita.',installButton:'Instalar',alreadyShell:'Ya instalé y abrí a-Shell mini.',
      vpnTitle:'Clash Mi + Loopback',vpnDesc:'Instala Clash Mi, agrega el perfil Loopback y conecta solo esta VPN local.',
      loopback:'Configurar Loopback',alreadyVpn:'Mi VPN local ya está configurada y conectada.',vpnOther:'Si ya usas LocalDevVPN y funciona, no necesitas cambiarla.',
      developerTitle:'Modo de desarrollador',developerDesc:'En Ajustes → Privacidad y seguridad, activa Modo de desarrollador. LL Pair es opcional si no aparece.',
      llPair:'Instalar LL Pair (opcional)',alreadyDev:'Activé el modo desarrollador o revisaré el paso cuando siboot lo solicite.',
      wifi:'Conéctate a Wi-Fi y usa un iPhone compatible con iOS 27 o posterior.',allReady:'Confirma los tres requisitos para continuar.',existingReady:'Si ya tienes una instalación que funciona, no reinstales ni borres nada. Puedes continuar directamente.',
      stage2:'Instala la versión estable',downloadIPA:'Descargar IPA oficial',release:'Ver release oficial',loading:'Consultando versión estable…',backup:'Se utiliza una versión verificada de respaldo. Puede no ser la más reciente.',
      noIPA:'No se pudo preparar una IPA válida. Consulta la publicación oficial o usa la guía detallada.',
      installedRoute:'Desde BloomBox usa su actualizador. Si necesitas reinstalar o instalar desde SideStore, descarga la IPA y ábrela desde tu instalador actual.',
      newRoute:'Descarga la IPA y guárdala en Archivos. Después abre siboot en a-Shell mini → Install → Custom .ipa → Choose File. Revisa que sea BloomBox antes de instalar.',
      openSiboot:'Abrir siboot',copyCommand:'Copiar comando de siboot',copied:'Comando copiado. Revísalo antes de pegarlo y pulsar Return.',copyFailed:'No se pudo copiar. Usa el texto del comando.',manualLaunch:'Si no abre automáticamente, inicia a-Shell mini y pega el comando manualmente.',
      pair:'Emparejé el iPhone o siboot no lo solicitó.',done:'siboot confirmó que terminó la instalación.',existingDone:'Instalé la IPA con mi herramienta o completé la actualización.',
      localOnly:'Usa la cuenta de Apple y el código solo en el asistente local de siboot, nunca en esta página. No compartas archivos de emparejamiento.',
      connectionIssue:'¿siboot dice «Connect LocalDevVPN»?',connectionFix:'Con Clash Mi + Loopback conectado, vuelve a a-Shell mini, ejecuta siboot update y reintenta. No borres pairing ni certificados.',
      step3:'Comprueba que funciona',step3hint:'Abre BloomBox desde tu pantalla de inicio. Si iOS lo solicita, confía en tu cuenta desde Ajustes → General → VPN y gestión de dispositivos.',
      trust:'Las firmas gratuitas suelen durar 7 días. Conserva tu instalación y datos; no elimines la app para probar.',
      checked:'Abrí BloomBox y funciona.',complete:'Finalizar y volver al inicio',quickSupport:'Tengo un problema',supportDesc:'Abre el método detallado para ver los tutoriales y soluciones de instalación.',
      legal:'Los términos y la privacidad se revisan antes de mostrar las instrucciones. La web no solicita contraseñas ni pairing.',experimental:'La instalación desde cero con a-Shell mini sigue siendo experimental.',
      needConfirmation:'Confirma lo que has completado para continuar.',choose:'Selecciona una opción para empezar.',
      private:'No ejecutamos comandos automáticamente ni detectamos el éxito de la instalación desde Safari.'
    },
    en:{
      title:'Install BloomBox',subtitle:'No computer · Step by step',before:'Start',prep:'Prepare',install:'Install',finish:'Finish',
      new:'First-time install',newHint:'I have not installed the tools yet.',existing:'I already have BloomBox or SideStore',existingHint:'I want to install or update without starting over.',
      start:'Continue',back:'Back',home:'Back to home',advanced:'View detailed nine-step guide',manually:'Confirmations are manual; Safari cannot check which apps are installed.',
      stage0:'How would you like to begin?',stage0hint:'We only show the steps you need.',stage1:'Prepare your iPhone',stage1hint:'Install each tool in one tap. Check it off if you already have it.',
      ashell:'a-Shell mini',ashellDesc:'Open the terminal at least once; allow local network access if iOS asks.',installButton:'Install',alreadyShell:'I installed and opened a-Shell mini.',
      vpnTitle:'Clash Mi + Loopback',vpnDesc:'Install Clash Mi, add the Loopback profile and connect only this local VPN.',
      loopback:'Set up Loopback',alreadyVpn:'My local VPN is configured and connected.',vpnOther:'If you already use LocalDevVPN successfully, you do not need to change it.',
      developerTitle:'Developer Mode',developerDesc:'Go to Settings → Privacy & Security → Developer Mode. LL Pair is optional if the option is missing.',
      llPair:'Install LL Pair (optional)',alreadyDev:'I enabled Developer Mode or will check when siboot requests it.',
      wifi:'Connect to Wi-Fi and use a compatible iPhone running iOS 27 or newer.',allReady:'Confirm all three prerequisites to continue.',existingReady:'If your installation works, do not reinstall or remove anything. Continue directly.',
      stage2:'Install the stable release',downloadIPA:'Download official IPA',release:'View official release',loading:'Checking the latest stable release…',backup:'A verified fallback release is being used. It may not be the newest.',
      noIPA:'Unable to prepare a valid IPA. Check the official release or use the detailed guide.',
      installedRoute:'Use the in-app updater in BloomBox. If you need to reinstall or use SideStore, download the IPA and open it with your existing installer.',
      newRoute:'Download the IPA and save it to Files. Open siboot in a-Shell mini → Install → Custom .ipa → Choose File. Check that it says BloomBox before installing.',
      openSiboot:'Open siboot',copyCommand:'Copy siboot command',copied:'Command copied. Review it before pasting and pressing Return.',copyFailed:'Could not copy. Use the displayed command.',
      manualLaunch:'If the shortcut fails, open a-Shell mini and paste the command manually.',
      pair:'I paired the iPhone or siboot did not require pairing.',done:'siboot reported installation completed.',existingDone:'I installed the IPA using my installer or finished the update.',
      localOnly:'Enter your Apple Account and verification code only in the local siboot assistant, never on this website. Do not share pairing files.',
      connectionIssue:'Does siboot say “Connect LocalDevVPN”?',connectionFix:'With Clash Mi + Loopback connected, return to a-Shell mini, run siboot update, then try again. Do not delete pairing or certificates.',
      step3:'Check that BloomBox works',step3hint:'Open BloomBox from your Home Screen. If iOS asks, trust your account in Settings → General → VPN & Device Management.',
      trust:'Free signatures usually last seven days. Keep your app and data; do not delete the installation to experiment.',
      checked:'I opened BloomBox and confirmed it works.',complete:'Finish and return home',quickSupport:'I have a problem',supportDesc:'Open the detailed guide for tutorials and troubleshooting.',
      legal:'Terms and privacy are reviewed before installation instructions. This website never asks for passwords or pairing.',experimental:'The first-time a-Shell mini installation is still experimental.',
      needConfirmation:'Confirm what you have completed to continue.',choose:'Select an option to begin.',
      private:'We never run commands automatically or detect installation success from Safari.'
    }
  };
  function tr(key){return (textMap[language]||textMap.es)[key]||key}
  function saveQuick(){try{localStorage.setItem(KEY,JSON.stringify(q))}catch{}}
  const ext=(url,label,cls)=>'<a class="'+(cls||'q-button')+'" href="'+url+'" rel="noopener noreferrer" target="_blank">'+label+'</a>';
  function check(key,label){
    return '<label class="q-check"><input type="checkbox" data-q-check="'+key+'"'+(q[key]?' checked':'')+'><span>'+label+'</span></label>';
  }
  function head(){
    const labels=['before','prep','install','finish'];
    return '<div class="q-brand"><img src="assets/bloom-floating.svg" alt="" width="64" height="64"><div><strong>BloomBox Installer</strong><small>'+tr('subtitle')+'</small></div></div>'+
      '<div class="q-progress" role="group" aria-label="Progress">'+labels.map((key,i)=>'<div class="'+(q.stage===i?'current':i<q.stage?'complete':'')+'"><span></span><small>'+tr(key)+'</small></div>').join('')+'</div>';
  }
  function screen(){
    if(q.stage===0) return '<h2>'+tr('stage0')+'</h2><p class="q-muted">'+tr('stage0hint')+'</p>'+
      '<div class="q-options">'+
      '<label class="q-option"><input type="radio" name="qMode" value="new"'+(q.mode==='new'?' checked':'')+'><span><strong>'+tr('new')+'</strong><small>'+tr('newHint')+'</small></span></label>'+
      '<label class="q-option"><input type="radio" name="qMode" value="existing"'+(q.mode==='existing'?' checked':'')+'><span><strong>'+tr('existing')+'</strong><small>'+tr('existingHint')+'</small></span></label></div>'+
      '<p class="q-note">'+tr('legal')+'</p>';
    if(q.stage===1 && q.mode==='existing')return '<h2>'+tr('stage1')+'</h2><p class="q-muted">'+tr('existingReady')+'</p>'+
      '<div class="q-tool"><h3>BloomBox / SideStore</h3><p>'+tr('installedRoute')+'</p></div>';
    if(q.stage===1)return '<h2>'+tr('stage1')+'</h2><p class="q-muted">'+tr('stage1hint')+'</p><p class="q-note">'+tr('wifi')+'</p>'+
      '<div class="q-tool"><h3>1 · '+tr('ashell')+'</h3><p>'+tr('ashellDesc')+'</p>'+
      ext('https://apps.apple.com/app/id1543537943',tr('installButton'),'q-button q-main')+check('shell',tr('alreadyShell'))+'</div>'+
      '<div class="q-tool"><h3>2 · '+tr('vpnTitle')+'</h3><p>'+tr('vpnDesc')+'</p>'+
      '<div class="q-actions">'+ext('https://apps.apple.com/app/clash-mi/id6744321968',tr('installButton'),'q-button q-main')+
      ext('https://iamgasgass.github.io/iLoaderX/loopback.html',tr('loopback'),'q-button')+'</div>'+
      '<small>'+tr('vpnOther')+'</small>'+check('vpn',tr('alreadyVpn'))+'</div>'+
      '<div class="q-tool"><h3>3 · '+tr('developerTitle')+'</h3><p>'+tr('developerDesc')+'</p>'+
      ext('https://apps.apple.com/mx/app/ll-pair/id6819981217',tr('llPair'),'q-button')+check('developer',tr('alreadyDev'))+'</div>'+
      '<p class="q-note">'+tr('manually')+' '+tr('experimental')+'</p>';
    if(q.stage===2){
      const ipa=loaded?selectedIPA():'';
      const url=ipa?new URL(ipa):null;
      const releaseURL=url?url.origin+url.pathname.slice(0,url.pathname.lastIndexOf('/')).replace('/releases/download/','/releases/tag/'):'https://github.com/AdriFOG/Bloombox-iOS/releases/latest';
      const download=ipa?ext(ipa,tr('downloadIPA'),'q-button q-main'):'<p class="q-note" role="status">'+tr(fetching?'loading':'noIPA')+'</p>';
      return '<h2>'+tr('stage2')+'</h2><p class="q-muted">'+tr(q.mode==='existing'?'installedRoute':'newRoute')+'</p>'+
        '<div class="q-tool"><h3>BloomBox · IPA</h3>'+download+
        '<div class="q-actions">'+ext(releaseURL,tr('release'),'q-button')+'</div>'+
        (phase==='backup'?'<small>'+tr('backup')+'</small>':'')+'</div>'+
        (q.mode==='new'?'<div class="q-tool"><h3>siboot</h3>'+
           '<div class="q-actions">'+ext('ashellmini://siboot',tr('openSiboot'),'q-button q-main')+
           '<button type="button" class="q-button" data-q-action="copy">'+tr('copyCommand')+'</button></div>'+
           '<p class="q-note">'+tr('manualLaunch')+'</p><pre class="q-command" tabindex="0">'+SHELL_COMMAND+'</pre>'+
           '<p class="q-note" aria-live="polite">'+copyStatus+'</p>'+
           ext('https://github.com/FrizzleM/siboot/blob/main/ashell/README.md','siboot · GitHub','q-link')+'</div>'+
           '<p class="q-note">'+tr('localOnly')+'</p>'+
           check('paired',tr('pair'))+check('finished',tr('done'))+
           '<details class="q-help"><summary>'+tr('connectionIssue')+'</summary><p>'+tr('connectionFix')+'</p><pre>siboot update</pre></details>':
           '<div class="q-tool"><p>'+tr('trust')+'</p></div>'+
           check('finished',tr('existingDone'))) +
        '<p class="q-note">'+tr('private')+'</p>';
    }
    return '<div class="q-done"><img src="assets/mascots/bloom-happy.svg" alt="" width="115" height="115"><h2>'+tr('step3')+'</h2>'+
      '<p>'+tr('step3hint')+'</p></div><div class="q-tool"><p>'+tr('trust')+'</p>'+check('opened',tr('checked'))+'</div>'+
      '<div class="q-tool"><h3>'+tr('quickSupport')+'</h3><p>'+tr('supportDesc')+'</p>'+
      '<button type="button" class="q-button" data-q-action="advanced">'+tr('advanced')+'</button></div>';
  }
  function footer(){
    const canNext=q.stage===0||q.stage===1&&(q.mode==='existing'||q.shell&&q.vpn&&q.developer)||
      q.stage===2&&(q.mode==='existing'?q.finished:q.paired&&q.finished)&&loaded;
    return '<nav class="q-navigation">'+
      '<button type="button" class="q-button q-back" data-q-action="back">'+(q.stage===0?tr('home'):tr('back'))+'</button>'+
      '<button type="button" class="q-button q-main" data-q-action="next"'+(q.stage===3?(q.opened?'':' disabled'):canNext?'':' disabled')+'>'+
        (q.stage===3?tr('complete'):tr('start'))+'</button></nav>'+
      '<button type="button" class="q-advanced" data-q-action="advanced">'+tr('advanced')+'</button>';
  }
  function renderQuick(){
    if(quick.hidden)return;
    quick.innerHTML='<div class="q-shell">'+head()+'<section class="q-panel">'+screen()+footer()+'</section></div>';
    document.documentElement.dataset.quickFlow='true';
  }
  function hideQuick(){
    quick.hidden=true;
    document.documentElement.dataset.quickFlow='false';
  }
  function openQuickFlow(stage){
    byId('landing').hidden=true;
    byId('wizard').hidden=true;
    quick.hidden=false;
    if(Number.isInteger(stage))q.stage=Math.max(0,Math.min(3,stage));
    if(q.stage>0&&!termsAccepted()){requestConsent(q.stage);return}
    if(q.stage===2&&!loaded&&!fetching)void prepareIPA();
    saveQuick();renderQuick();window.scrollTo(0,0);
  }
  window.openQuickFlow=openQuickFlow;
  function goQuickHome(){
    hideQuick();
    goHome();
  }
  function requestConsent(destination){
    if(termsAccepted())return false;
    pendingConsent=destination;
    hideQuick();
    byId('landing').hidden=true;
    byId('wizard').hidden=false;
    guideMode=false;
    showTerms(1);
    return true;
  }
  async function prepareIPA(){
    if(fetching||loaded||!termsAccepted())return;
    fetching=true;loadFailed=false;
    try{
      byId('app').value='Bloombox-iOS';
      choiceMade=true;
      setIcon();
      await load();
      loaded=Boolean(selectedIPA());
      loadFailed=!loaded;
    }catch{loadFailed=true}
    finally{fetching=false;renderQuick()}
  }
  quick.addEventListener('change',event=>{
    const el=event.target;
    if(el.matches('[name="qMode"]')){q.mode=el.value==='existing'?'existing':'new';q.finished=false;q.paired=false;q.opened=false}
    if(el.matches('[data-q-check]'))q[el.dataset.qCheck]=el.checked;
    saveQuick();renderQuick();
  });
  quick.addEventListener('click',async event=>{
    const button=event.target.closest('[data-q-action]');
    if(!button)return;
    const action=button.dataset.qAction;
    if(action==='back'){
      if(q.stage===0)goQuickHome();else openQuickFlow(q.stage-1);
    }else if(action==='next'){
      if(q.stage===3){if(q.opened){q.stage=0;q.paired=false;q.finished=false;q.opened=false;saveQuick();goQuickHome()}return}
      const destination=q.stage+1;
      if(q.stage===0&&requestConsent(destination))return;
      if(q.stage===1&&q.mode==='new'&&!(q.shell&&q.vpn&&q.developer))return;
      if(q.stage===2&&(!loaded||!q.finished||(q.mode==='new'&&!q.paired)))return;
      openQuickFlow(destination);
    }else if(action==='advanced'){
      hideQuick();openWizard(0,false);
    }else if(action==='copy'&&loaded&&termsAccepted()&&q.mode==='new'){
      try{await navigator.clipboard.writeText(SHELL_COMMAND);copyStatus=tr('copied')}
      catch{copyStatus=tr('copyFailed')}
      renderQuick();
    }
  });
  byId('termsAccept').addEventListener('click',()=>{
    if(pendingConsent===null||!termsAccepted())return;
    const destination=pendingConsent;pendingConsent=null;
    openQuickFlow(destination);
  });
  // An explicit return path when the user declines to accept the terms.
  const backFromTerms=document.createElement('button');
  backFromTerms.type='button';
  backFromTerms.className='home-link';
  backFromTerms.textContent='← BloomBox';
  backFromTerms.addEventListener('click',()=>{
    pendingConsent=null;
    openQuickFlow(0);
  });
  byId('termsStep').append(backFromTerms);
  byId('lang').addEventListener('click',renderQuick);
  byId('clear').addEventListener('click',()=>{
    q={...initial};loaded=false;fetching=false;pendingConsent=null;copyStatus='';
    try{localStorage.removeItem(KEY)}catch{}
    hideQuick();
  });
})();
