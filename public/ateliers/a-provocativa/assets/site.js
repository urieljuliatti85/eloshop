  const menuButton=document.querySelector('.menu-toggle');const nav=document.querySelector('#main-nav');
  menuButton.addEventListener('click',()=>{const open=nav.classList.toggle('is-open');menuButton.setAttribute('aria-expanded',String(open));});
  nav.querySelectorAll('a').forEach(link=>link.addEventListener('click',()=>{nav.classList.remove('is-open');menuButton.setAttribute('aria-expanded','false');}));
  document.querySelector('#year').textContent=new Date().getFullYear();
