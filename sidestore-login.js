
function revealCase(){const id=location.hash.slice(1);const el=document.getElementById(id);if(el&&el.matches('#sidestore-login details.sd-case'))el.open=true}
document.querySelector('#sidestore-login .sd-pick')?.addEventListener('click',e=>{const link=e.target.closest('a');if(!link)return;const el=document.getElementById(link.hash.slice(1));if(el)el.open=true});
window.addEventListener('hashchange',revealCase);revealCase();
/* Progressive enhancement: the HTML/details guide works without JavaScript. */
(function(){
  'use strict';
  const root=document.getElementById('sidestore-login');
  if(!root)return;
  const cards=[...root.querySelectorAll('[data-sd-step]')];
  const motion=window.matchMedia('(prefers-reduced-motion: reduce)');
  const active=new WeakMap();
  function stop(card){const timer=active.get(card);if(timer)clearTimeout(timer);card.classList.remove('sd-playing');active.delete(card)}
  function replay(card){
    stop(card);
    if(document.hidden||motion.matches||!card.classList.contains('sd-visible')||!card.closest('details[open]'))return;
    void card.offsetWidth;
    card.classList.add('sd-playing');
    active.set(card,setTimeout(()=>stop(card),1900));
  }
  root.addEventListener('click',event=>{
    const button=event.target.closest('[data-sd-repeat]');
    if(button){const card=button.closest('[data-sd-step]');card.classList.add('sd-visible');replay(card)}
  });
  if('IntersectionObserver' in window){
    const observer=new IntersectionObserver(entries=>{
      entries.forEach(entry=>{
        const card=entry.target;
        card.classList.toggle('sd-visible',entry.isIntersecting);
        if(!entry.isIntersecting){stop(card);return}
        if(!card.dataset.sdOnce){card.dataset.sdOnce='true';replay(card)}
      });
    },{threshold:0.35});
    cards.forEach(card=>observer.observe(card));
  }else cards.forEach(card=>card.classList.add('sd-visible'));
  root.querySelectorAll('details.sd-case').forEach(section=>section.addEventListener('toggle',()=>{
    if(!section.open)section.querySelectorAll('[data-sd-step]').forEach(stop);
    else section.querySelectorAll('.sd-visible').forEach(card=>{if(!card.dataset.sdOnce){card.dataset.sdOnce='true';replay(card)}});
  }));
  document.addEventListener('visibilitychange',()=>{if(document.hidden)cards.forEach(stop)});
  const motionChanged=()=>{if(motion.matches)cards.forEach(stop)};
  if(motion.addEventListener)motion.addEventListener('change',motionChanged);
  else motion.addListener(motionChanged);
})();
