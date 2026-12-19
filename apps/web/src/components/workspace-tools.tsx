import { useEffect, useState } from "react";
import { Search } from "lucide-react";
type Action = [string, () => void, string?];
export function Commands({ actions }: { actions: Action[] }) {
  const [query, search] = useState("");
  const [index, focus] = useState(0);
  const results = actions.filter(([label]) => label.toLowerCase().includes(query.toLowerCase()));
  useEffect(() => {
    document.querySelector(".commands [data-active=true]")?.scrollIntoView({ block: "nearest" });
  }, [index]);
  return <div className="commands">
    <h2>Quick actions</h2>
    <label><Search size={17}/><input autoFocus placeholder="Search files and actions" aria-label="Find an action"
      value={query} onChange={e => { search(e.target.value); focus(0); }}
      onKeyDown={e => {
        if (!results.length) return;
        if (e.key === "Enter") results[index]?.[1]();
        if (e.key === "ArrowUp" || e.key === "ArrowDown") {
          e.preventDefault();
          focus((index + results.length + (e.key === "ArrowUp" ? -1 : 1)) % results.length);
        }
      }} /></label>
    {results.map(([title, action, hint], i) => <button key={title + i} onClick={action} data-active={index === i}>
      {title}{hint && <kbd>{hint}</kbd>}
    </button>)}
    {!results.length && <p>No matching actions</p>}
  </div>;
}

// Launch once per batch, independently of the actual transfer state.
export function launchPlane() {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches || !Element.prototype.animate) return;
  const from = document.querySelector(".send-files")?.getBoundingClientRect();
  let to = document.querySelector(".connections .device-icon")?.getBoundingClientRect();
  if (!to?.width) to = document.querySelector(".nav-devices")?.getBoundingClientRect();
  if (!from?.width || !to?.width || from.bottom < 0) return;
  const x = from.left + from.width / 2, y = from.top + from.height / 2;
  const endX = to.left + to.width / 2, endY = to.top + to.height / 2;
  const path = `M${x} ${y} Q${(x + endX) / 2} ${Math.max(12, Math.min(y, endY) - 95)} ${endX} ${endY}`;
  const plane = document.createElement("img");
  plane.src = "/plane.svg";
  plane.alt = "";
  plane.className = "send-plane";
  plane.style.offsetPath = 'path("' + path + '")';
  document.body.append(plane);
  plane.animate([{ offsetDistance: "0%", opacity: 0, scale: ".4" }, { offsetDistance: "24%", opacity: 1, scale: "1" },
    { offsetDistance: "100%", opacity: 0, scale: ".5" }], { duration: 660, easing: "ease-in-out" })
    .finished.finally(() => plane.remove());
}

export function useAppearance() {
  const [dark, setDark] = useState(false);
  useEffect(() => {
    document.documentElement.classList.toggle("dark", dark);
  }, [dark]);
  return { dark, toggle: () => setDark(!dark) };
}
