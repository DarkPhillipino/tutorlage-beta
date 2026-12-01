// THE LOOK AT A PHOTO BEFORE IT IS SENT (sign-up automation, stage 2; CEO, 28 Nov 2026). A nearly blank 240 x 160 picture was accepted as an ID
// with a green tick, and the tutor could not see what had been sent. This runs on the tutor's phone to help them take a good photo; nothing here
// counts towards approval (anything checked in the tutor's browser can be forged). The officer's PC measures the same figures again
// (admin: lib/fileFacts.ts). Only the size rule and a blank picture stop a send; the blur and light thresholds have not been tried on real
// photographs, so they only warn.
export interface PhotoFacts {
  width: number;
  height: number;
  // The spread of a simple edge filter on a grey copy at most 800 px wide: near zero for a blank or badly blurred page.
  sharpness: number;
  // The average grey, 0 (black) to 255 (white).
  brightness: number;
}

export const MIN_LONG_SIDE = 1000;
export const BLANK_BELOW = 2;
export const BLUR_BELOW = 15;
export const DARK_BELOW = 70;
export const GLARE_ABOVE = 240;

export const CAPTURE_COPY = {
  tip: 'Lay it flat in good light. Fill the screen with the whole page, all four corners showing.',
  tooSmall: 'This picture is too small to read. Take it again with the whole page filling the screen.',
  blank: 'This picture looks blank. Take it again in good light.',
  blurred: 'It looks blurred. Hold the phone still and take it again if the words are not sharp.',
  dark: 'It looks dark. Move into better light and take it again if the words are hard to read.',
  glare: 'It looks washed out by light. Take it again without glare if any words have faded.',
  title: 'Check your picture before you send it',
  check: 'Can you read every detail, and are all four corners showing?',
  send: 'Yes, send this picture',
  again: 'Take or choose another',
} as const;

export function judgePhoto(facts: PhotoFacts): { stop: string | null; warnings: string[] } {
  if (Math.max(facts.width, facts.height) < MIN_LONG_SIDE) return { stop: CAPTURE_COPY.tooSmall, warnings: [] };
  if (facts.sharpness < BLANK_BELOW) return { stop: CAPTURE_COPY.blank, warnings: [] };
  const warnings: string[] = [];
  if (facts.sharpness < BLUR_BELOW) warnings.push(CAPTURE_COPY.blurred);
  if (facts.brightness < DARK_BELOW) warnings.push(CAPTURE_COPY.dark);
  else if (facts.brightness > GLARE_ABOVE && facts.sharpness < BLUR_BELOW * 2) warnings.push(CAPTURE_COPY.glare);
  return { stop: null, warnings };
}

// Grey values and the variance of the 4-neighbour Laplacian over the inner pixels.
export function measureGray(gray: ArrayLike<number>, width: number, height: number): { sharpness: number; brightness: number } {
  let total = 0;
  for (let i = 0; i < width * height; i++) total += gray[i];
  const brightness = width * height > 0 ? total / (width * height) : 0;
  let n = 0;
  let mean = 0;
  let m2 = 0;
  for (let y = 1; y < height - 1; y++) {
    for (let x = 1; x < width - 1; x++) {
      const i = y * width + x;
      const v = 4 * gray[i] - gray[i - 1] - gray[i + 1] - gray[i - width] - gray[i + width];
      n += 1;
      const delta = v - mean;
      mean += delta / n;
      m2 += delta * (v - mean);
    }
  }
  return { sharpness: n > 0 ? m2 / n : 0, brightness };
}

// In the browser only. null: this phone cannot open the picture here, so it is sent as before and a person looks.
export async function measurePhoto(blob: Blob): Promise<PhotoFacts | null> {
  if (typeof createImageBitmap !== 'function') return null;
  try {
    const bitmap = await createImageBitmap(blob);
    try {
      const scale = Math.min(1, 800 / Math.max(bitmap.width, bitmap.height));
      const w = Math.max(1, Math.round(bitmap.width * scale));
      const h = Math.max(1, Math.round(bitmap.height * scale));
      const canvas = document.createElement('canvas');
      canvas.width = w;
      canvas.height = h;
      const context = canvas.getContext('2d', { willReadFrequently: true });
      if (!context) return null;
      context.drawImage(bitmap, 0, 0, w, h);
      const rgba = context.getImageData(0, 0, w, h).data;
      const gray = new Uint8Array(w * h);
      for (let i = 0; i < gray.length; i++) gray[i] = Math.round(0.299 * rgba[4 * i] + 0.587 * rgba[4 * i + 1] + 0.114 * rgba[4 * i + 2]);
      return { width: bitmap.width, height: bitmap.height, ...measureGray(gray, w, h) };
    } finally {
      bitmap.close();
    }
  } catch {
    return null;
  }
}
