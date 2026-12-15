# Synq Product Requirements Document

**Status:** Proposed product baseline and next release scope  
**Audience:** Product, engineering, design and project reviewers  
**Product surfaces:** Flutter app, local browser workspace, desktop companion and Vercel homepage

## Product summary

Synq lets people share files between phones and computers on the same Wi-Fi or Ethernet network without an account or cloud storage. One device hosts a temporary session. Other devices join by scanning a QR code, opening an invitation link or entering a pairing code. The public website lets visitors try a simulated transfer, find setup instructions and download the Android app.

The next release should make PC hosting easier to discover. A visitor should be able to start or open a real local session from the homepage once the desktop companion is installed. A first-time visitor should get setup instructions from the same entry point.

## Users and needs

| User | Need |
|---|---|
| Phone user | Send a photo, document or large video to a computer without a cable |
| Computer user | Start a room, invite a phone and see when it joins |
| Small group on one network | See which device sent each file and distinguish received files from their own |
| First-time visitor | Try Synq in a browser and understand how to start a real session |

## Core experience

| ID | Requirement | Acceptance criteria |
|---|---|---|
| R1 | Host from mobile or a PC companion | Starting a session shows a reachable LAN address and pairing options. Pairing succeeds between a wired PC and a Wi-Fi phone on the same non-isolated network. |
| R2 | Pair and reconnect | Support single-use QR invitations, temporary six-digit codes and manual address entry. Expired or reused invitations give recovery instructions. Trusted devices can reconnect, and users can revoke trust. |
| R3 | Show session presence | Each participant sees connected devices by name and receives feedback when a new device joins. A temporary disconnect preserves the session while the client attempts to reconnect. |
| R4 | Share and track files | Support file selection on mobile and web, plus drag-and-drop on desktop. Queue selected files in order, with review and reordering before sending a batch. Prompt users to pair a device if the room has no recipient. Group completed files by sender, with Sent and Received filters. Show a sent confirmation for the sender and a download action for recipients. |
| R5 | Track and recover transfers | Show preparation progress while checking the file locally, followed by verified bytes, speed and estimated time remaining during transfer. Allow cancellation. Where resumable upload is supported, continue from the host's last verified checkpoint. A failed integrity check must keep the file out of the completed list. |
| R6 | Preview shared files | In the browser, show a video frame, the first PDF page, opening Word text or a browser-supported image. Explain when a preview is unavailable. Preserve recipient download access. A sent preview may depend on the original file still being available in its browser tab. |
| R7 | Explain privacy and connection status | Explain the temporary certificate before users scan or open a phone-hosted link. Provide fingerprint verification. Label HTTPS and HTTP sessions accurately. Explain that participants in the room can access shared files. |
| R8 | Distribute Android updates | Offer an update when GitHub Releases has a newer stable version with a compatible APK. Local file sharing remains usable without access to the release service. |

## Next release requirement · Start a PC session

Add a **Start a PC session** button to the Vercel homepage alongside the Android download. Keep **Send sample** inside the demo so visitors can distinguish simulation from a real room.

1. With a compatible desktop companion installed, clicking **Start a PC session** asks the user to open the companion through an OS-registered app link. The companion starts or opens a local room and launches its browser workspace. The host sees a QR code and invitation link.
2. For a first-time visitor, or when opening the companion fails, provide a visible **Set up the PC companion** link with platform-specific instructions. Keep the simulation usable during setup.
3. If a room already exists, open it and preserve its files and members. If the PC cannot host, explain what failed and offer a retry.
4. Use a fixed start action. The public page must never pass arbitrary commands, file paths or session credentials to the companion. Transfers use the local host and do not send files through Vercel.

**Release acceptance:** On Windows, a visitor with the companion installed can open a session from the public homepage, pair a phone using the displayed QR, and transfer a file in each direction. A visitor without the companion can find setup instructions from the same entry point. The demo still works on desktop and mobile browsers, and the public homepage correctly identifies it as a simulation.

