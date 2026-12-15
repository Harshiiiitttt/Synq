import { useEffect, useState, type CSSProperties, type PointerEvent } from "react";
import { createRoot } from "react-dom/client";
import {
  ArrowUpRight, CloudOff, Download, Github, Globe, HardDrive, Laptop, Lock, Monitor, MousePointerClick,
  QrCode, RefreshCcw, ScanLine, ShieldCheck, Smartphone, Tablet, Terminal, Wifi,
} from "lucide-react";
import { buttonVariants } from "../src/components/ui/button";
import { PairingQr } from "../src/components/pairing-qr";
import "../src/styles.css";
import { SampleTransfer } from "./sample-transfer";
import "./site.css";

const repo = "https://github.com/Harshiiiitttt/Synq";
const delay = (n: number) => ({ "--d": n }) as CSSProperties;

const features = [
  { icon: CloudOff, title: "No cloud, no account", text: "Files travel straight between your devices on the local network. Nothing is uploaded to a server." },
  { icon: ShieldCheck, title: "Verified with SHA-256", text: "Every file is checksummed, so what arrives is byte-for-byte what was sent." },
  { icon: RefreshCcw, title: "Resumable transfers", text: "Large files move in verified chunks and pick up from the last checkpoint after a hiccup." },
  { icon: Lock, title: "Encrypted phone sessions", text: "When your phone hosts, Synq serves the session over TLS 1.2+ on your network." },
  { icon: HardDrive, title: "Big files welcome", text: "Send files up to 8 GiB each: videos, archives and whole photo exports." },
  { icon: QrCode, title: "Pair in seconds", text: "Scan a QR code or type a six-digit code. No sign-ups, no setup screens." },
];

const platforms = [
  { icon: Smartphone, name: "Android" },
  { icon: Tablet, name: "iPhone & iPad" },
  { icon: Monitor, name: "Windows" },
  { icon: Laptop, name: "macOS" },
  { icon: Terminal, name: "Linux" },
  { icon: Globe, name: "Any modern browser" },
];

// Reveal sections as they scroll into view. Without motion the CSS shows them immediately.
function useReveal() {
  useEffect(() => {
    const items = document.querySelectorAll<HTMLElement>("[data-reveal]");
    if (!("IntersectionObserver" in window)) {
      items.forEach(item => item.classList.add("in"));
      return;
    }
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add("in");
        observer.unobserve(entry.target);
      }
    }, { rootMargin: "0px 0px -6% 0px" });
    items.forEach(item => observer.observe(item));
    return () => observer.disconnect();
  }, []);
}

function useNavigation() {
  const [scrolled, setScrolled] = useState(false);
  const [active, setActive] = useState("");
  useEffect(() => {
    const features = document.getElementById("features")!;
    const setup = document.getElementById("setup")!;
    const update = () => {
      const marker = window.innerHeight * .36;
      const atEnd = window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 2;
      setScrolled(window.scrollY > 8);
      if (setup.getBoundingClientRect().top <= marker || atEnd) setActive("setup");
      else if (features.getBoundingClientRect().top <= marker) setActive("features");
      else setActive("");
    };
    update();
    window.addEventListener("scroll", update, { passive: true });
    window.addEventListener("resize", update);
    const observer = new ResizeObserver(update);
    observer.observe(document.body);
    return () => {
      window.removeEventListener("scroll", update);
      window.removeEventListener("resize", update);
      observer.disconnect();
    };
  }, []);
  return { scrolled, active };
}

function PairingPreview({ pc }: { pc: boolean }) {
  return <figure className="pair-preview" aria-live="polite">
    <div className="pair-card" key={String(pc)}>
      <div className="pair-title">
        {pc ? <Laptop size={19} /> : <Smartphone size={19} />}
        {pc ? "Pair a phone" : "Pair a computer"}
      </div>
      {pc ? <div className="scan-example" aria-hidden="true">
        <PairingQr url="Synq pairing example" />
      </div> : <>
        <span className="example-address">https://192.168.1.50:54321</span>
        <div className="example-code" aria-label="Example code 096 808">
          {"096808".split("").map((digit, index) => <span key={index}>{digit}</span>)}
        </div>
      </>}
      <figcaption>{pc ? "Example QR shown on your PC" : "Example code shown on your phone"}</figcaption>
    </div>
  </figure>;
}

function spotlight(event: PointerEvent<HTMLUListElement>) {
  const card = (event.target as HTMLElement).closest("li");
  if (!card) return;
  const box = card.getBoundingClientRect();
  card.style.setProperty("--mx", `${event.clientX - box.left}px`);
  card.style.setProperty("--my", `${event.clientY - box.top}px`);
}

