(() => {
  'use strict';
  const en = document.documentElement.lang === 'en';
  const tr = (fr, anglais) => en ? anglais : fr;

  // ---- L'arbre à cliquer ----
  // Numérotation Sosa : le père de n porte le numéro 2n, la mère 2n + 1.
  // Les personnes viennent de la famille inventée, assets/exemple.ged.
  const gens = {
    1: ['Camille', 'Lavergne', '', '2 avril 1986, à Mâcon'],
    2: ['Jean', 'Lavergne', '', '4 avril 1952, à Solutré-Pouilly'],
    3: ['Thérèse', 'Lavergne', '', '8 février 1954, à Roubaix'],
    4: ['Claude', 'Lavergne', 'Vigneron', '9 novembre 1925, à Solutré-Pouilly', '2 août 1992, à Tournus'],
    5: ['Marguerite', 'Roussel', '', '22 octobre 1925, à Vannes', '4 septembre 2010, à Lorient'],
    6: ['Jacques', 'Lavergne', 'Négociant', '1er mai 1926, à Tourcoing', '28 mars 1967, à Roubaix'],
    7: ['Augustine', 'Jacquot', 'Porcelainière', '27 octobre 1931, à Aubusson', '7 juillet 1972, à Aubusson'],
    8: ['Mathieu', 'Lavergne', 'Tonnelier', '26 janvier 1896, à Cluny', '14 mars 1965, à Solutré-Pouilly'],
    9: ['Berthe', 'Tessier', 'Aubergiste', '8 août 1900, à Solutré-Pouilly', '22 juin 1970, à Beaune'],
    10: ['Antoine', 'Roussel', '', '4 avril 1901, à Quimper', '23 mars 1972, à Douarnenez'],
    11: ['Jeanne', 'Tessier', '', '8 mars 1904, à Bailleul', '25 avril 1977, à Tourcoing'],
    12: ['Henri', 'Lavergne', '', '18 janvier 1890, à Roubaix', '13 mars 1966, à Roubaix'],
    13: ['Catherine', 'Sabatier', '', '12 mars 1890, à Roubaix', '4 septembre 1983, à Roubaix'],
    14: ['Benoît', 'Jacquot', '', '14 octobre 1895, à Limoges', '11 janvier 1951, à Brive-la-Gaillarde'],
    15: ['Françoise', 'Thibault', 'Cultivatrice', '28 octobre 1897, à Tournus', '9 novembre 1940, à Cluny'],
  };
  // Le mariage des parents de n.
  const mariages = {
    1: '22 mai 1977, à Lille', 2: '10 juillet 1948, à Lorient', 3: '17 octobre 1950, à Tulle',
    4: '26 novembre 1922, à Cluny', 5: '20 mai 1923, à Bailleul', 6: '1er septembre 1911, à Roubaix', 7: '10 septembre 1920, à Mâcon',
  };
  const couleurs = { 8: '#946200', 9: '#1F6FAE', 10: '#B03A6A', 11: '#437A1F', 6: '#6A4FC4', 7: '#94501C' };
  const couleur = (n) => { while (n > 1) { if (couleurs[n]) return couleurs[n]; n >>= 1; } return '#8B8778'; };
  const MOIS = { janvier: 'January', 'février': 'February', mars: 'March', avril: 'April', mai: 'May', juin: 'June', juillet: 'July', 'août': 'August', septembre: 'September', octobre: 'October', novembre: 'November', 'décembre': 'December' };
  const METIERS = { Vigneron: 'Winegrower', 'Négociant': 'Merchant', 'Porcelainière': 'Porcelain maker', Tonnelier: 'Cooper', Aubergiste: 'Innkeeper', Cultivatrice: 'Farmer' };
  // « 1er mai 1926, à Tourcoing » devient « 1 May 1926, in Tourcoing ».
  const quand = (t) => en ? t.replace(/^(\d+)(?:er)? (\S+) (\d+), à /, (_, j, m, a) => `${j} ${MOIS[m]} ${a}, in `) : t;
  const niveau = (n) => 31 - Math.clz32(n);

  const lien = (n) => {
    if (n === 1) return tr('L’arbre part de Camille', 'The tree starts from Camille');
    const pere = n % 2 === 0, g = niveau(n), cote = (n >> (g - 1)) === 2;
    if (en) return ['', '', cote ? 'Paternal grand' : 'Maternal grand', 'Great-grand'][g].concat(pere ? 'father' : 'mother').replace(/^./, (l) => l.toUpperCase()) + ' of Camille';
    if (g === 1) return (pere ? 'Le père' : 'La mère') + ' de Camille';
    if (g === 2) return (pere ? 'Le grand-père ' + (cote ? 'paternel' : 'maternel') : 'La grand-mère ' + (cote ? 'paternelle' : 'maternelle')) + ' de Camille';
    return 'L’arrière-grand-' + (pere ? 'père' : 'mère') + ' de Camille';
  };

  const arbre = document.getElementById('arbre'), fiche = document.getElementById('fiche');
  const NS = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(NS, 'svg');
  svg.setAttribute('aria-hidden', 'true');
  arbre.append(svg);
  const calme = matchMedia('(prefers-reduced-motion: reduce)');
  const boutons = {};
  let choisi = 8, x, y;

  const el = (nom, texte, classe) => {
    const e = document.createElement(nom);
    if (texte) e.textContent = texte;
    if (classe) e.className = classe;
    return e;
  };

  // Du plus proche au plus lointain, pour la touche Tab.
  for (const n of Object.keys(gens).map(Number)) {
    const b = el('button', gens[n][0]);
    b.type = 'button';
    b.append(el('span', ' ' + gens[n][1]));
    b.style.setProperty('--c', couleur(n));
    b.addEventListener('click', () => { choisi = n; montrer(); tracer(true); });
    boutons[n] = b;
    arbre.append(b);
  }

  const trait = (d, c, l, o) => {
    const p = document.createElementNS(NS, 'path');
    p.setAttribute('d', d); p.setAttribute('stroke', c); p.setAttribute('stroke-width', l);
    if (o) p.setAttribute('opacity', o);
    svg.append(p);
    return p;
  };
  // Du parent n vers son enfant.
  const courbe = (n) => {
    const a = x(n), b = x(n >> 1), m = (a + b) / 2;
    return `C${m} ${y(n)} ${m} ${y(n >> 1)} ${b} ${y(n >> 1)}`;
  };

  function tracer(anime) {
    const w = arbre.clientWidth, petit = w < 640, pas = petit ? 34 : 37, h = pas * 15;
    arbre.style.height = h + 'px';
    svg.setAttribute('viewBox', `0 0 ${w} ${h}`);
    for (const b of Object.values(boutons)) b.lastChild.hidden = petit;
    // Chaque personne a sa propre ligne : les noms ne se chevauchent jamais.
    const droite = w - boutons[1].offsetWidth - 4, gauche = petit ? 34 : Math.max(120, w * .24);
    const col = (droite - gauche) / 3;
    x = (n) => { const g = niveau(n); return g <= 3 ? droite - g * col : gauche - (g - 3) * gauche / (petit ? 2 : 2.4); };
    y = (n) => { const g = niveau(n); return ((n - (1 << g)) + .5) * h / (1 << g); };
    svg.replaceChildren();
    for (let n = 63; n > 1; n--) trait(`M${x(n)} ${y(n)}` + courbe(n), couleur(n), [0, 4, 3.5, 3, 1.8, 1.2][niveau(n)], .75);
    for (const [n, b] of Object.entries(boutons)) { b.style.left = x(+n) + 'px'; b.style.top = y(+n) + 'px'; }
    if (choisi === 1) return;
    let d = `M${x(choisi)} ${y(choisi)}`;
    for (let n = choisi; n > 1; n >>= 1) d += courbe(n);
    const fil = trait(d, '#B3280F', 7);
    if (anime && !calme.matches && fil.animate) {
      const l = fil.getTotalLength();
      fil.animate([{ strokeDasharray: `${l} ${l}`, strokeDashoffset: l }, { strokeDasharray: `${l} ${l}`, strokeDashoffset: 0 }], { duration: 650, easing: 'cubic-bezier(.3,0,.2,1)' });
    }
  }

  function montrer() {
    const chemin = new Set();
    for (let n = choisi; n; n >>= 1) chemin.add(n);
    for (const [n, b] of Object.entries(boutons)) {
      b.classList.toggle('chemin', chemin.has(+n));
      b.setAttribute('aria-pressed', String(+n === choisi));
    }
    const [prenom, nom, metier, naissance, deces] = gens[choisi];
    const dl = el('dl');
    const ligne = (signe, titre, texte) => {
      const d = el('div'), t = el('dt');
      t.append(el('i', signe), titre);
      d.append(t, el('dd', texte));
      dl.append(d);
    };
    ligne('°', tr('Naissance', 'Birth'), quand(naissance));
    if (choisi > 1) {
      const c = gens[choisi ^ 1];
      ligne('x', `${tr('Mariage avec', 'Marriage with')} ${c[0]} ${c[1]}`, quand(mariages[choisi >> 1]));
    }
    if (deces) ligne('+', tr('Décès', 'Death'), quand(deces));
    fiche.replaceChildren(el('p', lien(choisi), 'lien'), el('h3', `${prenom} ${nom}`), ...(metier ? [el('p', tr(metier, METIERS[metier]), 'metier')] : []), dl);
  }

  montrer();
  tracer(true);
  let largeur = arbre.clientWidth;
  new ResizeObserver(() => { if (arbre.clientWidth !== largeur) { largeur = arbre.clientWidth; tracer(); } }).observe(arbre);
  if (document.fonts) document.fonts.ready.then(() => tracer());

  // ---- Menu sur téléphone ----
  const tete = document.querySelector('.tete'), menu = document.querySelector('.menu');
  const deplier = (oui) => { tete.classList.toggle('ouvert', oui); menu.setAttribute('aria-expanded', String(oui)); };
  menu.addEventListener('click', () => deplier(!tete.classList.contains('ouvert')));
  document.getElementById('menu').addEventListener('click', (e) => { if (e.target.closest('a')) deplier(false); });
  tete.addEventListener('keydown', (e) => { if (e.key === 'Escape' && tete.classList.contains('ouvert')) { deplier(false); menu.focus(); } });

  // Les volets des généalogistes sont fermés sur téléphone, ouverts ailleurs.
  const etroit = matchMedia('(max-width: 44rem)');
  const volets = () => { for (const d of document.querySelectorAll('.volets details')) { d.open = !etroit.matches; d.firstElementChild.tabIndex = etroit.matches ? 0 : -1; } };
  etroit.addEventListener('change', volets);
  volets();

  // ---- Langue ----
  for (const a of document.querySelectorAll('[data-langue]')) {
    a.addEventListener('click', () => { try { localStorage.setItem('langue', a.dataset.langue); } catch (e) { /* stockage refusé */ } });
  }

  // ---- Bandeau cookies ----
  // Le site n'en dépose pas : le bandeau informe, il n'y a rien à accepter ou refuser.
  const bandeau = document.getElementById('cookies');
  let lu = false;
  try { lu = localStorage.getItem('cookies-lu') === '1'; } catch (e) { /* stockage refusé */ }
  bandeau.hidden = lu;
  bandeau.querySelector('button').addEventListener('click', () => {
    bandeau.hidden = true;
    try { localStorage.setItem('cookies-lu', '1'); } catch (e) { /* stockage refusé */ }
  });

  // ---- Installation ----
  const ua = navigator.userAgent;
  const mobile = /Android|iPhone|iPad|Mobile/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
  const systeme = mobile ? null : /Windows/.test(ua) ? 'windows' : /Macintosh/.test(ua) ? 'mac' : /Linux|X11/.test(ua) ? 'linux' : null;
  const cles = ['windows', 'mac', 'linux'];
  const onglet = (c) => document.getElementById('o-' + c), panneau = (c) => document.getElementById('p-' + c);
  const ouvrir = (cle) => {
    for (const c of cles) {
      onglet(c).setAttribute('aria-selected', String(c === cle));
      onglet(c).tabIndex = c === cle ? 0 : -1;
      panneau(c).hidden = c !== cle;
    }
  };
  document.querySelector('.onglets').hidden = false;
  cles.forEach((c, i) => {
    panneau(c).setAttribute('role', 'tabpanel');
    panneau(c).setAttribute('aria-labelledby', 'o-' + c);
    onglet(c).addEventListener('click', () => ouvrir(c));
    onglet(c).addEventListener('keydown', (e) => {
      const d = { ArrowRight: 1, ArrowLeft: 2 }[e.key];
      if (!d) return;
      const v = cles[(i + d) % 3];
      ouvrir(v); onglet(v).focus();
    });
  });
  ouvrir(systeme || 'windows');
  if (systeme) {
    const b = document.getElementById('telecharger');
    b.href = panneau(systeme).querySelector('a').href;
    b.textContent = tr('Télécharger pour ', 'Download for ') + { windows: 'Windows', mac: 'Mac', linux: 'Linux' }[systeme];
    // Le fichier se télécharge, et la page montre quoi en faire.
    b.addEventListener('click', () => document.getElementById('installer').scrollIntoView());
  }
  // Un téléphone ne peut pas ouvrir Filiation : il envoie le lien vers un ordinateur.
  if (mobile) {
    const envoyer = document.getElementById('envoyer'), lien = document.querySelector('link[rel=canonical]').href;
    envoyer.hidden = false;
    document.getElementById('telecharger').hidden = true;
    envoyer.addEventListener('click', async () => {
      if (!navigator.share) { location.href = `mailto:?subject=Filiation&body=${encodeURIComponent(lien)}`; return; }
      try { await navigator.share({ title: 'Filiation', url: lien }); } catch (e) { /* partage annulé */ }
    });
  }
  for (const a of document.querySelectorAll('[data-systeme]')) a.addEventListener('click', () => ouvrir(a.dataset.systeme));
})();