**Dependency:** The current PC companion can already start a local room from the command line. The homepage launch action requires a desktop distribution and app-link registration. Scope the first version to Windows and retain manual setup for macOS and Linux until their launch flows are verified. The latest production homepage content should be checked after deployment.

## Design scope for the next release

Design new screens and revise existing ones for both web and mobile. Deliver editable Figma frames on the **Web** and **App** pages. Use shared components and named styles from the **Design System** page, and add any new components and their states there.

### Web screens

| Screen | Required designs |
|---|---|
| Public homepage | Add **Start a PC session** alongside the Android download. Give the simulated transfer demo its own entry point and show the layout at desktop and mobile browser widths. |
| PC session launcher | Show the prompt to open the desktop companion, the first-time setup path, launch failure and retry. Show how a returning user opens an existing room. |
| Local browser workspace | Show the host room with QR code, invitation link, pairing code and connected devices. Design empty and active transfer lists at desktop and mobile browser widths. |
| Browser join | Design QR invitation and manual-code entry states, with recovery from an expired invitation or an unreachable host. |
| Browser transfer details | Show preparation, sending, paused and complete states. Include representative file previews and the unavailable-preview state. |

### Mobile app screens

| Screen | Required designs |
|---|---|
| Home | Make the paths to host on the phone, scan a PC invitation and enter a link or code easy to distinguish. |
| Join a PC session | Design the QR scanner, manual entry and connection confirmation. Include camera permission denied, invalid or expired invite, and host unreachable states. |
| Host pairing | Show the QR code, link, temporary code and connected-device state. Include the browser certificate explanation and fingerprint verification. |
| Connected workspace | Show the host and guest views, grouped file history, and feedback for a new device, a temporary disconnect and reconnection. |
| Send queue and transfer details | Show batch review and reordering, transfer progress, cancellation, recovery where supported, completion and received-file save actions. |

**Design acceptance:** Link prototypes for starting a PC session from the homepage and joining it from the mobile app, plus hosting on the phone and joining from a browser. Annotate the desktop companion handoff and recovery paths. Review narrow layouts and check that primary actions, errors and progress states remain readable.

## Quality and verification

- **Offline operation:** Once installed, verify discovery or manual pairing, send and receive, and file integrity with internet access disabled on the same local network.
- **Large transfers:** Design for files up to 8 GiB per file, subject to storage and platform limits. Test a complete large transfer and an interrupted transfer separately. Record the environment with throughput, recovery time and peak memory.
- **Compatibility:** Verify Android, Windows with the desktop companion, and current desktop and mobile browsers. Track iOS and other desktop release validation separately from source-code support.
- **Accessibility:** Verify keyboard navigation, focus, progress labels, readable errors and narrow screens. Use the editable Figma Web, App and Design System pages as design references.
- **Privacy and security:** Check invitation expiry, authorization, trust revocation and session cleanup. Check that HTTP never displays an encrypted status. Treat SHA-256 as an integrity check.

## Success measures

Measure setup and transfer success in moderated tests and repeatable local benchmarks. Establish baselines before setting release targets.

| Measure | How to assess it |
|---|---|
| Time to first transfer | From opening the homepage or app to the first verified file arriving |
| PC hosting completion | Share of test users who open a real room from the homepage and pair a phone without help |
| Recovery reliability | Share of interrupted runs that resume and finish with the original SHA-256 checksum |
| Transfer performance | Median throughput, recovery time, peak memory and bytes retransmitted under documented conditions |

## Future work

The current adaptive transfer mode uses host response time to change chunk size. The ML research phase will collect transfer telemetry locally, train an offline model and compare it with fixed and rule-based modes under the same network conditions. Evaluate throughput, recovery time, memory and completion rate before considering it for the default mode.

Track clipboard sharing, vault links with expiry and download limits, and stronger cross-platform transport guarantees as separate requirements. Existing room transfers and the Vercel demo take priority for this release.
