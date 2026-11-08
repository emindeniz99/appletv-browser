// Keeps the panel inside what the phone shows while the keyboard is up (owner, 2026-11-08: in Type
// the iOS keyboard pushed the page up and the status pill slid under the clock). iOS Safari keeps
// the layout viewport's size when the keyboard opens and pans a smaller visual viewport over it
// instead, so a column sized to 100dvh is partly under the keyboard and scrolled to the field. The
// panel's column follows the visual viewport while the keyboard is up (its height and top,
// `--vv-height` and `--vv-top`, under `keyboard` on the root, panel.css `.keyboard .app`), and
// drops what is not needed while typing. Without the keyboard it stays at 100dvh, which stops
// above Safari's floating bottom bar where the visual viewport does not.

const viewport = window.visualViewport;

if (viewport) {
  const root = document.documentElement;
  const apply = () => {
    root.style.setProperty('--vv-height', `${Math.round(viewport.height)}px`);
    root.style.setProperty('--vv-top', `${Math.round(viewport.offsetTop)}px`);
    // A keyboard takes far more than Safari's bars do when they collapse or come back.
    root.classList.toggle('keyboard', window.innerHeight - viewport.height > 150);
  };
  viewport.addEventListener('resize', apply);
  viewport.addEventListener('scroll', apply);
  apply();
}
