// Roda a cada visita do Turbo: escopo próprio, para não redeclarar as constantes.
(() => {
  const root=document.querySelector('.provocativa');if(!root)return;
  const menuButton=root.querySelector('.menu-toggle');const nav=root.querySelector('#main-nav');
  menuButton.addEventListener('click',()=>{const open=nav.classList.toggle('is-open');menuButton.setAttribute('aria-expanded',String(open));});
  nav.querySelectorAll('a').forEach(link=>link.addEventListener('click',()=>{nav.classList.remove('is-open');menuButton.setAttribute('aria-expanded','false');}));
  root.querySelector('#year').textContent=new Date().getFullYear();
})();
