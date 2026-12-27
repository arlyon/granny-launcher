const links = [...document.querySelectorAll('h2 a')];
const toggle = document.querySelector('#toggle');
const statusText = document.querySelector('#status');
let navigate;
let requested = location.hash.slice(1);

function preview(open) {
  document.body.classList.toggle('open', open);
  toggle.setAttribute('aria-expanded', String(open));
  document.querySelector('main').inert = open;
  toggle.textContent = open ? 'Back to guide' : 'Try the phone';
  if (open && requested === 'lock') toggle.textContent = 'Demo PIN: 1996 · Back to guide';
}

toggle.onclick = () => preview(!document.body.classList.contains('open'));
function choose(id) {
  requested = id;
  if (toggle.offsetWidth) preview(true);
  navigate?.(id);
}
for (const link of links) {
  link.onclick = event => {
    if (event.ctrlKey || event.metaKey || event.shiftKey) return;
    event.preventDefault();
    choose(link.hash.slice(1));
  };
}

window.showChapter = function (id) {
  for (const link of links) {
    if (link.hash === '#' + id) link.setAttribute('aria-current', 'location');
    else link.removeAttribute('aria-current');
  }
  if (toggle.offsetWidth && id === 'lock') toggle.textContent = 'Demo PIN: 1996 · Back to guide';
  else if (document.body.classList.contains('open')) toggle.textContent = 'Back to guide';
  requested = id;
  history.replaceState(null, '', '#' + id);
  document.getElementById(id).scrollIntoView({behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'instant' : 'smooth'});
};
window.connectTour = function (go) {
  navigate = go;
  statusText.hidden = true;
  if (links.some(link => link.hash === '#' + requested)) go(requested);
  else links[0].setAttribute('aria-current', 'location');
};
window.addEventListener('hashchange', () => {
  if (links.some(link => link.hash === location.hash)) choose(location.hash.slice(1));
});
window.addEventListener('resize', () => {
  if (!toggle.offsetWidth) preview(false);
});
setTimeout(() => {
  if (!navigate) statusText.textContent = 'Phone not loading? Reload to retry.';
}, 20000);
