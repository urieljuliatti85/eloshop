// Roda a cada visita do Turbo: escopo próprio e listeners de janela que se soltam quando a página sai.
(() => {
  const root = document.querySelector(".isabel");
  if (!root) { return; }
  root.classList.add("is-js");
  const stop = new AbortController();
  const alive = () => { if (!root.isConnected) { stop.abort(); return false; } return true; };
  const reduced = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Topo: sombra ao rolar.
  const header = root.querySelector(".header");
  if (header) {
    // is-stuck: o topo do ateliê encostou na borda da janela; o CSS esconde, então, o topo da EloShop.
    const update = () => {
      if (!alive()) { return; }
      header.classList.toggle("scrolled", window.scrollY > 50);
      root.classList.toggle("is-stuck", header.getBoundingClientRect().top <= 0);
    };
    window.addEventListener("scroll", update, { passive: true, signal: stop.signal });
    update();
  }

  // Menu do celular: abre e fecha pelo botão, ao tocar num link, fora do menu ou com Esc.
  const toggle = root.querySelector(".menu-toggle");
  const nav = root.querySelector(".nav");
  if (toggle && nav) {
    const setOpen = (open) => {
      nav.classList.toggle("open", open);
      toggle.setAttribute("aria-expanded", String(open));
      toggle.setAttribute("aria-label", open ? "Fechar menu" : "Abrir menu");
      toggle.textContent = open ? "×" : "☰";
    };
    toggle.addEventListener("click", () => setOpen(!nav.classList.contains("open")));
    nav.querySelectorAll("a").forEach((a) => a.addEventListener("click", () => setOpen(false)));
    document.addEventListener("click", (event) => { if (alive() && !header.contains(event.target)) { setOpen(false); } }, { signal: stop.signal });
    document.addEventListener("keydown", (event) => { if (event.key === "Escape") { setOpen(false); } }, { signal: stop.signal });
  }

  // Menu: destaca o link da seção que está na tela (só na página do ateliê, onde as seções existem).
  const spy = [];
  root.querySelectorAll(".nav a").forEach((a) => {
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

  // Ordenação das peças (só reordena o que já está na página).
  const list = root.querySelector("#products");
  const sort = root.querySelector("#sort");
  if (list && sort) {
    const cards = [...list.querySelectorAll(".product")];
    sort.addEventListener("change", () => {
      const mode = sort.value;
      [...cards].sort((a, b) => {
        if (mode === "low") { return Number(a.dataset.price) - Number(b.dataset.price); }
        if (mode === "high") { return Number(b.dataset.price) - Number(a.dataset.price); }
        if (mode === "name") { return a.dataset.name.localeCompare(b.dataset.name, "pt-BR"); }
        return cards.indexOf(a) - cards.indexOf(b);
      }).forEach((card) => list.appendChild(card));
    });
  }

  // Revelação suave ao rolar. Sem suporte ou com movimento reduzido, tudo aparece de uma vez.
  const items = root.querySelectorAll(".reveal");
  if (!("IntersectionObserver" in window) || reduced) {
    items.forEach((item) => item.classList.add("visible"));
  } else {
    const observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) { entry.target.classList.add("visible"); observer.unobserve(entry.target); }
      });
    }, { threshold: 0.12 });
    items.forEach((item) => observer.observe(item));
  }

  // Números: contam até o valor final quando entram na tela (o HTML já traz o valor final).
  const counters = root.querySelectorAll("[data-count]");
  if ("IntersectionObserver" in window && !reduced) {
    const counter = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) { return; }
        const el = entry.target, final = Number(el.dataset.count), start = performance.now();
        counter.unobserve(el);
        const tick = (now) => {
          const progress = Math.min((now - start) / 1300, 1);
          el.textContent = Math.round(final * (1 - Math.pow(1 - progress, 3)));
          if (progress < 1 && el.isConnected) { requestAnimationFrame(tick); }
        };
        el.textContent = "0";
        requestAnimationFrame(tick);
      });
    }, { threshold: 0.6 });
    counters.forEach((el) => counter.observe(el));
  }

  // Depoimentos.
  const quote = root.querySelector("#quote");
  if (quote) {
    const author = root.querySelector("#quoteAuthor"), index = root.querySelector("#quoteIndex");
    const items = [...root.querySelectorAll("#quote-source [data-quote]")].map((el) => [el.textContent, el.dataset.quote]);
    let current = 0;
    const render = () => {
      quote.textContent = items[current][0];
      author.textContent = "— " + items[current][1];
      index.textContent = String(current + 1).padStart(2, "0") + " / " + String(items.length).padStart(2, "0");
    };
    const go = (step) => { current = (current + step + items.length) % items.length; render(); };
    root.querySelector("#next").addEventListener("click", () => go(1));
    root.querySelector("#prev").addEventListener("click", () => go(-1));
  }
})();
