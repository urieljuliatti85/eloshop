// Roda a cada visita do Turbo: escopo próprio e listeners de janela que se soltam quando a página sai.
(() => {
  const root = document.querySelector(".helu");
  if (!root) { return; }
  root.classList.add("is-js");
  const stop = new AbortController();
  const alive = () => { if (!root.isConnected) { stop.abort(); return false; } return true; };
  const motion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth";

  // Menu do celular: abre e fecha pelo botão, ao tocar num link, fora do menu ou com Esc.
  const topbar = root.querySelector(".bar");
  const toggle = topbar && topbar.querySelector(".menu-toggle");
  if (toggle) {
    const setOpen = (open) => {
      topbar.classList.toggle("is-open", open);
      toggle.setAttribute("aria-expanded", String(open));
      toggle.setAttribute("aria-label", open ? "Fechar menu" : "Abrir menu");
    };
    toggle.addEventListener("click", () => setOpen(!topbar.classList.contains("is-open")));
    topbar.querySelectorAll(".menu a").forEach((a) => a.addEventListener("click", () => setOpen(false)));
    document.addEventListener("click", (event) => { if (alive() && !topbar.contains(event.target)) { setOpen(false); } }, { signal: stop.signal });
    document.addEventListener("keydown", (event) => { if (event.key === "Escape") { setOpen(false); } }, { signal: stop.signal });
  }

  // Formulário de contato: abre o WhatsApp com a mensagem pronta.
  const form = root.querySelector("#whatsapp-form");
  if (form) {
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const text = "Olá, " + form.dataset.business + "! Meu nome é " + form.nome.value + ". " + form.mensagem.value;
      window.open("https://wa.me/" + form.dataset.number + "?text=" + encodeURIComponent(text), "_blank", "noopener");
    });
  }

  // Carrossel (celular): pontos e setas; no desktop a lista é uma grade e os controles ficam ocultos por CSS.
  const arrow = (kind, label, points) => {
    const b = document.createElement("button");
    b.type = "button";
    b.className = kind;
    b.setAttribute("aria-label", label);
    b.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><polyline points="' + points + '"/></svg>';
    return b;
  };
  root.querySelectorAll("[data-carousel]").forEach((el) => {
    const slides = el.children;
    if (slides.length < 2) { return; }
    const controls = document.createElement("div");
    controls.className = "carousel-controls";
    const dots = document.createElement("div");
    dots.className = "dots";
    dots.setAttribute("aria-hidden", "true");
    for (let d = 0; d < slides.length; d++) { dots.appendChild(document.createElement("span")); }
    const arrows = document.createElement("div");
    arrows.className = "arrows";
    const prev = arrow("prev", "Anterior", "15 18 9 12 15 6");
    const next = arrow("next", "Próximo", "9 18 15 12 9 6");
    arrows.append(prev, next);
    controls.append(dots, arrows);
    el.after(controls);

    const step = () => slides[1].offsetLeft - slides[0].offsetLeft;
    const update = () => {
      const atEnd = el.scrollLeft >= el.scrollWidth - el.clientWidth - 2;
      const index = atEnd ? slides.length - 1 : Math.round(el.scrollLeft / step());
      Array.from(dots.children).forEach((dot, i) => dot.classList.toggle("on", i === index));
      prev.disabled = el.scrollLeft <= 2;
      next.disabled = atEnd;
    };
    prev.addEventListener("click", () => el.scrollBy({ left: -step(), behavior: motion }));
    next.addEventListener("click", () => el.scrollBy({ left: step(), behavior: motion }));
    el.addEventListener("scroll", () => window.requestAnimationFrame(update), { passive: true });
    window.addEventListener("resize", () => { if (alive()) { update(); } }, { signal: stop.signal });
    update();
  });

  // Barra colada no topo (rolagem): o topo da loja, que fica atrás dela, passa a ter a cor da barra (CSS) e não aparece como faixa branca.
  const bar = root.querySelector(".bar");
  if (bar) {
    let pending = false;
    const stick = () => {
      pending = false;
      if (alive()) { root.classList.toggle("is-stuck", bar.getBoundingClientRect().top <= 16); }
    };
    window.addEventListener("scroll", () => { if (!pending) { pending = true; window.requestAnimationFrame(stick); } }, { passive: true, signal: stop.signal });
    stick();
  }

  // Menu: destaca o link da seção que está na tela (só na página do ateliê, onde as seções existem).
  const spy = [];
  root.querySelectorAll(".menu a").forEach((a) => {
    if (!a.hash || a.pathname !== window.location.pathname) { return; }
    const target = document.getElementById(a.hash.slice(1));
    if (target) { spy.push({ link: a, target }); }
  });
  if (spy.length) {
    let waiting = false;
    const mark = () => {
      waiting = false;
      if (!alive()) { return; }
      const limit = window.innerHeight * 0.4;
      let best = null, bestTop = -Infinity;
      spy.forEach((s) => { const top = s.target.getBoundingClientRect().top; if (top <= limit && top > bestTop) { best = s; bestTop = top; } });
      spy.forEach((s) => s.link.classList.toggle("active", s === best));
    };
    window.addEventListener("scroll", () => { if (!waiting) { waiting = true; window.requestAnimationFrame(mark); } }, { passive: true, signal: stop.signal });
    mark();
  }

  // Revelação suave ao rolar. Sem suporte ou com movimento reduzido, tudo aparece de uma vez.
  const items = root.querySelectorAll(".reveal");
  if (!("IntersectionObserver" in window) || motion === "auto") {
    items.forEach((item) => item.classList.add("in"));
    return;
  }
  const observer = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (entry.isIntersecting) { entry.target.classList.add("in"); observer.unobserve(entry.target); }
    });
  }, { threshold: 0.12 });
  items.forEach((item) => observer.observe(item));
})();
