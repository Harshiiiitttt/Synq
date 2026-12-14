import { useMemo } from "react";
import qrcode from "qrcode-generator";

const QUIET_ZONE = 4;

export function PairingQr({ url }: { url: string }) {
  const { path, size } = useMemo(() => {
    const code = qrcode(0, "M");
    code.addData(url, "Byte");
    code.make();
    const modules = code.getModuleCount();
    const commands: string[] = [];

    for (let row = 0; row < modules; row++) {
      let column = 0;
      while (column < modules) {
        const start = column;
        while (column < modules && code.isDark(row, column)) column++;
        if (column === start) {
          column++;
          continue;
        }
        const run = column - start;
        commands.push(`M${start + QUIET_ZONE} ${row + QUIET_ZONE}h${run}v1h-${run}z`);
      }
    }

    return { path: commands.join(""), size: modules + QUIET_ZONE * 2 };
  }, [url]);

  return (
    <svg role="img" aria-label="Synq pairing QR code" viewBox={`0 0 ${size} ${size}`} width="196" height="196">
      <rect width={size} height={size} fill="white" />
      <path d={path} fill="#101016" shapeRendering="crispEdges" />
    </svg>
  );
}
