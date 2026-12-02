import type { Page } from '@playwright/test';

// What the two desktop rules look at (PM line 151, rules for the work):
//  1. NO PANEL WITH ITS OWN SCROLL BAR ON A PAGE: a visible box that scrolls up and down by itself (overflow auto or scroll, with more inside than shows) that is not
//     a dialog and not the page itself. A dialog (role=dialog, or a fixed window over the page) may scroll.
//  2. THE MAIN COLUMN IS NOT NARROWER THAN 700 PX at 1280: the widest direct child of <main> (or, if main has one wrapper, the wrapper's widest child).
export interface ScrollPanel { what: string; clientHeight: number; scrollHeight: number }
export interface Layout {
  width: number;
  height: number;
  scrollPanels: ScrollPanel[];
  mainColumn: number;
  mainWidth: number;
  pageOverflowX: number;
  firstScreenBottomOfMainContent: number;
  cutOff: string[];
}

export async function measureLayout(page: Page): Promise<Layout> {
  return page.evaluate(() => {
    const visible = (el: Element) => {
      const r = el.getBoundingClientRect();
      if (r.width <= 0 || r.height <= 0) return false;
      for (let n: Element | null = el; n && n !== document.body; n = n.parentElement) {
        const cs = getComputedStyle(n);
        if (cs.display === 'none' || cs.visibility === 'hidden') return false;
      }
      return true;
    };
    const name = (el: Element) => {
      const e = el as HTMLElement;
      const cls = (typeof e.className === 'string' ? e.className : '').split(/\s+/).filter(Boolean).slice(0, 4).join('.');
      const text = (e.innerText || '').replace(/\s+/g, ' ').trim().slice(0, 40);
      return `${el.tagName.toLowerCase()}${cls ? `.${cls}` : ''}${text ? ` "${text}"` : ''}`;
    };
    const inDialog = (el: Element) => {
      for (let n: Element | null = el; n && n !== document.body; n = n.parentElement) {
        if (n.getAttribute('role') === 'dialog' || n.getAttribute('aria-modal') === 'true') return true;
        const cs = getComputedStyle(n);
        if (cs.position === 'fixed' && n !== document.documentElement && (n as HTMLElement).tagName !== 'HEADER') {
          const r = n.getBoundingClientRect();
          // a fixed window over the page (a dialog drawn without the role) covers most of the screen
          if (r.width >= window.innerWidth * 0.9 && r.height >= window.innerHeight * 0.9) return true;
        }
      }
      return false;
    };
    const scrollPanels: { what: string; clientHeight: number; scrollHeight: number }[] = [];
    for (const el of Array.from(document.body.querySelectorAll('*'))) {
      const cs = getComputedStyle(el);
      if (!['auto', 'scroll'].includes(cs.overflowY)) continue;
      if (!visible(el) || inDialog(el)) continue;
      const h = el as HTMLElement;
      if (h.scrollHeight > h.clientHeight + 2) scrollPanels.push({ what: name(el), clientHeight: h.clientHeight, scrollHeight: h.scrollHeight });
    }
    const main = document.querySelector('main');
    let mainColumn = 0;
    let mainWidth = 0;
    if (main) {
      mainWidth = Math.round(main.getBoundingClientRect().width);
      const kids = Array.from(main.children).filter(visible);
      for (const k of kids) mainColumn = Math.max(mainColumn, Math.round(k.getBoundingClientRect().width));
    }
    const cutOff: string[] = [];
    for (const el of Array.from(document.body.querySelectorAll('button, a, input, select, textarea, h1, h2'))) {
      if (!visible(el) || inDialog(el)) continue;
      const r = el.getBoundingClientRect();
      if (r.right > window.innerWidth + 1) cutOff.push(name(el));
    }
    return {
      width: window.innerWidth,
      height: window.innerHeight,
      scrollPanels,
      mainColumn,
      mainWidth,
      pageOverflowX: Math.max(0, document.documentElement.scrollWidth - window.innerWidth),
      firstScreenBottomOfMainContent: main ? Math.round(main.getBoundingClientRect().bottom) : 0,
      cutOff: cutOff.slice(0, 6),
    };
  });
}
