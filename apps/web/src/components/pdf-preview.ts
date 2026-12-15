import { getDocument, GlobalWorkerOptions } from "pdfjs-dist";
import worker from "pdfjs-dist/build/pdf.worker.min.mjs?url";

GlobalWorkerOptions.workerSrc = worker;

export async function firstPage(data: Uint8Array, canvas: HTMLCanvasElement, signal: AbortSignal) {
  const task = getDocument({ data, useWasm: false, maxImageSize: 16_000_000, disableFontFace: true });
  const destroy = () => { void task.destroy(); };
  signal.addEventListener("abort", destroy, { once: true });
  try {
    const doc = await task.promise;
    const page = await doc.getPage(1);
    const { width, height } = page.getViewport({ scale: 1 });
    const viewport = page.getViewport({ scale: 1200 / Math.max(width, height) });
    canvas.width = Math.ceil(viewport.width);
    canvas.height = Math.ceil(viewport.height);
    await page.render({ canvas, viewport }).promise;
  } finally {
    signal.removeEventListener("abort", destroy);
    if (!signal.aborted) await task.destroy();
  }
}
