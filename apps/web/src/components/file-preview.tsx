import { useEffect, useRef, useState } from "react";
import { LoaderCircle } from "lucide-react";

const MiB = 1024 ** 2;
type Props = { name: string; size: number; local?: File; url?: string; fallback?: React.ReactNode };

function previewKind(name: string) {
  if (/\.(mp4|m4v|mov|mkv|webm|avi|ogv|3gp)$/i.test(name)) return "Video frame";
  if (/\.(png|apng|jpe?g|jfif|webp|bmp|gif|avif|svg|ico|heic|heif|tiff?|jxl)$/i.test(name)) return "Image";
  if (/\.pdf$/i.test(name)) return "Page 1";
  if (/\.doc[xm]?$/i.test(name)) return "Opening text";
}

function videoFrame(src: string, canvas: HTMLCanvasElement, signal: AbortSignal) {
  return new Promise<void>((resolve, reject) => {
    const video = document.createElement("video");
    video.muted = true;
    video.playsInline = true;
    video.preload = "metadata";
    // Let the media engine request ranges. Stop fetching as soon as we have a still.
    video.onloadedmetadata = () => {
      if (!video.videoWidth) return reject();
      video.currentTime = Math.min(1, video.duration / 4) || 0;
    };
    video.onseeked = () => {
      try {
        const scale = Math.min(1, 960 / Math.max(video.videoWidth, video.videoHeight));
        canvas.width = Math.max(1, Math.round(video.videoWidth * scale));
        canvas.height = Math.max(1, Math.round(video.videoHeight * scale));
        canvas.getContext("2d")!.drawImage(video, 0, 0, canvas.width, canvas.height);
        resolve();
      } catch (error) { reject(error); }
    };
    video.onerror = () => reject();
    signal.addEventListener("abort", () => {
      video.onloadedmetadata = video.onseeked = video.onerror = null;
      video.removeAttribute("src");
      video.load();
      reject();
    }, { once: true });
    video.src = src;
  });
}

export function FilePreview({ name, size, local, url, fallback }: Props) {
  const kind = previewKind(name);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [result, setResult] = useState<{ image?: string; text?: string; error?: string }>();
  useEffect(() => {
    if (!kind) return;
    const controller = new AbortController();
    const { signal } = controller;
    let objectUrl: string | undefined;
    let disposed = false;
    const timer = window.setTimeout(() => controller.abort(), 15000);
    async function load() {
      if (!local && !url) return { error: "The original file is no longer open in this tab." };
      if (kind === "Video frame") {
        await videoFrame(local ? (objectUrl = URL.createObjectURL(local)) : url!, canvas.current!, signal);
        return {};
      }
      const limit = kind === "Opening text" ? 16 : 48;
      if (size > limit * MiB) return { error: "Preview unavailable above " + limit + " MiB." };
      let blob: Blob;
      if (local) blob = local;
      else {
        const response = await fetch(url!, { signal });
        if (!response.ok || Number(response.headers.get("Content-Length")) > limit * MiB) throw Error();
        blob = await response.blob();
        if (blob.size !== size) throw Error();
      }
      signal.throwIfAborted();
      if (kind === "Image") {
        if (/\.svg$/i.test(name)) blob = blob.slice(0, blob.size, "image/svg+xml");
        return { image: objectUrl = URL.createObjectURL(blob) };
      }
      const bytes = new Uint8Array(await blob.arrayBuffer());
      signal.throwIfAborted();
      if (kind === "Opening text") {
        const { openingText } = await import("./word-preview");
        return { text: openingText(bytes) };
      }
      const { firstPage } = await import("./pdf-preview");
      signal.throwIfAborted();
      await firstPage(bytes, canvas.current!, signal);
      return {};
    }
    load().then(value => {
      if (!disposed) setResult(value);
    }).catch(() => {
      if (!disposed) setResult({ error: "This browser couldn’t preview the file." });
    }).finally(() => {
      window.clearTimeout(timer);
      controller.abort();
    });
    return () => {
      disposed = true;
      controller.abort();
      window.clearTimeout(timer);
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [kind, local, name, size, url]);

  if (!kind) return null;
  if (result?.error) return fallback ?? <p role="status">{result.error}</p>;
  return <figure className="file-preview" aria-label={kind}>
    {!result && <LoaderCircle aria-label="Loading preview" className="spinner" />}
    {result?.image && <img src={result.image} alt={name} onError={() => setResult({ error: "Unsupported or unreadable image." })} />}
    {result?.text && <p dir="auto">{result.text}</p>}
    <canvas ref={canvas} hidden={!result || kind === "Image" || kind === "Opening text"} />
    {result && <figcaption>{kind}</figcaption>}
  </figure>;
}
