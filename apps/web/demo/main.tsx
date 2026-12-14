import { useState } from "react";
import { createRoot } from "react-dom/client";
import { ArrowUpRight, Download, Github, Laptop, MousePointerClick, ScanLine, Smartphone, Wifi } from "lucide-react";
import { buttonVariants } from "../src/components/ui/button";
import "../src/styles.css";
import { SampleTransfer } from "./sample-transfer";
import "./site.css";

const repo = "https://github.com/Harshiiiitttt/Synq";

function Site() {
  const [pc, setPc] = useState(false);
  return <>
    <header className="site-bar">
      <div className="site-width">
        <img src="/synq-logo.svg" width="94" height="30" alt="Synq" />
        <nav>
          <a href="#setup">How it works</a>
          <a href={repo}><Github size={18} /> GitHub <ArrowUpRight size={15} /></a>
        </nav>
      </div>
    </header>
    <main className="site-width">
      <section className="intro">
        <div className="pitch">
          <h1>Share files on<br /><span>your network.</span></h1>
          <p>Move files between phones and computers over Wi-Fi or Ethernet. No account or internet connection required.</p>
          <div className="site-actions">
            <a className={buttonVariants({ variant: "primary" })} href={repo + "/releases/latest"}><Download />Get Android app</a>
            <a className={buttonVariants({ variant: "outline" })} href="#setup" onClick={() => setPc(true)}><Laptop />PC setup</a>
          </div>
        </div>
        <SampleTransfer />
      </section>
      <section id="setup" tabIndex={-1} aria-labelledby="setup-heading">
        <div className="setup-heading">
          <h2 id="setup-heading">Start a session</h2>
          <div role="group" aria-label="Host device">
            <button aria-pressed={!pc} onClick={() => setPc(false)}><Smartphone />Android</button>
            <button aria-pressed={pc} onClick={() => setPc(true)}><Laptop />Computer</button>
          </div>
        </div>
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
      </section>
    </main>
  </>;
}

createRoot(document.getElementById("root")!).render(<Site />);
