'use strict';
// Privacy policy and EULA: shows one of the two languages of the page, from ?lang= (the game's links)
// or else from the browser, and lets the reader switch. Without JavaScript both are shown.

(function () {
  const articles = [...document.querySelectorAll('article')];
  const buttons = [...document.querySelectorAll('nav button')];

  function show(lang) {
    articles.forEach((el) => { el.hidden = el.lang !== lang; });
    buttons.forEach((el) => el.setAttribute('aria-pressed', String(el.value === lang)));
    document.documentElement.lang = lang;
    document.title = `${document.querySelector(`article[lang="${lang}"] h1`).textContent} - Ice Skating`;
  }

  buttons.forEach((el) => el.addEventListener('click', () => {
    show(el.value);
    window.history.replaceState(null, '', `?lang=${el.value}`);
  }));
  document.querySelector('nav').hidden = false;

  const wanted = new URLSearchParams(window.location.search).get('lang') || navigator.language || '';
  show(wanted.toLowerCase().startsWith('it') ? 'it' : 'en');
})();
