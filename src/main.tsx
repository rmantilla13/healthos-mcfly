import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
// DM Sans, served from this app (never a font CDN: privacy.html promises nothing goes to third parties).
import '@fontsource-variable/dm-sans';
// The design system loads before App, so a page's own layout (src/styles/*.css, imported by the page) comes after it.
import './ui/ui.css';
import { App } from './App.tsx';

// No right-click menu and no dragging images, charts or links off the page, on every screen (sign-in included).
// Form fields keep both, so pasting and fixing typed text still work; selecting text and copying it with the
// keyboard work everywhere. Dropping a file onto an upload area is a different event (drop), and still works.
const editable = (t: EventTarget | null) => t instanceof Element && t.closest('input, textarea, select, [contenteditable]:not([contenteditable="false"])') !== null;
document.addEventListener('contextmenu', (e) => {
  if (!editable(e.target)) e.preventDefault();
});
document.addEventListener('dragstart', (e) => {
  if (!editable(e.target)) e.preventDefault();
});

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
