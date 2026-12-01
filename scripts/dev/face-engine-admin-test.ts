// The face comparison program (CEO, 28 Nov 2026; PM line 104). The steps are checked with made-up numbers; where the two checked model files are on
// this PC they are also loaded and run on pictures drawn by this test. NO PHOTO OF ANY PERSON IS USED, so nothing here says how well it tells two
// people apart. Run: npx tsx scripts/dev/face-engine-admin-test.ts
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { DETECT_SIZE, MODEL_FILES, alignedFace, createEngine, decodeFaces, detectorInput, largestFace, sha256Of, verifiedModel, type Face, type Pixels, type Runtime } from '../../admin/src/lib/faceEngine';
import { FACE_TEMPLATE, cosineScore, loadFaceEngine } from '../../admin/src/lib/faceMatch';

let failed = 0;
function check(name: string, ok: boolean, detail = ''): void {
  if (!ok) failed += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${!ok && detail ? ` [${detail}]` : ''}`);
}
const picture = (width: number, height: number, colour: (x: number, y: number) => [number, number, number]): Pixels => {
  const rgba = new Uint8Array(width * height * 4).fill(255);
  for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) rgba.set(colour(x, y), (y * width + x) * 4);
  return { rgba, width, height };
};
const outputs = (set: (o: Record<string, Float32Array>) => void) => {
  const o: Record<string, Float32Array> = {};
  for (const s of [8, 16, 32]) {
    const n = (DETECT_SIZE / s) ** 2;
    o[`cls_${s}`] = new Float32Array(n); o[`obj_${s}`] = new Float32Array(n); o[`bbox_${s}`] = new Float32Array(n * 4); o[`kps_${s}`] = new Float32Array(n * 10);
  }
  set(o);
  return o;
};

async function main() {
  const wide = detectorInput(picture(1280, 960, () => [200, 100, 50]));
  const at = (c: number, x: number, y: number) => wide.data[c * DETECT_SIZE * DETECT_SIZE + y * DETECT_SIZE + x];
  check('the detector gets the picture fitted top left, blue first, the rest black', wide.scale === 0.5 && at(0, 10, 10) === 50 && at(1, 10, 10) === 100 && at(2, 10, 10) === 200 && at(2, 10, 500) === 0 && at(2, 639, 479) === 200);

  const one = decodeFaces(outputs((o) => {
    const i = 10 * 40 + 20;                                     // row 10, column 20 on the 16 grid
    o.cls_16[i] = 0.9; o.obj_16[i] = 1;
    o.bbox_16.set([0.5, 0.5, Math.log(6), Math.log(8)], i * 4);
    o.kps_16.set([1, 2, 0, 0, 0, 0, 0, 0, -1, -2], i * 10);
    const j = 10 * 40 + 21;                                     // the same face seen from the next cell, a little weaker
    o.cls_16[j] = 0.8; o.obj_16[j] = 1;
    o.bbox_16.set([-0.4, 0.5, Math.log(6), Math.log(8)], j * 4);
    o.obj_8[0] = 1; o.cls_8[0] = 0.2;                            // below the threshold
  }));
  const f = one[0];
  check('a face is read where the numbers put it; its weaker double and anything unsure are dropped', one.length === 1 && Math.abs(f.score - Math.sqrt(0.9)) < 1e-6 && Math.abs(f.box[0] - ((20.5) * 16 - 48)) < 1e-3 && Math.abs(f.box[3] - 128) < 1e-3 && Math.abs(f.points[0][0] - 21 * 16) < 1e-3 && Math.abs(f.points[4][1] - 8 * 16) < 1e-3, JSON.stringify(one));
  let refused = false;
  try { decodeFaces({}); } catch { refused = true; }
  check('an answer in an unknown form is refused, not guessed at', refused);
  const small: Face = { score: 0.99, box: [0, 0, 20, 20], points: [] };
  const big: Face = { score: 0.7, box: [100, 100, 90, 110], points: [] };
  check('the largest face is the holder', largestFace([small, big]) === big && largestFace([]) === null);

  const square = picture(112, 112, (x, y) => [x * 2, y * 2, 7]);
  const same = alignedFace(square, FACE_TEMPLATE.map(([x, y]) => [x, y]))!;
  check('a face already on the template is passed through unchanged, red first', same[0 * 12544 + 40 * 112 + 30] === 60 && same[1 * 12544 + 40 * 112 + 30] === 80 && same[2 * 12544 + 40 * 112 + 30] === 7);
  const doubled = picture(224, 224, (x, y) => [x, y, 7]);
  const half = alignedFace(doubled, FACE_TEMPLATE.map(([x, y]) => [x * 2, y * 2]))!;
  check('a face twice the size is brought to the template size', Math.abs(half[40 * 112 + 30] - 60) < 1e-4 && alignedFace(square, [[1, 1], [1, 1], [1, 1], [1, 1], [1, 1]]) === null);

  // the engine around a stand-in runtime
  let faces = true;
  const fake: Runtime = {
    Tensor: class { constructor(public type: 'float32', public data: Float32Array, public dims: number[]) {} },
    InferenceSession: { create: async (model) => ({ run: async (feeds) => (model[0] === 1
      ? Object.fromEntries(Object.entries(outputs((o) => { if (faces) { o.cls_32[105] = 1; o.obj_32[105] = 1; o.bbox_32.set([0, 0, 2, 2], 420); o.kps_32.set([-2, -2, 2, -2, 0, 0, -1.5, 2, 1.5, 2], 1050); } })).map(([k, v]) => [k, { data: v }]))
      : { fc1: { data: Float32Array.from({ length: 128 }, (_, i) => (feeds.data ? i + 1 : 0)) } }) }) },
  };
  const engine = await createEngine(fake, Uint8Array.of(1), Uint8Array.of(2), async () => picture(640, 640, () => [9, 9, 9]));
  const matched = await engine.compare(new Blob(), new Blob());
  faces = false;
  const none = await engine.compare(new Blob(), new Blob());
  check('two faces give a score; no face gives none and says on which picture', matched.foundOnId && matched.foundOnPhoto && Math.abs(matched.score! - 1) < 1e-9 && !none.foundOnId && !none.foundOnPhoto && none.score === null, JSON.stringify([matched, none]));

  const served = (body: Uint8Array | null) => (async () => new Response(body as unknown as BodyInit | null, { status: body ? 200 : 404 })) as unknown as typeof fetch;
  check('only the checked model files are run: other bytes, the app\'s own page, and a missing file are refused', (await verifiedModel(served(new TextEncoder().encode('<!doctype html>')), '/', 'detector')) === null && (await verifiedModel(served(null), '/', 'detector')) === null);
  check('a window without the program answers null', (await loadFaceEngine()) === null);

  const dir = 'admin/desktop/face-models/';   // they travel in the installer (CEO, 29 Nov 2026); never in git
  if (!existsSync(dir + MODEL_FILES.recogniser.name)) {
    console.log('note: the model files are not on this PC; the real-model checks were left out');
  } else {
    const det = new Uint8Array(readFileSync(dir + MODEL_FILES.detector.name));
    const rec = new Uint8Array(readFileSync(dir + MODEL_FILES.recogniser.name));
    check('the files on this PC are the checked ones', (await sha256Of(det)) === MODEL_FILES.detector.sha256 && (await sha256Of(rec)) === MODEL_FILES.recogniser.sha256 && (await verifiedModel(served(det), '/', 'detector')) !== null);
    const adminRequire = createRequire(new URL('../../admin/package.json', import.meta.url));
    const ort = adminRequire('onnxruntime-web/wasm') as Runtime & { env: { wasm: { numThreads: number } }; env2?: unknown };
    ort.env.wasm.numThreads = 1;
    let seed = 7;
    const rnd = () => (seed = (seed * 16807) % 2147483647) % 256;
    const drawn: Record<string, Pixels> = {
      white: picture(800, 600, () => [255, 255, 255]),
      noise: picture(800, 600, () => [rnd(), rnd(), rnd()]),
      page: picture(1600, 1000, (x, y) => (y % 40 < 12 && x % 30 < 22 ? [30, 30, 30] : [235, 235, 230])),
    };
    let t = Date.now();
    const real = await createEngine(ort, det, rec, async (b) => drawn[await b.text()]);
    const loadMs = Date.now() - t;
    const results: string[] = [];
    t = Date.now();
    for (const name of Object.keys(drawn)) {
      const r = await real.compare(new Blob([name]), new Blob([name]));
      results.push(`${name}:${r.foundOnId ? 'face' : 'no face'}`);
    }
    const perCompare = Math.round((Date.now() - t) / 3);
    check('the real detector finds no face on a white page, on noise or on a page of print', results.join() === 'white:no face,noise:no face,page:no face', results.join());
    const session = await ort.InferenceSession.create(rec);
    const vector = async (data: Float32Array) => Array.from((await session.run({ data: new ort.Tensor('float32', data, [1, 3, 112, 112]) })).fc1.data);
    const a = Float32Array.from({ length: 3 * 112 * 112 }, () => rnd());
    const b = Float32Array.from({ length: 3 * 112 * 112 }, () => rnd());
    t = Date.now();
    const [va, va2, vb] = [await vector(a), await vector(a), await vector(b)];
    const perVector = Math.round((Date.now() - t) / 3);
    check('the real recogniser gives 128 numbers, the same for the same picture', va.length === 128 && Math.abs(cosineScore(va, va2)! - 1) < 1e-6);
    console.log(`note: loading both models ${loadMs} ms; a comparison without faces ${perCompare} ms; one recognition ${perVector} ms; two unrelated noise squares score ${cosineScore(va, vb)!.toFixed(3)} (noise is not a face: it says nothing about people)`);
  }

  if (failed > 0) { console.log(`${failed} FAILED`); process.exit(1); }
  console.log('all ok');
}
void main();
