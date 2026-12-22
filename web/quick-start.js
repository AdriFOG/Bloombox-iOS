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
  const initial={stage:0,substep:0,mode:'new',shell:false,vpn:false,developer:false,paired:false,finished:false,opened:false};
  let q={...initial};
  try {
    const stored=JSON.parse(localStorage.getItem(KEY)||'null');
    if(stored && typeof stored==='object') {
      q.stage=Number.isInteger(stored.stage)&&stored.stage>=0&&stored.stage<=3?stored.stage:0;
      q.substep=Number.isInteger(stored.substep)&&stored.substep>=0?stored.substep:0;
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
      trust:'Con una cuenta gratuita, la firma dura 7 días. Al abrir BloomBox, la app revisa la firma e intenta renovarla automáticamente si quedan 3 días o menos. Ábrela cada 2 o 3 días con la renovación automática y la VPN de firma activadas. Revisa que la fecha de vencimiento se actualice. Conserva tu instalación y datos; no elimines la app para probar.',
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
      trust:'With a free account, signing lasts 7 days. When you open BloomBox, it checks the signature and tries to renew it automatically if 3 days or less remain. Open it every 2 or 3 days with automatic renewal and the signing VPN enabled. Check that the expiration date updates. Keep your app and data; do not delete the installation to experiment.',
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

  // Visual-only rollout. ?ui=legacy restores the exact previous stage-zero screen.
  const USE_NEW_OPTION_PREVIEW=new URLSearchParams(location.search).get('ui')!=='legacy';
  let previewPaused=false;
  const previewText={
    es:{demo:'Ejemplo animado',newDesc:'Te guiamos para preparar tu iPhone e instalar BloomBox desde cero.',existingDesc:'Usa tu instalación actual para actualizar BloomBox o instalar su IPA con SideStore, sin repetir la preparación inicial.',tools:'Prepara tu iPhone',vpn:'Configura la VPN',ready:'Instala BloomBox',existing:'Tu app actual',update:'Instala o actualiza',finish:'Abre BloomBox',settings:'Ajustes',pause:'Pausar animación',play:'Reproducir animación',choose:'Elige tu método',newStep:'Primera vez',existingStep:'Ya lo tengo',illustrative:'Solo es una demostración visual.',install:'Instalación',prep:'Preparar',done:'Listo para abrir'},
    en:{demo:'Animated example',newDesc:'We guide you through preparing your iPhone and installing BloomBox from scratch.',existingDesc:'Use your existing setup to update BloomBox or install its IPA with SideStore, without repeating initial preparation.',tools:'Prepare your iPhone',vpn:'Set up the VPN',ready:'Install BloomBox',existing:'Your current app',update:'Install or update',finish:'Open BloomBox',settings:'Settings',pause:'Pause animation',play:'Play animation',choose:'Choose your method',newStep:'First time',existingStep:'Already installed',illustrative:'This is only a visual demonstration.',install:'Installation',prep:'Prepare',done:'Ready to open'}
  };
  function pv(k){return (previewText[language]||previewText.es)[k]}
  function legacyStart(){
    return '<h2>'+tr('stage0')+'</h2><p class="q-muted">'+tr('stage0hint')+'</p>'+
      '<div class="q-options">'+
      '<label class="q-option"><input type="radio" name="qMode" value="new"'+(q.mode==='new'?' checked':'')+'><span><strong>'+tr('new')+'</strong><small>'+tr('newHint')+'</small></span></label>'+
      '<label class="q-option"><input type="radio" name="qMode" value="existing"'+(q.mode==='existing'?' checked':'')+'><span><strong>'+tr('existing')+'</strong><small>'+tr('existingHint')+'</small></span></label></div>'+
      '<p class="q-note">'+tr('legal')+'</p>';

  }
  function previewIcon(name,body){return '<span class="q-demo-icon q-demo-'+name+'" aria-hidden="true">'+body+'</span>'}
  function visualFrame(kind,step,title,body){
    return '<div class="q-demo-frame q-demo-frame-'+step+'"><span class="q-demo-step">0'+(step+1)+' / 03</span><div class="q-demo-art">'+body+'</div><strong>'+title+'</strong><span class="q-demo-mini-progress"><i></i><i></i><i></i></span></div>'
  }
  function startVisual(){
    const isNew=q.mode==='new';
    const bloom=previewIcon('bloom','<img src="assets/bloombox.svg" alt="">');
    const terminal=previewIcon('terminal','<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m4 6 6 6-6 6m9 0h7"/></svg>');
    const vpn=previewIcon('vpn','<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="m12 3 8 3v6c0 4-4 7-8 9-4-2-8-5-8-9V6z"/><path d="m8 12 3 3 5-6"/></svg>');
    const gear=previewIcon('gear','<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="2.7"/><path d="M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10 2 2M5 19l2-2M17 7l2-2"/></svg>');
    const download=previewIcon('download','<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3v12m-5-5 5 5 5-5M4 16v5h16v-5"/></svg>');
    const side=previewIcon('side','<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><rect x="5" y="3" width="14" height="18" rx="4"/><path d="M9 10h6m-3-3v6"/></svg>');
    const pair=(icon,label)=>'<div class="q-demo-item">'+icon+'<small>'+label+'</small></div>';
    const frames=isNew?[
      visualFrame('new',0,pv('tools'),'<div class="q-demo-pair">'+pair(terminal,'a-Shell mini')+pair(gear,pv('settings'))+'</div>'),
      visualFrame('new',1,pv('vpn'),vpn+'<div class="q-demo-chip">Clash Mi · Loopback</div>'),
      visualFrame('new',2,pv('ready'),bloom+'<div class="q-demo-chip">siboot · IPA</div>')
    ]:[
      visualFrame('existing',0,pv('existing'),'<div class="q-demo-pair">'+pair(bloom,'BloomBox')+pair(side,'SideStore')+'</div>'),
      visualFrame('existing',1,pv('update'),download+'<div class="q-demo-chip">BloomBox · IPA</div><div class="q-demo-load"><i></i></div>'),
      visualFrame('existing',2,pv('finish'),bloom+'<div class="q-demo-chip">'+pv('done')+'</div>')
    ];
    return '<div class="q-start-preview" data-preview-mode="'+q.mode+'" data-paused="'+previewPaused+'"><div class="q-demo-top"><span>'+pv('demo')+'</span><button class="q-demo-toggle" type="button" data-q-preview-toggle aria-pressed="'+previewPaused+'" aria-label="'+pv(previewPaused?'play':'pause')+'">'+(previewPaused?'▶':'Ⅱ')+'</button></div>'+
      '<div class="q-demo-stage" aria-hidden="true"><div class="q-demo-phone"><div class="q-demo-screen"><div class="q-demo-island"></div>'+frames.join('')+'<div class="q-demo-home"></div></div></div><div class="q-demo-route"><span class="q-demo-route-dot">1</span><small>'+pv(isNew?'prep':'existing')+'</small><span class="q-demo-route-line"></span><span class="q-demo-route-dot">2</span><small>'+pv('install')+'</small><span class="q-demo-route-line"></span><span class="q-demo-route-dot">3</span><small>'+pv('finish')+'</small></div></div>'+
      '<p class="q-demo-description">'+pv(isNew?'newDesc':'existingDesc')+'</p><small class="q-demo-disclaimer">'+pv('illustrative')+'</small></div>'
  }
  function startScreen(){
    if(!USE_NEW_OPTION_PREVIEW)return legacyStart();
    // Keep original markup hidden and inert, and retain its exact implementation above.
    const legacy=legacyStart().replace(/name="qMode"/g,'name="legacyQMode" disabled');
    return '<div id="legacy-start-options" hidden inert aria-hidden="true">'+legacy+'</div>'+
      '<div id="start-option-preview"><h2>'+tr('stage0')+'</h2><p class="q-muted">'+tr('stage0hint')+'</p>'+
      '<div class="q-options q-visual-options">'+
      '<label class="q-option"><input type="radio" name="qMode" value="new"'+(q.mode==='new'?' checked':'')+'><span><strong>'+tr('new')+'</strong><small>'+tr('newHint')+'</small></span><span class="q-option-mark" aria-hidden="true">✦</span></label>'+
      '<label class="q-option"><input type="radio" name="qMode" value="existing"'+(q.mode==='existing'?' checked':'')+'><span><strong>'+tr('existing')+'</strong><small>'+tr('existingHint')+'</small></span><span class="q-option-mark" aria-hidden="true">↻</span></label></div>'+
      startVisual()+'<p class="q-note">'+tr('legal')+'</p></div>';
  }


  // Visual tutorials are illustrative only. They never launch apps or mark requirements.
  const guideCopy={
    es:{
      guide:'Así se hace',previous:'Anterior',next:'Siguiente',tap:'Toca aquí',get:'Obtener',open:'Abrir',files:'Archivos',connected:'Conectada',on:'Activado',settings:'Ajustes',privacy:'Privacidad y seguridad',developer:'Modo de desarrollador',trust:'Confiar',management:'VPN y gestión de dispositivos',download:'Descargar',save:'Guardar en Archivos',select:'Selecciona la IPA',confirm:'Marca la casilla',check:'Comprueba que funciona',ifAsked:'Solo si iOS lo solicita',manual:'Confirmación manual',update:'Actualizar',existing:'Ya lo tengo',downloaded:'Archivo descargado',
      shell:['Instala y abre a-Shell mini','Pulsa Obtener en App Store y abre a-Shell mini al menos una vez. Permite la red local si iOS te lo solicita.'],
      vpn:['Configura Loopback','Instala Clash Mi, importa el perfil Loopback y conecta esa VPN local. Si tu LocalDevVPN ya funciona, consérvala.'],
      dev:['Activa el modo de desarrollador','En Ajustes → Privacidad y seguridad, activa el modo de desarrollador. LL Pair es opcional si no aparece.'],
      existingPrep:['Conserva tu instalación','Si BloomBox o SideStore ya funciona, no borres la app ni repitas la configuración.'],
      existingTool:['Usa tu herramienta actual','En BloomBox puedes usar su actualizador; con SideStore puedes instalar la IPA oficial.'],
      ipa:['Descarga y guarda la IPA','Pulsa Descargar IPA oficial y guarda el archivo de BloomBox en Archivos.'],
      siboot:['Abre siboot','Abre siboot desde a-Shell mini. Si el acceso directo falla, revisa el comando que muestra el instalador y ejecútalo manualmente.'],
      choose:['Elige la IPA de BloomBox','En siboot toca Install → Custom .ipa → Choose File y selecciona el archivo oficial que descargaste.'],
      paired:['Confirma la instalación','Si siboot solicita emparejar el iPhone, sigue sus instrucciones locales. Confirma los pasos solo cuando hayas terminado.'],
      updateApp:['Actualiza desde BloomBox','Si ya tienes BloomBox, usa el actualizador integrado. No hace falta eliminar tu instalación.'],
      sideApp:['O instala con SideStore','Abre SideStore y selecciona la IPA oficial descargada. Confirma la instalación cuando realmente termine.'],
      trustApp:['Confía en tu cuenta si hace falta','Si iOS lo solicita, ve a Ajustes → General → VPN y gestión de dispositivos y confía en tu cuenta.'],
      openApp:['Abre BloomBox','Busca el icono de BloomBox en tu pantalla de inicio y tócalo para abrir la app.'],
      finishApp:['Comprueba y finaliza','Cuando hayas comprobado que BloomBox funciona, marca la casilla y pulsa Finalizar.']
    },
    en:{
      guide:'How to do it',previous:'Previous',next:'Next',tap:'Tap here',get:'Get',open:'Open',files:'Files',connected:'Connected',on:'Enabled',settings:'Settings',privacy:'Privacy & Security',developer:'Developer Mode',trust:'Trust',management:'VPN & Device Management',download:'Download',save:'Save to Files',select:'Select the IPA',confirm:'Check the box',check:'Check that it works',ifAsked:'Only if iOS asks',manual:'Manual confirmation',update:'Update',existing:'Already installed',downloaded:'File downloaded',
      shell:['Install and open a-Shell mini','Tap Get in the App Store and open a-Shell mini at least once. Allow local network access if iOS asks.'],
      vpn:['Set up Loopback','Install Clash Mi, import the Loopback profile and connect that local VPN. Keep LocalDevVPN if it already works.'],
      dev:['Enable Developer Mode','Go to Settings → Privacy & Security and enable Developer Mode. LL Pair is optional if the setting is missing.'],
      existingPrep:['Keep your installation','If BloomBox or SideStore already works, do not remove the app or repeat setup.'],
      existingTool:['Use your current installer','Use the built-in BloomBox updater, or install the official IPA with SideStore.'],
      ipa:['Download and save the IPA','Tap Download official IPA and save the BloomBox file to Files.'],
      siboot:['Open siboot','Open siboot in a-Shell mini. If the shortcut fails, review the command shown by the installer and run it manually.'],
      choose:['Choose the BloomBox IPA','In siboot tap Install → Custom .ipa → Choose File and select the official file you downloaded.'],
      paired:['Confirm the installation','If siboot requests pairing, follow its local instructions. Confirm each step only after completing it.'],
      updateApp:['Update from BloomBox','If BloomBox is already installed, use its built-in updater. Do not remove your installation.'],
      sideApp:['Or install with SideStore','Open SideStore and select the downloaded official IPA. Confirm only when installation has actually finished.'],
      trustApp:['Trust your account if needed','If iOS asks, go to Settings → General → VPN & Device Management and trust your account.'],
      openApp:['Open BloomBox','Find the BloomBox icon on the Home Screen and tap it to open the app.'],
      finishApp:['Check and finish','After confirming BloomBox works, check the box and tap Finish.']
    }
  };
  const guideWords=()=>guideCopy[language]||guideCopy.es;
  const guideSteps=()=>q.stage===1?(q.mode==='new'?['shell','vpn','dev']:['existingPrep','existingTool']):q.stage===2?(q.mode==='new'?['ipa','siboot','choose','paired']:['updateApp','ipa','sideApp']):['trustApp','openApp','finishApp'];
  let guideIndex=0,guideKey='',guideTimer=0,guideObserver=null,guideVisible=true;
  const guideMotion=matchMedia('(prefers-reduced-motion: reduce)');
  function guideArt(id){
    const w=guideWords();
    const bloom='<img src="assets/bloombox.svg" class="q-guide-app-icon" alt="">';
    const icon=(glyph,cls='')=>'<span class="q-guide-glyph '+cls+'">'+glyph+'</span>';
    const head=(label)=>'<div class="q-guide-app-head">'+label+'</div>';
    const button=(label)=>'<span class="q-guide-fake-button q-guide-target">'+label+'</span>';
    const row=(label,tail='',cls='')=>'<div class="q-guide-row '+cls+'"><span>'+label+'</span>'+tail+'</div>';
    const toggle=(label)=>row(label,'<span class="q-guide-switch q-guide-target"><i></i></span>');
    const check=(label)=>row(label,'<span class="q-guide-fake-check q-guide-target">✓</span>');
    const app=(name,im)=>'<div class="q-guide-app">'+im+'<strong>'+name+'</strong></div>';
    const card=(body)=>'<div class="q-guide-mock">'+body+'</div>';
    switch(id){
      case 'shell':return card(head('App Store')+app('a-Shell mini',icon('›_','terminal'))+button(w.get)+row(w.open,'<b>›</b>')+'<div class="q-guide-terminal">a-Shell mini<br><span>›_</span><i></i></div>');
      case 'vpn':return card(head('Clash Mi')+row('Loopback','<b>›</b>','highlight')+toggle(w.connected)+'<div class="q-guide-status">VPN · Loopback</div>');
      case 'dev':return card(head(w.settings)+row(w.privacy,'<b>›</b>')+toggle(w.developer)+row('LL Pair','<b>+</b>')+'<div class="q-guide-status">'+w.on+'</div>');
      case 'existingPrep':return card(head(w.existing)+app('BloomBox',bloom)+app('SideStore',icon('+','side'))+'<div class="q-guide-status">✓</div>');
      case 'existingTool':return card(head('BloomBox / SideStore')+app('BloomBox',bloom)+button(w.update)+row('SideStore · IPA','<b>›</b>'));
      case 'ipa':return card(head('BloomBox · IPA')+app('BloomBox.ipa',icon('↓','file'))+button(w.download)+row(w.save,'<b>›</b>','highlight')+'<div class="q-guide-file">'+icon('▤','file')+'<span>BloomBox.ipa</span></div>');
      case 'siboot':return card(head('a-Shell mini')+'<div class="q-guide-terminal">siboot<br>────────<br><span>› Install</span><i></i></div>'+button(tr('openSiboot'))+row(tr('copyCommand'),'','small'));
      case 'choose':return card(head('siboot')+row('Install','<b>›</b>')+row('Custom .ipa','<b>›</b>')+row('Choose File','<b>›</b>','highlight')+'<div class="q-guide-file q-guide-target">'+icon('▤','file')+'<span>BloomBox.ipa</span></div>');
      case 'paired':return card(head(w.manual)+row('siboot','<b>›</b>')+check(language==='en'?'Pairing (if requested)':'Pairing (si se solicita)')+check(language==='en'?'Installation finished':'Instalación terminada')+'<div class="q-guide-status">'+w.confirm+'</div>');
      case 'updateApp':return card(head('BloomBox')+app('BloomBox',bloom)+button(w.update)+'<div class="q-guide-load"><i></i></div>');
      case 'sideApp':return card(head('SideStore')+app('SideStore',icon('+','side'))+row('BloomBox.ipa','<b>›</b>','highlight')+button(tr('installButton'))+'<div class="q-guide-load"><i></i></div>');
      case 'trustApp':return card(head(w.settings)+row('General','<b>›</b>')+row(w.management,'<b>›</b>')+button(w.trust)+'<div class="q-guide-status">'+w.ifAsked+'</div>');
      case 'openApp':return card(head('iPhone')+'<div class="q-guide-homegrid"><i></i><i></i><i></i><i></i><i></i><i></i><div class="q-guide-home-bloom q-guide-target">'+bloom+'<small>BloomBox</small></div><i></i><i></i></div>'+button(w.open));
      default:return card(head('BloomBox')+app('BloomBox',bloom)+check(w.check)+button(tr('complete')));
    }
  }
  function stageVisual(){
    const key=q.stage+':'+q.mode, steps=guideSteps(),w=guideWords();
    if(guideKey!==key){guideKey=key;guideIndex=0}
    guideIndex=Math.min(guideIndex,steps.length-1);
    return '<div class="q-start-preview q-stage-preview" data-q-guide data-paused="'+previewPaused+'"><div class="q-demo-top"><span>'+w.guide+' · '+pv('demo')+'</span><button class="q-demo-toggle" type="button" data-q-preview-toggle aria-pressed="'+previewPaused+'" aria-label="'+pv(previewPaused?'play':'pause')+'">'+(previewPaused?'▶':'Ⅱ')+'</button></div>'+
      '<div class="q-guide-stage"><div class="q-demo-phone q-guide-phone" aria-hidden="true"><div class="q-demo-screen"><div class="q-demo-island"></div>'+steps.map((id,i)=>'<div class="q-guide-frame'+(i===guideIndex?' current':'')+'" data-guide-frame="'+i+'">'+guideArt(id)+'</div>').join('')+'<div class="q-demo-home"></div></div></div>'+
      '<div class="q-guide-caption">'+steps.map((id,i)=>'<div data-guide-caption="'+i+'"'+(i===guideIndex?'':' hidden')+'><small class="q-guide-number">'+(i+1)+' / '+steps.length+'</small><strong>'+w[id][0]+'</strong><p>'+w[id][1]+'</p></div>').join('')+'</div></div>'+
      '<div class="q-guide-controls"><button type="button" data-q-guide-move="-1" aria-label="'+w.previous+'">‹</button><div class="q-guide-dots">'+steps.map((_,i)=>'<button type="button" data-q-guide-index="'+i+'" aria-label="'+(i+1)+' / '+steps.length+'"'+(i===guideIndex?' aria-current="true"':'')+'></button>').join('')+'</div><button type="button" data-q-guide-move="1" aria-label="'+w.next+'">›</button></div>'+
      '<small class="q-demo-disclaimer">'+pv('illustrative')+'</small></div>'
  }
  function stopGuide(){clearTimeout(guideTimer);guideTimer=0;if(guideObserver){guideObserver.disconnect();guideObserver=null}}
  function scheduleGuide(){
    clearTimeout(guideTimer);guideTimer=0;
    if(quick.hidden||document.hidden||previewPaused||guideMotion.matches||!guideVisible||!quick.querySelector('[data-q-guide]'))return;
    guideTimer=setTimeout(()=>moveGuide(guideIndex+1),5500)
  }
  function moveGuide(i){
    const panel=quick.querySelector('[data-q-guide]');if(!panel)return;
    const count=guideSteps().length;guideIndex=(i+count)%count;
    panel.querySelectorAll('[data-guide-frame]').forEach(el=>el.classList.toggle('current',Number(el.dataset.guideFrame)===guideIndex));
    panel.querySelectorAll('[data-guide-caption]').forEach(el=>el.hidden=Number(el.dataset.guideCaption)!==guideIndex);
    panel.querySelectorAll('[data-q-guide-index]').forEach(el=>{if(Number(el.dataset.qGuideIndex)===guideIndex)el.setAttribute('aria-current','true');else el.removeAttribute('aria-current')});
    scheduleGuide()
  }
  function startGuide(){
    stopGuide();const panel=quick.querySelector('[data-q-guide]');if(!panel)return;
    guideVisible=true;
    if('IntersectionObserver'in window){guideObserver=new IntersectionObserver(entries=>{guideVisible=entries[0].isIntersecting;scheduleGuide()},{threshold:.15});guideObserver.observe(panel)}
    scheduleGuide()
  }
  document.addEventListener('visibilitychange',scheduleGuide);
  if(guideMotion.addEventListener)guideMotion.addEventListener('change',scheduleGuide);

  function baseScreen(){
    if(q.stage===0) return startScreen();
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
      const releaseURL=ipa?ipa.slice(0,ipa.lastIndexOf('/')).replace('/releases/download/','/releases/tag/'):'https://github.com/AdriFOG/Bloombox-iOS/releases/latest';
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

  // A single actionable screen at a time. The old full-stage renderer is retained.
  const stepNumber=()=>Math.max(0,Math.min(guideSteps().length-1,Number.isInteger(q.substep)?q.substep:0));
  const activeStep=()=>guideSteps()[stepNumber()];
  const splitActive=()=>USE_NEW_OPTION_PREVIEW&&q.stage>0;
  function stepReady(){
    if(!splitActive())return true;
    switch(activeStep()){
      case 'shell':return q.shell;
      case 'vpn':return q.vpn;
      case 'dev':return q.developer;
      case 'ipa':return q.mode==='existing'||loaded;
      case 'paired':return q.paired&&q.finished&&loaded;
      case 'sideApp':return q.finished&&loaded;
      case 'finishApp':return q.opened;
      default:return true;
    }
  }
  function stepVisual(id){
    const w=guideWords();
    return '<div class="q-start-preview q-stage-preview q-single-preview" data-paused="'+previewPaused+'"><div class="q-demo-top"><span>'+pv('demo')+'</span><button class="q-demo-toggle" type="button" data-q-preview-toggle aria-pressed="'+previewPaused+'" aria-label="'+pv(previewPaused?'play':'pause')+'">'+(previewPaused?'▶':'Ⅱ')+'</button></div>'+
      '<div class="q-guide-stage"><div class="q-demo-phone q-guide-phone" aria-hidden="true"><div class="q-demo-screen"><div class="q-demo-island"></div><div class="q-guide-frame current">'+guideArt(id)+'</div><div class="q-demo-home"></div></div></div><div class="q-guide-caption"><div><small class="q-guide-number">'+(stepNumber()+1)+' / '+guideSteps().length+'</small><strong>'+w[id][0]+'</strong><p>'+w[id][1]+'</p></div></div></div>'+
      '<small class="q-demo-disclaimer">'+pv('illustrative')+'</small></div>'
  }
  function stepTools(id){
    const tool=(body)=>'<div class="q-tool">'+body+'</div>';
    const existing=q.mode==='existing';
    const ipa=loaded?selectedIPA():'';
    const releaseURL=ipa?ipa.slice(0,ipa.lastIndexOf('/')).replace('/releases/download/','/releases/tag/'):'https://github.com/AdriFOG/Bloombox-iOS/releases/latest';
    switch(id){
      case 'shell':return '<p class="q-note">'+tr('wifi')+'</p>'+tool(ext('https://apps.apple.com/app/id1543537943',tr('installButton'),'q-button q-main')+check('shell',tr('alreadyShell')))+'<p class="q-note">'+tr('experimental')+'</p>';
      case 'vpn':return tool('<div class="q-actions">'+ext('https://apps.apple.com/app/clash-mi/id6744321968',tr('installButton'),'q-button q-main')+ext('https://iamgasgass.github.io/iLoaderX/loopback.html',tr('loopback'),'q-button')+'</div><small>'+tr('vpnOther')+'</small>'+check('vpn',tr('alreadyVpn')));
      case 'dev':return tool(ext('https://apps.apple.com/mx/app/ll-pair/id6819981217',tr('llPair'),'q-button')+check('developer',tr('alreadyDev')))+'<p class="q-note">'+tr('manually')+'</p>';
      case 'existingPrep':return '<p class="q-note">'+tr('existingReady')+'</p>';
      case 'existingTool':return tool('<p>'+tr('installedRoute')+'</p>');
      case 'ipa':return tool((existing?'<p class="q-note">'+(language==='en'?'Skip this download if you are using the in-app updater.':'Si usas el actualizador integrado, no necesitas descargar la IPA aquí.')+'</p>':'')+
        (ipa?ext(ipa,tr('downloadIPA'),'q-button q-main'):'<p class="q-note" role="status">'+tr(fetching?'loading':'noIPA')+'</p>')+
        '<div class="q-actions">'+ext(releaseURL,tr('release'),'q-button')+'</div>'+
        (phase==='backup'?'<small>'+tr('backup')+'</small>':'')+
        (!ipa&&!fetching?'<button type="button" class="q-button" data-q-action="retry-ipa">'+(language==='en'?'Try again':'Reintentar')+'</button>':''));
      case 'siboot':return tool('<div class="q-actions">'+ext('ashellmini://siboot',tr('openSiboot'),'q-button q-main')+'<button type="button" class="q-button" data-q-action="copy">'+tr('copyCommand')+'</button></div><p class="q-note">'+tr('manualLaunch')+'</p><pre class="q-command" tabindex="0">'+SHELL_COMMAND+'</pre><p class="q-note" aria-live="polite">'+copyStatus+'</p>'+ext('https://github.com/FrizzleM/siboot/blob/main/ashell/README.md','siboot · GitHub','q-link'))+'<p class="q-note">'+tr('localOnly')+'</p>';
      case 'choose':return tool('<p>'+tr('newRoute')+'</p>');
      case 'paired':return tool(check('paired',tr('pair'))+check('finished',tr('done')))+'<details class="q-help"><summary>'+tr('connectionIssue')+'</summary><p>'+tr('connectionFix')+'</p><pre>siboot update</pre></details><p class="q-note">'+tr('localOnly')+' '+tr('private')+'</p>';
      case 'updateApp':return '<p class="q-note">'+tr('installedRoute')+'</p>';
      case 'sideApp':return tool('<p>'+tr('trust')+'</p>'+check('finished',tr('existingDone'))+(!loaded&&!fetching?'<p class="q-note">'+tr('noIPA')+'</p><button type="button" class="q-button" data-q-action="retry-ipa">'+(language==='en'?'Try again':'Reintentar')+'</button>':''))+'<p class="q-note">'+tr('private')+'</p>';
      case 'trustApp':return '<p class="q-note">'+tr('step3hint')+'</p>';
      case 'openApp':return '<p class="q-note">'+tr('trust')+'</p>';
      case 'finishApp':return tool(check('opened',tr('checked')))+tool('<h3>'+tr('quickSupport')+'</h3><p>'+tr('supportDesc')+'</p><button type="button" class="q-button" data-q-action="advanced">'+tr('advanced')+'</button>');
      default:return '';
    }
  }
  function splitScreen(){
    const id=activeStep(),w=guideWords(),n=stepNumber(),count=guideSteps().length;
    return '<div class="q-substep-head"><span>'+tr(q.stage===1?'prep':q.stage===2?'install':'finish')+' · '+(n+1)+' / '+count+'</span><div class="q-substep-progress" aria-hidden="true">'+guideSteps().map((_,i)=>'<i class="'+(i<=n?'filled':'')+'"></i>').join('')+'</div></div><h2>'+w[id][0]+'</h2>'+stepVisual(id)+stepTools(id);
  }
  function setSubstep(n){
    q.substep=Math.max(0,Math.min(guideSteps().length-1,n));saveQuick();renderQuick();window.scrollTo(0,0);
  }

  function screen(){return splitActive()?splitScreen():baseScreen();}
  function footer(){
    if(splitActive()){
      const last=stepNumber()===guideSteps().length-1,complete=q.stage===3&&last;
      return '<nav class="q-navigation"><button type="button" class="q-button q-back" data-q-action="back">'+tr('back')+'</button><button type="button" class="q-button q-main" data-q-action="next"'+(stepReady()?'':' disabled')+'>'+(complete?tr('complete'):tr('start'))+'</button></nav><button type="button" class="q-advanced" data-q-action="advanced">'+tr('advanced')+'</button>';
    }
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
    startGuide();
  }
  function hideQuick(){
    stopGuide();
    quick.hidden=true;
    document.documentElement.dataset.quickFlow='false';
  }
  function openQuickFlow(stage,substep){
    byId('landing').hidden=true;
    byId('wizard').hidden=true;
    quick.hidden=false;
    if(Number.isInteger(stage)){const target=Math.max(0,Math.min(3,stage));if(target!==q.stage){q.stage=target;q.substep=0}}
    if(Number.isInteger(substep))q.substep=substep<0?guideSteps().length-1:substep;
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
    if(el.matches('[name="qMode"]')){q.mode=el.value==='existing'?'existing':'new';q.substep=0;q.finished=false;q.paired=false;q.opened=false}
    if(el.matches('[data-q-check]'))q[el.dataset.qCheck]=el.checked;
    saveQuick();
    if(q.stage===0&&USE_NEW_OPTION_PREVIEW&&el.matches('[name="qMode"]')){const panel=quick.querySelector('.q-start-preview');if(panel){panel.outerHTML=startVisual();return}}
    renderQuick();
  });
  quick.addEventListener('click',async event=>{
    const guideMove=event.target.closest('[data-q-guide-move]'),guideDot=event.target.closest('[data-q-guide-index]');
    if(guideMove||guideDot){moveGuide(guideDot?Number(guideDot.dataset.qGuideIndex):guideIndex+Number(guideMove.dataset.qGuideMove));return}
    const previewToggle=event.target.closest('[data-q-preview-toggle]');
    if(previewToggle){previewPaused=!previewPaused;const panel=previewToggle.closest('.q-start-preview');panel.dataset.paused=String(previewPaused);previewToggle.setAttribute('aria-pressed',String(previewPaused));previewToggle.setAttribute('aria-label',pv(previewPaused?'play':'pause'));previewToggle.textContent=previewPaused?'▶':'Ⅱ';scheduleGuide();return}
    const button=event.target.closest('[data-q-action]');
    if(!button)return;
    const action=button.dataset.qAction;
    if(action==='back'){
      if(q.stage===0)goQuickHome();
      else if(splitActive()&&stepNumber()>0)setSubstep(stepNumber()-1);
      else openQuickFlow(q.stage-1,splitActive()&&q.stage>1?-1:0);
    }else if(action==='next'){
      if(splitActive()){
        if(!stepReady())return;
        if(stepNumber()<guideSteps().length-1){setSubstep(stepNumber()+1);return}
      }
      if(q.stage===3){if(q.opened){q.stage=0;q.substep=0;q.paired=false;q.finished=false;q.opened=false;saveQuick();goQuickHome()}return}
      const destination=q.stage+1;
      if(q.stage===0&&requestConsent(destination))return;
      if(q.stage===1&&q.mode==='new'&&!(q.shell&&q.vpn&&q.developer))return;
      if(q.stage===2&&(!loaded||!q.finished||(q.mode==='new'&&!q.paired)))return;
      openQuickFlow(destination);
    }else if(action==='retry-ipa'&&q.stage===2&&termsAccepted()){
      if(!fetching&&!loaded){void prepareIPA();renderQuick()}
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