function Site() {
  const [pc, setPc] = useState(false);
  const { scrolled, active } = useNavigation();
  useReveal();

  return <>
    <div className="site-bg" aria-hidden="true">
      <span className="blob b1" /><span className="blob b2" /><span className="blob b3" /><span className="grid" />
    </div>
    <header className={scrolled ? "site-bar scrolled" : "site-bar"}>
      <div className="nav-pill">
        <a href="#top" className="brand-link" aria-label="Synq home">
          <img src="/plane.svg" width="32" height="25" alt="Synq" className="nav-logo" />
        </a>
        <nav>
          <div className="nav-sections" data-active={active}>
            <a href="#features" aria-current={active === "features" ? "location" : undefined}>Features</a>
            <a href="#setup" aria-current={active === "setup" ? "location" : undefined}>How it works</a>
          </div>
          <a href={repo} aria-label="GitHub"><Github size={17} /><span>GitHub</span><ArrowUpRight size={14} /></a>
        </nav>
      </div>
    </header>
    <main id="top">
      <section className="intro site-width">
        <div className="pitch">
          <p className="eyebrow load" style={delay(0)}><span className="pulse" />Local network · No cloud</p>
          <h1 className="load" style={delay(1)}>Share files on<br /><span>your network.</span></h1>
          <p className="lead load" style={delay(2)}>Move files between phones and computers over Wi-Fi or Ethernet. No account or internet connection required.</p>
          <div className="site-actions load" style={delay(3)}>
            <a className={buttonVariants({ variant: "primary" })} href={repo + "/releases/latest"}><Download />Get Android app</a>
            <a className={buttonVariants({ variant: "outline" })} href="#setup" onClick={() => setPc(true)}><Laptop />PC setup</a>
          </div>
          <ul className="trust load" style={delay(4)}>
            <li><ShieldCheck />SHA-256 verified</li>
            <li><RefreshCcw />Resumable</li>
            <li><HardDrive />Up to 8 GiB</li>
          </ul>
        </div>
        <div className="stage load" style={delay(2)}>
          <div className="stage-glow" aria-hidden="true" />
          <SampleTransfer />
          <span className="chip c1" aria-hidden="true" style={delay(0)}><Wifi />Same Wi-Fi</span>
          <span className="chip c2" aria-hidden="true" style={delay(1)}><ShieldCheck />Verified</span>
          <span className="chip c3" aria-hidden="true" style={delay(2)}><CloudOff />No cloud</span>
        </div>
      </section>

      <section className="platforms" aria-label="Supported platforms">
        <p>Works across your devices</p>
        <div className="marquee">
          <div className="track">
            {[0, 1, 2, 3].map(copy =>
              <ul key={copy} aria-hidden={copy > 0 || undefined}>
                {platforms.map(({ icon: Icon, name }) => <li key={name}><Icon aria-hidden="true" />{name}</li>)}
              </ul>)}
          </div>
        </div>
      </section>

      <section id="features" className="features site-width" aria-labelledby="features-heading">
        <div className="section-head" data-reveal>
          <span className="kicker">Why Synq</span>
          <h2 id="features-heading">Fast, private and verified.</h2>
          <p>Everything stays on the network you already trust, with checks that prove each file arrived intact.</p>
        </div>
        <ul className="feature-grid" onPointerMove={spotlight}>
          {features.map(({ icon: Icon, title, text }, index) =>
            <li key={title} data-reveal style={delay(index % 3)}>
              <span className="feature-icon"><Icon aria-hidden="true" /></span>
              <h3>{title}</h3>
              <p>{text}</p>
            </li>)}
        </ul>
      </section>

      <section id="setup" className="site-width" tabIndex={-1} aria-labelledby="setup-heading">
        <div className="setup-panel">
          <div className="setup-heading" data-reveal>
            <div>
              <span className="kicker">How it works</span>
              <h2 id="setup-heading">Start a session</h2>
            </div>
            <div role="group" aria-label="Host device">
              <button aria-pressed={!pc} onClick={() => setPc(false)}><Smartphone />Android</button>
              <button aria-pressed={pc} onClick={() => setPc(true)}><Laptop />Computer</button>
            </div>
          </div>
          <div className="setup-body" data-reveal style={delay(1)}>
            <ol key={String(pc)}>
              <li>
                <Wifi aria-hidden="true" />
                <h3>Join the same network</h3>
                <p>Connect both devices to the same router. A wired computer can share with a phone on Wi-Fi.</p>
              </li>
              <li>
                <ScanLine aria-hidden="true" />
                <h3>{pc ? "Run the desktop host" : "Start sharing on Android"}</h3>
                {pc
                  ? <p>Follow the <a href={repo + "#development--verification"}>desktop setup guide <ArrowUpRight /></a> to run Synq locally. Scan the QR code in your browser with your phone.</p>
                  : <p>Tap <strong>Start sharing</strong> in Synq. Open the address on your computer and enter the six-digit code from your phone.</p>}
              </li>
              <li>
                <MousePointerClick aria-hidden="true" />
                <h3>Send in either direction</h3>
                <p>Select <strong>Choose files</strong> on either device. Download them from <strong>Transfers</strong> before ending the session.</p>
              </li>
            </ol>
            <PairingPreview pc={pc} />
          </div>
        </div>
      </section>

      <section className="cta site-width" aria-labelledby="cta-heading">
        <div className="cta-card" data-reveal>
          <h2 id="cta-heading">Ready to skip the cable?</h2>
          <p>Install Synq on your phone, then open the session from any browser on the same network.</p>
          <div className="site-actions">
            <a className={buttonVariants({ variant: "primary" })} href={repo + "/releases/latest"}><Download />Download Synq</a>
            <a className={buttonVariants({ variant: "outline" })} href={repo}><Github />View source</a>
          </div>
        </div>
      </section>
    </main>
    <footer className="site-foot">
      <div className="site-width">
        <img src="/synq-logo.svg" width="76" height="24" alt="Synq" />
        <p>Local-first file sharing. Your files never leave your network.</p>
        <nav>
          <a href={repo}>GitHub</a>
          <a href={repo + "/releases/latest"}>Releases</a>
        </nav>
      </div>
    </footer>
  </>;
}

createRoot(document.getElementById("root")!).render(<Site />);
