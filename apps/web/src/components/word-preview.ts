import { unzipSync } from "fflate";
import { find, parse } from "cfb";

function docx(bytes: Uint8Array) {
  const path = "word/document.xml";
  const xml = unzipSync(bytes, {
    filter: entry => entry.name === path && entry.originalSize <= 4 * 1024 ** 2,
  })[path];
  if (!xml) throw Error();
  const source = new TextDecoder().decode(xml);
  if (/<!DOCTYPE/i.test(source)) throw Error();
  const document = new DOMParser().parseFromString(source, "application/xml");
  const paragraphs = document.getElementsByTagNameNS("*", "p");
  let text = "";
  for (let i = 0; i < paragraphs.length && text.length < 900; i++) {
    const runs = paragraphs[i].getElementsByTagNameNS("*", "t");
    for (let j = 0; j < runs.length && text.length < 900; j++) text += runs[j].textContent;
    text += "\n";
  }
  return text;
}

// Word 97–2003 stores text pieces in WordDocument and their offsets in the CLX.
function binaryWord(bytes: Uint8Array) {
  const container = parse(bytes);
  const stream = (name: string) => new Uint8Array(find(container, name)!.content);
  const word = stream("WordDocument");
  const fib = new DataView(word.buffer);
  const flags = fib.getUint16(10, true);
  if (fib.getUint16(0, true) !== 0xa5ec || flags & 0x100) throw Error();
  const table = new DataView(stream(flags & 0x200 ? "1Table" : "0Table").buffer);
  let pos = fib.getUint32(0x1a2, true);
  while (table.getUint8(pos) === 1) pos += 3 + table.getUint16(pos + 1, true);
  if (table.getUint8(pos) !== 2) throw Error();
  const count = (table.getUint32(pos + 1, true) - 4) / 12;
  pos += 5;
  if (!Number.isInteger(count) || pos + count * 12 + 4 > table.byteLength) throw Error();
  const length = Math.min(900, fib.getUint32(76, true));
  let text = "";
  for (let i = 0; i < count && text.length < length; i++) {
    const start = table.getUint32(pos + 4 * i, true);
    const end = table.getUint32(pos + 4 * (i + 1), true);
    if (end <= start) throw Error();
    const fc = table.getUint32(pos + 4 * (count + 1) + 8 * i + 2, true);
    const packed = !!(fc & 0x40000000);
    const offset = packed ? (fc & 0x3fffffff) / 2 : fc;
    const size = Math.min(length - text.length, end - start) * (packed ? 1 : 2);
    if (offset + size > word.length) throw Error();
    text += new TextDecoder(packed ? "windows-1252" : "utf-16le").decode(word.subarray(offset, offset + size));
  }
  return text;
}

export function openingText(bytes: Uint8Array) {
  const raw = bytes[0] === 0xd0 ? binaryWord(bytes) : docx(bytes);
  const text = raw.replace(/[\x00-\x08\x0b-\x0c\x0e-\x1f]/g, " ").trim();
  if (!text) throw Error();
  return text.length > 650 ? text.slice(0, 650) + "…" : text;
}
