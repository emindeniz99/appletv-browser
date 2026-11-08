// The panel's entry. The loader runs this script once the TV has sent the bundle, with the
// connection already on `window.tvRemote` and `<div id="root">` (panel.html) in the page. Its
// style, panel.css, is built into app.css beside it.

import { createRoot } from 'react-dom/client';
import { App } from './App';
import './viewport';

createRoot(document.getElementById('root') as HTMLElement).render(<App />);
